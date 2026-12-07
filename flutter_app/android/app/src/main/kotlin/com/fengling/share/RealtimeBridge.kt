package com.fengling.share

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.fengling.share.data.NativeSession
import com.fengling.share.data.StreamCursor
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
    }

    private val context: Context = activity.applicationContext

    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null

    fun register(engine: FlutterEngine) {
        // 前台判定：数 Activity start/stop，比 Dart 通知原生更准（设计 §3.2）
        AppVisibility.register(activity.application)
        NativeSession.init(context)

        methods = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        events = EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL).also { channel ->
            channel.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink?) {
                    sink = eventSink
                    RealtimeHub.attach(eventSink)
                    MessageService.emitCurrentState()
                }

                override fun onCancel(arguments: Any?) {
                    RealtimeHub.detach(sink)
                    sink = null
                }
            })
        }
    }

    fun dispose() {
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
                "read" -> writeFrame(
                    result,
                    JSONObject().put("type", "read").put("data", dataOf(call, "last_read_id", "lastReadId")),
                )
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
                "openSettings" -> result.success(
                    mapOf("opened" to openSettings(call.argument<String>("target") ?: "appDetails")),
                )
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

    /** target: notifications | battery | autoStart | appDetails。 */
    private fun openSettings(target: String): Boolean = when (target) {
        "notifications" -> launch {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            }
        } || appDetails()
        "battery" -> launch {
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:${context.packageName}")
            }
        } || launch {
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        } || appDetails()
        "autoStart" -> autoStart() || appDetails()
        else -> appDetails()
    }

    private fun appDetails(): Boolean = launch {
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:${context.packageName}")
        }
    }

    private fun launch(intent: Intent): Boolean = runCatching {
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
            if (launch(intent)) {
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
