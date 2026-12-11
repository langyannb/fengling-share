package com.fengling.share.service

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import androidx.core.content.ContextCompat
import com.fengling.share.AppVisibility
import com.fengling.share.data.NativeSession
import com.fengling.share.data.StreamCursor
import com.fengling.share.receiver.KeepAliveReceiver
import com.fengling.share.receiver.ServiceRestartReceiver
import com.fengling.share.transport.RealtimeHub
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.random.Random

/**
 * 后台常驻消息服务 —— WebSocket 长连接的**唯一持有者**（自旧版
 * `service/MessageService.kt` 移植，v1.1.x 的可靠性逻辑原样保留）。
 *
 * 职责边界（与设计 §3.1 一致）：
 * - 连接：一条连接从头到尾；断了按指数退避重连，永不主动退出；
 * - 透传：服务端原始帧经 [RealtimeHub] 转给 Dart（**不做第二套协议解析**），
 *   连接状态变化也在同一条流里推；
 * - 游标：只由原生推进（收到 pm/group 帧、hello 基线、Dart 补拉后回写）；
 * - 前后台：由 [AppVisibility] 数 Activity 决定，本服务不因进后台断开；
 * - 通知：M4-2 起在后台弹，前台交给 Dart。
 *
 * 与旧版的差异（都因为 targetSdk 37 / 单一写者约束）：
 * 1. 旧版在这里 flush Kotlin 版 Outbox；现在 outbox 只在 Dart，连上后由 Dart 自己补发；
 * 2. 旧版在连接前做 HTTP 补拉（为了弹通知）；现在补拉归 Dart（复用 M1b 的
 *    `HttpCatchUpSource`），原生只把增大的游标写回，避免两份消息模型；
 * 3. 新增 `onTimeout`：dataSync 前台服务 24h 内累计 6h，超时主动收摊并告知 Dart。
 */
class MessageService : Service() {

    // ==================== 连接状态 ====================

    /** 独立的发送 client：WebSocket 不需要读超时，心跳由 pingInterval + 业务 ping 双层负责。 */
    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(0, TimeUnit.MILLISECONDS)
            .pingInterval(PING_INTERVAL_SEC, TimeUnit.SECONDS)
            .build()
    }

    private var worker: Thread? = null

    @Volatile
    private var socket: WebSocket? = null

    @Volatile
    private var heartbeat: ScheduledExecutorService? = null

    @Volatile
    private var stopping = false

    @Volatile
    private var forceRequested = false

    @Volatile
    private var lastFrameAt = 0L

    /** 补拉在独立线程跑：不能占着 WS 读线程，也不能让 HTTP 卡住心跳。 */
    private val catchUpExecutor: ExecutorService by lazy {
        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "fls-catchup").apply { isDaemon = true }
        }
    }

    /** 连续失败次数（收到 hello 归零）；只由连接线程读写。 */
    private var attempt = 0

    /** 是否至少连上过一次（收到过 hello）：决定「connecting」还是「reconnecting」。 */
    @Volatile
    private var everConnected = false

    /** 一条连接的临时状态：外面等待它关闭，再决定退避多久。 */
    private inner class Conn(val latch: CountDownLatch, val beganAt: Long) {
        val closed = AtomicBoolean(false)

        @Volatile
        var hello = false

        @Volatile
        var httpStatus = 0

        @Volatile
        var error: Throwable? = null

        @Volatile
        var lastFrameAt = beganAt
    }

    // ==================== 生命周期 ====================

    override fun onCreate() {
        super.onCreate()
        NativeSession.init(applicationContext)
        StreamCursor.init(applicationContext)
        stopping = false
        instance = this
        // 闹钟守护心跳先排上：万一下面 startForeground 失败、服务当场收摊，这条链子还在
        runCatching { KeepAliveReceiver.schedule(applicationContext) }
        MessageNotifier.ensureChannels(this)
        scheduleJob()

        val degrade = degradeToPlainService
        degradeToPlainService = false
        val started = if (degrade) {
            // 被 startService 拉起的普通后台服务：系统没要求 startForeground，硬调会抛/ANR
            runCatching { MessageNotifier.notifyDegraded(this) }
            true
        } else {
            startForegroundNow()
        }
        if (!started) {
            running = false
            stopSelf()
            return
        }
        running = true
        ensureWorker()
        Log.i(TAG, "服务创建: 已登录=${NativeSession.isActive}")
        emitState(
            when {
                isConnected -> "connected"
                NativeSession.isActive -> "reconnecting"
                else -> "offline"
            },
            lastAttempt,
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // 被系统重启 / 重复 startService 时，保证连接线程还活着
        stopping = false
        ensureWorker()
        // 服务可能早就连上了（这次 start 只是幂等对齐），把当前状态补推一次，
        // 免得 Dart 停在「connecting」等一个永远不会再发的变化
        emitCurrentState()
        return START_STICKY
    }

    /**
     * 用户在最近任务里划掉 App。manifest 里有 `stopWithTask="false"`，所以服务继续活着、
     * 连接不断 —— 这是「被划掉也能收到消息」的主要机制。少数 ROM 会把服务一起停掉，
     * 那时 running 已是 false，排一次重启兜底。
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        Log.i(TAG, "任务被移除 (App 被划掉), 服务仍在跑=$running")
        if (running) return
        scheduleRestart(RESTART_DELAY_MS)
    }

    override fun onDestroy() {
        Log.i(TAG, "服务销毁 stoppedByUser=${NativeSession.stoppedByUser}")
        stopping = true
        running = false
        stopHeartbeat()
        runCatching { socket?.cancel() }
        socket = null
        worker?.interrupt()
        worker = null
        runCatching { catchUpExecutor.shutdownNow() }
        if (instance === this) instance = null
        super.onDestroy()
        emitState("offline", 0)
        // 不是用户主动关的（被划掉 / 被 ROM 杀 / 配额用尽）才自己回来
        if (NativeSession.isActive && !NativeSession.fgsTimedOut) {
            scheduleRestart(RESTART_DELAY_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * targetSdk 37（Android 15+）对 `dataSync` 前台服务的硬限制：
     * 24 小时内累计 6 小时，超时系统回调这里。不主动停就会被判 ANR/杀进程。
     *
     * 降级策略（设计 §4.2 选项 1）：收摊 + 记 `fgsTimedOut`，后台路径不再硬拉服务
     * （配额没重置前拉了也是立刻再超时），只保留 120s 闹钟 / 15 分钟 JobService 的
     * 空转检查；用户下次打开 App（前台 start）会清掉标记并重建服务。
     */
    override fun onTimeout(startId: Int) = handleTimeout()

    override fun onTimeout(startId: Int, fgsType: Int) = handleTimeout()

    private fun handleTimeout() {
        if (stopping) return
        Log.w(TAG, "前台服务超时 (dataSync 24h/6h 配额), 优雅降级")
        NativeSession.fgsTimedOut = true
        emitState("offline", 0, reason = "fgs_timeout")
        runCatching { MessageNotifier.notifyDegraded(this) }
        stopping = true
        stopHeartbeat()
        runCatching { socket?.cancel() }
        running = false
        stopSelf()
    }

    private fun startForegroundNow(): Boolean = runCatching {
        val notification = MessageNotifier.keepAlive(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                MessageNotifier.NOTIF_ID_KEEPALIVE,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(MessageNotifier.NOTIF_ID_KEEPALIVE, notification)
        }
    }.onFailure {
        Log.w(TAG, "startForeground 失败（后台启动受限 / 类型权限缺失）", it)
    }.isSuccess

    private fun ensureWorker() {
        if (worker?.isAlive == true) return
        stopping = false
        worker = Thread({
            // 未捕获异常会顺着 Android 的默认 handler 杀掉整个进程，这里兜住
            try {
                streamLoop()
            } catch (t: Throwable) {
                Log.w(TAG, "连接线程异常退出", t)
            }
        }, "fls-ws").apply {
            isDaemon = true
            start()
        }
    }

    // ==================== 保活: 被划掉 / 被杀后自己回来 ====================

    private fun scheduleRestart(delayMs: Long) {
        runCatching {
            val am = getSystemService(AlarmManager::class.java)
            if (am == null) {
                Log.w(TAG, "拿不到 AlarmManager, 只能靠周期任务兜底")
            } else {
                val pi = restartPendingIntent()
                val at = System.currentTimeMillis() + delayMs
                val exact = runCatching {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                    true
                }.getOrDefault(false)
                if (!exact) am.set(AlarmManager.RTC_WAKEUP, at, pi)
                Log.i(TAG, "已排定服务重启: ${delayMs}ms 后 exact=$exact")
            }
        }.onFailure { Log.w(TAG, "排定服务重启失败", it) }
        scheduleJob()
    }

    private fun restartPendingIntent(): PendingIntent {
        val intent = Intent(applicationContext, ServiceRestartReceiver::class.java).apply {
            action = ACTION_RESTART_SERVICE
        }
        return PendingIntent.getBroadcast(
            this,
            RESTART_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * 注册 15 分钟一次的 JobScheduler 周期任务（`setPersisted` 写进系统，重启手机后仍有效）。
     * 这是进程被直接杀掉（onDestroy 没跑）时唯一还能把服务叫回来的东西。
     * 故意不 cancel：服务起来后也留着，它自己判断「服务在跑就什么都不做」。
     */
    private fun scheduleJob() {
        val js = runCatching { getSystemService(JobScheduler::class.java) }.getOrNull() ?: return
        runCatching {
            val component = ComponentName(this, MessageJobService::class.java)
            val info = JobInfo.Builder(JOB_ID_WATCHDOG, component)
                .setPeriodic(JOB_PERIOD_MS)
                .setPersisted(true)
                .build()
            Log.i(TAG, "周期看护任务已注册: result=${js.schedule(info)}")
        }.onFailure { Log.w(TAG, "注册周期看护任务失败", it) }
    }

    // ==================== WebSocket 主循环 ====================

    /**
     * 连接主循环：连 -> 断开 -> 指数退避 -> 再连，永不退出。
     * 未登录只空转（3 秒一轮），登录后下一次循环自然连上。
     */
    private fun streamLoop() {
        attempt = 0
        while (!stopping) {
            if (!NativeSession.isActive) {
                attempt = 0
                sleepQuiet(LOGIN_POLL_MS)
                continue
            }
            // 每轮连接前核对一次游标归属（换账号归零），成本是一次 SP 读
            runCatching { StreamCursor.init(applicationContext) }
            val endpoint = NativeSession.endpoint
            if (endpoint.isBlank()) {
                Log.w(TAG, "没有 WS 地址（Dart 还没 start），3 秒后再看")
                sleepQuiet(LOGIN_POLL_MS)
                continue
            }
            emitState(if (everConnected) "reconnecting" else "connecting", attempt)

            val conn = Conn(CountDownLatch(1), SystemClock.elapsedRealtime())
            val beganAt = System.currentTimeMillis()
            val opened = runCatching { open(conn, endpoint) }.getOrDefault(false)
            if (opened) {
                try {
                    conn.latch.await()
                } catch (_: InterruptedException) {
                    // onDestroy 的 interrupt()：服务要走了，按连接已结束处理
                    finish(conn)
                }
            }
            stopHeartbeat()
            socket = null

            val durationMs = System.currentTimeMillis() - beganAt
            // 「连上了」= 收到过 hello 或这条连接活了够久（中途断的）
            val connectedNow = conn.hello || durationMs >= CONNECTED_MIN_MS
            Log.i(
                TAG,
                "WS 结束: hello=${conn.hello} 时长=${durationMs}ms http=${conn.httpStatus} err=${conn.error}",
            )
            if (connectedNow) {
                attempt = 0
            } else {
                attempt = if (conn.httpStatus == 401) {
                    // token 失效：直接退到最长间隔，避免 1 秒一次打服务端
                    6
                } else {
                    (attempt + 1).coerceAtMost(6)
                }
                if (conn.httpStatus == 401) {
                    emitState("unauthorized", attempt, reason = "http_401")
                }
            }
            if (stopping) break
            // 1s → 2s → 4s → 8s → 16s → 30s，带 0–500ms 抖动
            val exp = (attempt - 1).coerceIn(0, 5)
            val waitMs = minOf(MAX_BACKOFF_MS, BASE_BACKOFF_MS shl exp) + Random.nextLong(0, 500)
            emitState("reconnecting", attempt, nextRetryMs = waitMs)
            Log.i(TAG, "WS 重连等待 ${waitMs}ms (attempt=$attempt)")
            sleepBackoff(waitMs)
        }
        Log.i(TAG, "连接循环退出")
    }

    private fun open(conn: Conn, endpoint: String): Boolean {
        val url = buildString {
            append(endpoint)
            append(if (endpoint.contains('?')) '&' else '?')
            append("pm_id=").append(StreamCursor.lastPmId)
            append("&group_id=").append(StreamCursor.lastGroupId)
        }
        Log.i(TAG, "发起 WS 连接 (游标 pm=${StreamCursor.lastPmId} grp=${StreamCursor.lastGroupId})")
        val request = Request.Builder()
            .url(url)
            .header("Authorization", "Bearer ${NativeSession.token}")
            .build()
        val ws = client.newWebSocket(request, listener(conn))
        socket = ws
        return true
    }

    private fun listener(conn: Conn) = object : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) {
            conn.httpStatus = response.code
            Log.i(TAG, "WS 已连接: HTTP ${response.code}")
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            handleFrame(webSocket, text, conn)
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            runCatching { webSocket.close(1000, null) }
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
            finish(conn)
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            conn.httpStatus = response?.code ?: conn.httpStatus
            conn.error = t
            finish(conn)
        }
    }

    private fun finish(conn: Conn) {
        if (conn.closed.compareAndSet(false, true)) conn.latch.countDown()
    }

    /** 收到一帧：先推进游标 / 刷状态，再原样透传给 Dart（顺序不能反）。 */
    private fun handleFrame(webSocket: WebSocket, text: String, conn: Conn) {
        val now = SystemClock.elapsedRealtime()
        conn.lastFrameAt = now
        lastFrameAt = now
        val obj = runCatching { JSONObject(text) }.getOrNull()
        if (obj == null) {
            Log.w(TAG, "WS 帧不是 JSON（已丢弃）")
            return
        }
        val type = obj.optString("type")
        val data = obj.optJSONObject("data")
        Log.i(TAG, "收到帧 type=$type")
        when (type) {
            "hello" -> {
                val cursor = data?.optJSONObject("cursor")
                if (cursor != null) {
                    // 本地游标非零时绝不覆盖，否则会跳过断线期间的消息
                    if (StreamCursor.lastPmId <= 0) StreamCursor.markPm(cursor.optInt("pm_id"))
                    if (StreamCursor.lastGroupId <= 0) StreamCursor.markGroup(cursor.optInt("group_id"))
                }
                conn.hello = true
                everConnected = true
                attempt = 0
                emitState("connected", 0)
                startHeartbeat(webSocket, conn, data?.optInt("heartbeat_sec", 15) ?: 15)
                // 进程被冻结期间 /ws 不会重放历史：连上后补一次会话列表，把漏掉的消息补成通知
                catchUpExecutor.execute { MessageCatchUp.pull(this, "连接建立") }
            }

            "pm" -> data?.let { StreamCursor.markPm(it.optInt("id", 0)) }
            "group" -> data?.let { StreamCursor.markGroup(it.optInt("id", 0)) }
            "error" -> {
                val code = obj.optInt("code", 0).takeIf { it != 0 }
                    ?: data?.optInt("code", 0) ?: 0
                if (code == 401) emitState("unauthorized", attempt, reason = "frame_401")
            }
            // 业务心跳的回应只用来刷新「连接还活着」，不必给 Dart
            "pong" -> return
        }
        // 顺序与旧版一致：先转发事件（前台页面靠它刷新），再决定要不要弹通知
        RealtimeHub.emitFrame(text)
        // 前台也弹：用户在 App 里逛别的页面时同样要看到状态栏通知和提示音。
        // 正在看的那条会话由 Dart 上报 `read` 时取消（见 RealtimeBridge 的 read 分支），
        // 所以不会「读着聊天还响」。折叠计数在回到前台时清零（AppVisibility.onActivityStarted）。
        if (type == "pm" || type == "group") {
            runCatching { notifyEvent(type, data) }
        }
    }

    /**
     * 后台时的新消息通知。过滤规则沿用旧版：
     * - 自己发的（`from_user` / `user_id` == 我）不提醒；
     * - 群消息免打扰（`muted`）不提醒；
     * - 群系统消息（「xxx 加入了群聊」）不提醒。
     * 标题 = 昵称 / 群名，正文 = 摘要（图片/视频显示 `[图片]`/`[视频]`）。
     */
    private fun notifyEvent(type: String, data: JSONObject?) {
        if (data == null) return
        val myId = NativeSession.userId
        when (type) {
            "pm" -> {
                val from = data.optInt("from_user", 0).toLong()
                if (myId > 0 && from == myId) return
                MessageNotifier.notifyPm(
                    context = this,
                    convId = data.optInt("conv_id", 0),
                    nickname = data.optString("nickname"),
                    fromUser = data.optInt("from_user", 0),
                    content = data.optString("content"),
                    image = data.optString("image"),
                    video = data.optString("video"),
                )
            }

            "group" -> {
                val user = data.optInt("user_id", 0).toLong()
                if (myId > 0 && user == myId) return
                if (data.optInt("muted", 0) == 1) return
                if (data.optString("msg_type") == "system") return
                MessageNotifier.notifyGroup(
                    context = this,
                    groupId = data.optInt("group_id", 0),
                    groupName = data.optString("group_name"),
                    nickname = data.optString("nickname"),
                    content = data.optString("content"),
                    image = data.optString("image"),
                    video = data.optString("video"),
                )
            }
        }
    }

    // ==================== 心跳 ====================

    /**
     * 业务心跳（移植 M1b 的判死口径）：每 `heartbeat_sec` 发一条 `{"type":"ping"}`，
     * 服务端回 `pong`；连续 3 个周期一帧都没收到就判定死连接并 cancel，交给外层退避重连。
     * 传输层还有 OkHttp `pingInterval` 兜住「对端消失但 TCP 未断」。
     */
    private fun startHeartbeat(webSocket: WebSocket, conn: Conn, heartbeatSec: Int) {
        stopHeartbeat()
        val period = heartbeatSec.coerceIn(5, 120)
        val exec = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "fls-hb").apply { isDaemon = true }
        }
        heartbeat = exec
        exec.scheduleWithFixedDelay({
            runCatching {
                val idle = SystemClock.elapsedRealtime() - conn.lastFrameAt
                if (idle > period * 3_000L) {
                    Log.w(TAG, "心跳超时: ${idle}ms 没有收到任何帧, 判定死连接")
                    stopHeartbeat()
                    webSocket.cancel()
                    return@runCatching
                }
                if (!webSocket.send("{\"type\":\"ping\"}")) stopHeartbeat()
            }.onFailure {
                Log.w(TAG, "心跳异常, 停止心跳等外层重连", it)
                stopHeartbeat()
            }
        }, period.toLong(), period.toLong(), TimeUnit.SECONDS)
    }

    private fun stopHeartbeat() {
        heartbeat?.shutdownNow()
        heartbeat = null
    }

    // ==================== 发送 ====================

    /** 写入当前 socket；服务端 ack 仍从事件流回来，不在这里等。 */
    private fun write(frame: JSONObject): Boolean {
        val ws = socket ?: return false
        return runCatching { ws.send(frame.toString()) }.getOrDefault(false)
    }

    // ==================== 工具 ====================

    private fun sleepQuiet(ms: Long) {
        try {
            Thread.sleep(ms)
        } catch (_: InterruptedException) {
            // 退出循环由 stopping 判定
        }
    }

    /** 退避等待，但允许被 forceReconnect 打断。 */
    private fun sleepBackoff(ms: Long) {
        val end = SystemClock.elapsedRealtime() + ms
        while (!stopping && !forceRequested) {
            val left = end - SystemClock.elapsedRealtime()
            if (left <= 0) break
            sleepQuiet(minOf(left, 200L))
        }
        forceRequested = false
    }

    private fun forceReconnect(reason: String) {
        Log.i(TAG, "强制重连 WS: $reason")
        forceRequested = true
        runCatching { socket?.cancel() }
    }

    companion object {

        /** 日志 TAG（只打状态变化与字段名，不打消息内容）。 */
        private const val TAG = "FLS_MSG"

        private const val PING_INTERVAL_SEC = 15L
        private const val LOGIN_POLL_MS = 3000L
        private const val CONNECTED_MIN_MS = 5_000L
        private const val BASE_BACKOFF_MS = 1_000L
        private const val MAX_BACKOFF_MS = 30_000L

        private const val RESTART_REQUEST_CODE = 1001

        /** 被划掉 / 被杀后多久把服务拉回来。 */
        private const val RESTART_DELAY_MS = 3_000L

        private const val JOB_ID_WATCHDOG = 1002
        private const val JOB_PERIOD_MS = 15 * 60 * 1000L

        const val ACTION_RESTART_SERVICE = "com.fengling.share.RESTART_SERVICE"

        /**
         * [start] 里前台服务被系统拒绝时置 true，[onCreate] 读到后走「普通后台服务」降级路径。
         * 用静态标志而不是 Intent extra：Service.onCreate 拿不到那次的 Intent。
         */
        @Volatile
        private var degradeToPlainService = false

        /** 服务当前是否在跑。 */
        @Volatile
        var running: Boolean = false
            private set

        /** 当前连接状态（最近一次推给 Dart 的）。 */
        @Volatile
        private var lastStatus: String = "offline"

        @Volatile
        private var lastAttempt: Int = 0

        val isConnected: Boolean
            get() = running && lastStatus == "connected"

        /** 最近一次推给 Dart 的状态名 / 连续失败次数（`status` 方法用）。 */
        val currentStatus: String get() = lastStatus
        val currentAttempt: Int get() = lastAttempt

        /** 最近一次收到任何帧的时刻（elapsedRealtime），0 = 还没有过。 */
        val lastActivityAt: Long get() = instance?.lastFrameAt ?: 0L

        @Volatile
        private var instance: MessageService? = null

        fun emitState(status: String, attempt: Int = 0, nextRetryMs: Long? = null, reason: String? = null) {
            lastStatus = status
            lastAttempt = attempt
            RealtimeHub.emitState(status, attempt, nextRetryMs, reason)
        }

        /** Dart 刚连上 EventChannel 时补一次当前状态，免得等下一次变化。 */
        fun emitCurrentState() {
            emitState(if (running) lastStatus else "offline", lastAttempt)
        }

        /** WS 是不是卡死了（守护心跳用）：超过 timeoutMs 一帧都没有。 */
        fun isStreamStale(timeoutMs: Long): Boolean {
            val s = instance ?: return false
            if (!running) return false
            val last = s.lastFrameAt
            if (last <= 0L) return false
            return SystemClock.elapsedRealtime() - last > timeoutMs
        }

        /** 强制掐断当前连接并立刻重连（守护心跳判断卡死 / 网络恢复时调）。 */
        fun requestReconnect(reason: String) {
            val s = instance
            if (s == null || !running) {
                Log.i(TAG, "重连请求被忽略 (服务不在跑): $reason")
                return
            }
            s.forceReconnect(reason)
        }

        fun send(frame: JSONObject): Boolean {
            val s = instance ?: return false
            return s.write(frame)
        }

        /**
         * 守护心跳用：把一次补拉排进服务的线程池。
         * 服务不在跑就什么都不做——它被拉起后会走 hello 分支补。
         */
        fun requestCatchUp(reason: String) {
            val s = instance ?: return
            s.catchUpExecutor.execute { MessageCatchUp.pull(s, reason) }
        }

        /**
         * 启动服务（幂等，已在跑就什么都不做）。
         *
         * @param fromForeground Dart（前台）发起的启动：会清掉 `fgsTimedOut`，
         *   因为用户打开 App 后系统通常会重新给 dataSync 配额。
         */
        fun start(context: Context, fromForeground: Boolean = false) {
            NativeSession.init(context)
            if (!NativeSession.isActive) return
            if (fromForeground) NativeSession.fgsTimedOut = false
            NativeSession.stoppedByUser = false
            val intent = Intent(context, MessageService::class.java)
            val ok = runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    ContextCompat.startForegroundService(context, intent)
                } else {
                    context.startService(intent)
                }
            }.isSuccess
            if (!ok) {
                // Android 12+ 后台不允许启动前台服务：退化成普通后台服务，至少进程活着时连接不断
                degradeToPlainService = true
                val degraded = runCatching { context.startService(intent) }.isSuccess
                if (!degraded) {
                    Log.w(TAG, "前台服务与普通服务都被拒绝（后台启动受限）")
                    emitState("offline", 0, reason = "fgs_denied")
                }
            }
        }

        /**
         * 停止服务（没在跑也是安全空操作）。
         * 先置 `stoppedByUser` 再 stopService，onDestroy 才会放弃自动重启；
         * 同时清 token —— 否则进程重启后会拿旧 token 继续连。
         */
        fun stop(context: Context) {
            NativeSession.init(context)
            NativeSession.stoppedByUser = true
            NativeSession.clear()
            runCatching { StreamCursor.init(context) }
            StreamCursor.reset()
            runCatching { KeepAliveReceiver.cancel(context) }
            runCatching { MessageJobService.cancel(context) }
            runCatching { context.stopService(Intent(context, MessageService::class.java)) }
            emitState("offline", 0, reason = "stopped")
        }
    }
}
