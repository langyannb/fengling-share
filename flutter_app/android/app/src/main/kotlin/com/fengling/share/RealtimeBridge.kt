package com.fengling.share

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.fengling.share.data.NativeSession
import com.fengling.share.data.StreamCursor
import com.fengling.share.service.MessageNotifier
import com.fengling.share.service.MessageService
import com.fengling.share.transport.RealtimeHub
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * 实时通道的桥（设计 §3.3）：EventChannel 下行原始帧 + 连接状态，
 * MethodChannel `fengling/transport` 上行命令。
 *
 * 通道名：
 * - EventChannel `fengling/realtime`（帧 + state，Dart 用 M1b 的解析器消费）；
 * - MethodChannel `fengling/transport`（方法名与参数见设计文档 §3.3）。
 *
 * 与 engine 同生命周期：Activity 重建会重新注册，EventChannel 重新 onListen 后
 * 由 [MessageService.emitCurrentState] 补一次当前状态，Dart 不必等下一次变化。
 */
class RealtimeBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "fengling/transport"
        const val EVENT_CHANNEL = "fengling/realtime"

        private const val TAG = "FLS_MSG"

        /** POST_NOTIFICATIONS 的请求码（`MainActivity.onRequestPermissionsResult` 按它转发）。 */
        private const val PERMISSION_REQUEST_CODE = 7301
    }

    private val context: Context = activity.applicationContext

    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null

    /** 点击通知带来的目标（冷启动从 intent 读，热启动由 [onNewIntent] 写入）。 */
    @Volatile
    private var pendingTap: Map<String, Any?>? = null

    private var pendingPermission: MethodChannel.Result? = null

    fun register(engine: FlutterEngine) {
        // 前台判定：数 Activity start/stop，比 Dart 通知原生更准（设计 §3.2）
        AppVisibility.register(activity.application)
        NativeSession.init(context)
        // 冷启动：Activity 的启动 Intent 里可能带着通知目标，先收好，等 Dart 取
        pendingTap = tapOf(activity.intent)

        methods = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        events = EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL).also { channel ->
            channel.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink?) {
                    sink = eventSink
                    RealtimeHub.attach(eventSink)
                    MessageService.emitCurrentState()
                    // 连接早于 Dart 的 listen 时，第一帧可能落在握手之前；半秒后再补一次
                    // （重复的 offline/connected 无害，幂等）
                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(
                        { MessageService.emitCurrentState() },
                        500L,
                    )
                }

                override fun onCancel(arguments: Any?) {
                    RealtimeHub.detach(sink)
                    sink = null
                }
            })
        }
    }

    /** 热启动：App 已在后台/前台时点通知，走这里（MainActivity.onNewIntent 转发）。 */
    fun onNewIntent(intent: Intent) {
        val tap = tapOf(intent) ?: return
        pendingTap = tap
        // 立即推一次，Dart 正在运行就不用等下次启动
        RealtimeHub.emit(mapOf("type" to "notify_tap", "data" to tap))
    }

    /** POST_NOTIFICATIONS 的授权结果（MainActivity.onRequestPermissionsResult 转发）。 */
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION_REQUEST_CODE) return
        val result = pendingPermission ?: return
        pendingPermission = null
        runCatching {
            result.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        }
    }

    fun dispose() {
        pendingPermission?.let { result ->
            pendingPermission = null
            runCatching { result.success(false) }
        }
        RealtimeHub.detach(sink)
        sink = null
        methods?.setMethodCallHandler(null)
        methods = null
        events?.setStreamHandler(null)
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> start(call, result)
                "stop" -> {
                    MessageService.stop(context)
                    result.success(null)
                }
                "status" -> result.success(status())
                "send" -> writeFrame(
                    result,
                    JSONObject().put("type", "send").put("data", payloadOf(call)),
                )
                "read" -> {
                    writeFrame(
                        result,
                        JSONObject().put("type", "read").put("data", dataOf(call, "last_read_id", "lastReadId")),
                    )
                    // 读完就撤掉这条会话的通知：前台也会弹（MessageService.handleFrame），
                    // 靠这一步做到「正在看的聊天不挂在状态栏」。
                    MessageNotifier.cancelConversation(
                        context,
                        intOf(call, "convId"),
                        intOf(call, "groupId"),
                    )
                }
                "typing" -> writeFrame(
                    result,
                    JSONObject().put("type", "typing").put("data", dataOf(call, null, null)),
                )
                "cursor" -> result.success(
                    mapOf("pmId" to StreamCursor.lastPmId, "groupId" to StreamCursor.lastGroupId),
                )
                "setCursor" -> {
                    StreamCursor.markBoth(intOf(call, "pmId"), intOf(call, "groupId"))
                    result.success(null)
                }
                "requestReconnect" -> {
                    MessageService.requestReconnect(call.argument<String>("reason") ?: "Dart 请求")
                    result.success(null)
                }
                "permissions" -> result.success(permissions())
                "requestNotificationPermission" -> requestNotificationPermission(result)
                "consumeLaunchIntent" -> result.success(consumeTap())
                "openSettings" -> result.success(
                    mapOf("opened" to openSettings(call.argument<String>("target") ?: "appDetails")),
                )
                "playAlert" -> {
                    playAlert()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "桥调用失败: ${call.method}", t)
            result.error("native_error", t.message ?: t::class.java.simpleName, null)
        }
    }

    // ==================== 方法实现 ====================

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val token = call.argument<String>("token")?.trim().orEmpty()
        if (token.isEmpty()) {
            result.error("bad_args", "token 不能为空", null)
            return
        }
        NativeSession.save(
            token = token,
            userId = call.argument<Number>("userId")?.toLong() ?: 0L,
            endpoint = call.argument<String>("endpoint")?.trim().orEmpty(),
        )
        MessageService.start(context, fromForeground = true)
        // 服务已在跑时 onCreate 不会再发状态（start 是幂等的），这里主动对齐一次
        MessageService.emitCurrentState()
        result.success(mapOf("running" to MessageService.running))
    }

    /** 上行帧：`send` 的 payload 已是服务端 `SendData` 形状（Dart 的 OutgoingSend.toData）。 */
    private fun payloadOf(call: MethodCall): JSONObject {
        @Suppress("UNCHECKED_CAST")
        val payload = call.argument<Map<String, Any?>>("payload")
            ?: throw IllegalArgumentException("缺少 payload")
        return JSONObject(payload)
    }

    /**
     * read / typing 的 data：Dart 传驼峰（`convId`/`groupId`/`lastReadId`），
     * 线上是下划线；`lastReadId == null` 时不带这个键。
     */
    private fun dataOf(call: MethodCall, renamed: String?, renamedFrom: String?): JSONObject {
        val data = JSONObject()
            .put("conv_id", intOf(call, "convId"))
            .put("group_id", intOf(call, "groupId"))
        if (renamed != null && renamedFrom != null) {
            data.put(renamed, intOf(call, renamedFrom))
        }
        return data
    }

    private fun writeFrame(result: MethodChannel.Result, frame: JSONObject) {
        if (!MessageService.send(frame)) {
            result.error("not_connected", "实时通道未连接，消息已排入待发队列", null)
            return
        }
        result.success(null)
    }

    private fun intOf(call: MethodCall, key: String): Int =
        call.argument<Number>(key)?.toInt() ?: 0

    private fun status(): Map<String, Any?> = mapOf(
        "running" to MessageService.running,
        "connected" to MessageService.isConnected,
        "status" to MessageService.currentStatus,
        "attempt" to MessageService.currentAttempt,
        "lastActivityAt" to MessageService.lastActivityAt,
        "notificationsEnabled" to notificationsEnabled(),
        "batteryUnrestricted" to ignoringBattery(),
        "fgsTimedOut" to NativeSession.fgsTimedOut,
    )

    private fun permissions(): Map<String, Any?> = mapOf(
        "notifications" to notificationsEnabled(),
        "battery" to ignoringBattery(),
        "canRequestNotifications" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
    )

    /**
     * 通知目标只消费一次：冷启动时从启动 Intent 里读，热启动时用 [onNewIntent] 存下的一次。
     * 返回 `{pmConvId, groupId}`（哪个 > 0 就跳哪个），没有目标时返回 null。
     */
    private fun consumeTap(): Map<String, Any?>? {
        val tap = pendingTap ?: tapOf(activity.intent)
        pendingTap = null
        // 清掉 extra，避免 Activity 重建/再取一次时重复跳转
        activity.intent?.removeExtra(MessageNotifier.EXTRA_OPEN_PM_CONV)
        activity.intent?.removeExtra(MessageNotifier.EXTRA_OPEN_GROUP)
        return tap
    }

    private fun tapOf(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val pmConvId = intent.getIntExtra(MessageNotifier.EXTRA_OPEN_PM_CONV, 0)
        val groupId = intent.getIntExtra(MessageNotifier.EXTRA_OPEN_GROUP, 0)
        if (pmConvId <= 0 && groupId <= 0) return null
        return mapOf("pmConvId" to pmConvId, "groupId" to groupId)
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || notificationsEnabled()) {
            result.success(true)
            return
        }
        if (pendingPermission != null) {
            // 已经有一个请求在途（用户连点），直接告诉调用方「还没给」
            result.success(false)
            return
        }
        pendingPermission = result
        runCatching {
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                PERMISSION_REQUEST_CODE,
            )
        }.onFailure {
            pendingPermission = null
            result.success(false)
        }
    }

    // ==================== 权限与跳转（自旧版 PermissionHelper 摘出必要部分） ====================

    private fun notificationsEnabled(): Boolean {
        val channelOn = runCatching {
            NotificationManagerCompat.from(context).areNotificationsEnabled()
        }.getOrDefault(false)
        if (!channelOn) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun ignoringBattery(): Boolean = runCatching {
        val pm = context.getSystemService(PowerManager::class.java) ?: return@runCatching false
        pm.isIgnoringBatteryOptimizations(context.packageName)
    }.getOrDefault(false)

    /**
     * 前台横幅的提示音：直接播系统通知音，不走通知渠道。
     *
     * EMUI 在前台时会把本应用的通知整条吞掉（不显示也不响），前台只能自己出声。
     * 用 MediaPlayer 而不是 Ringtone：EMUI 上 Ringtone.play() 常常静默失败，
     * 而且失败时既没异常也没声音，查不出来。
     */
    private fun playAlert() {
        runCatching {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            player.setDataSource(context, uri)
            player.setOnCompletionListener { it.release() }
            player.prepare()
            player.start()
            Log.i(TAG, "播放提示音: $uri")
        }.onFailure { Log.w(TAG, "播放提示音失败", it) }
    }

    /** target: notifications | battery | autoStart | appDetails。 */
    private fun openSettings(target: String): Boolean = when (target) {
        "notifications" -> startIntent(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            },
        ) || appDetails()

        "battery" -> startIntent(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:${context.packageName}")
            },
        ) || startIntent(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) || appDetails()

        "autoStart" -> autoStart() || appDetails()
        else -> appDetails()
    }

    private fun appDetails(): Boolean = startIntent(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:${context.packageName}")
        },
    )

    private fun startIntent(intent: Intent): Boolean = runCatching {
        context.startActivity(intent.apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) })
    }.isSuccess

    /**
     * 厂商「自启动」页：依次尝试，跳不动就试下一个，全都不行落应用详情。
     * 表与旧版 PermissionHelper 一致（COLOROS 14 实测只有 com.oplus.battery 那条真实存在）。
     */
    private fun autoStart(): Boolean {
        for ((pkg, cls) in AUTOSTART_PAGES) {
            val intent = Intent().apply {
                component = ComponentName(pkg, cls)
                if (pkg == "com.meizu.safe") putExtra("packageName", context.packageName)
            }
            if (startIntent(intent)) {
                Log.i(TAG, "自启动页跳转成功: $pkg/$cls")
                return true
            }
        }
        return false
    }

    private val AUTOSTART_PAGES: List<Pair<String, String>>
        get() = listOf(
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity",
            "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.hihonor.systemmanager" to "com.hihonor.systemmanager.appcontrol.activity.StartupAppControlActivity",
            "com.oplus.battery" to "com.oplus.startupapp.view.StartupAppListActivity",
            "com.oplus.battery" to "com.oplus.startupapp.view.OptimizationAutoStartActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safecenter" to "com.oplus.safecenter.permission.startup.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            "com.meizu.safe" to "com.meizu.safe.security.SHOW_APPSEC",
            "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity",
            "com.samsung.android.sm" to "com.samsung.android.sm.ui.battery.BatteryActivity",
        )
}
