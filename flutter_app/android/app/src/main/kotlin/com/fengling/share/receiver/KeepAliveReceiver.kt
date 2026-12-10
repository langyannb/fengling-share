package com.fengling.share.receiver

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.Log
import com.fengling.share.AppVisibility
import com.fengling.share.data.NativeSession
import com.fengling.share.service.MessageService
import kotlin.concurrent.thread

/**
 * KeepAliveReceiver - 「闹钟守护」心跳（自旧版同文件移植）。
 *
 * 上一轮真机结论（旧代码注释里记录的）：ColorOS 里把 App「锁定」后划掉 -> 3 秒内服务重建；
 * **未锁定**时 ROM 直接拒绝重启服务（`OplusAppStartupManager: prevent restart service`），
 * 只剩 15 分钟的 JobScheduler 兜底，等于收不到消息。
 *
 * 所以用一条自续期的一次性闹钟（约 120 秒）定期把「服务该不该活着」重新摆正：
 * - 进程被杀 -> 走 [ServiceRestartReceiver] 的拉起逻辑；
 * - 服务活着但连接卡死 / 被冻结 -> [MessageService.requestReconnect] 掐断重连。
 *
 * 与旧版的差异：旧版每次 tick 还做一次 HTTP 补拉（为了补弹通知）。补拉现在归 Dart
 * （复用 M1b 的 `HttpCatchUpSource`），原生不再持有消息模型；通知由 M4-2 的 WS 分支负责。
 * 不申请 SCHEDULE_EXACT_ALARM：拿不到精确闹钟就退化成不精确的 set()。
 */
class KeepAliveReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_KEEPALIVE_TICK) return
        val app = context.applicationContext
        // 服务可能刚死，读 session 前先 init
        NativeSession.init(app)
        // goAsync: tick 里可能要等一次 startForegroundService，不卡在 onReceive 里
        val pending = goAsync()
        thread(name = "fls-keepalive-tick") {
            try {
                tick(app)
            } catch (t: Throwable) {
                Log.w(TAG, "守护心跳异常", t)
            } finally {
                // 该不该续期：fgsTimedOut / 用户主动停之后不再续，等前台重建
                NativeSession.init(app)
                if (NativeSession.isActive && !NativeSession.fgsTimedOut) schedule(app)
                runCatching { pending.finish() }
            }
        }
    }

    private fun tick(app: Context) {
        if (!NativeSession.isActive) {
            Log.i(TAG, "守护心跳: 不该跑 (未登录 / 用户已停), 只续期一次")
            return
        }
        if (NativeSession.fgsTimedOut) {
            Log.i(TAG, "守护心跳: 前台服务配额用尽, 等用户打开 App 再恢复")
            return
        }
        if (AppVisibility.isForeground) {
            Log.i(TAG, "守护心跳: App 在前台, 连接由服务维护")
            return
        }
        if (!MessageService.running) {
            Log.i(TAG, "守护心跳: 服务不在跑 -> 拉起常驻服务")
            MessageService.start(app)
            ServiceRestartReceiver.scheduleCheck(app, RETRY_CHECK_MS)
        } else if (MessageService.isStreamStale(STALE_MS)) {
            Log.i(TAG, "守护心跳: 服务在跑但连接卡死 -> 强制重连")
            MessageService.requestReconnect("守护心跳: 连接超过 ${STALE_MS / 1000}s 没有任何帧")
        } else {
            Log.i(TAG, "守护心跳: 服务健康")
        }
        // 进程被冻结时 WS 一帧都收不到，这里补一次会话列表（前台由 Dart 补，原生会直接返回）
        MessageService.requestCatchUp("守护心跳")
    }

    companion object {

        private const val TAG = "FLS_MSG"

        /** 心跳广播：显式组件广播，receiver 不导出，只有系统（alarm）能送到。 */
        const val ACTION_KEEPALIVE_TICK = "com.fengling.share.KEEPALIVE_TICK"

        private const val REQUEST_CODE = 1004

        /** 心跳间隔：约 120 秒（doze 下系统会放宽到约 9 分钟，认了）。 */
        const val TICK_MS = 120_000L

        /** 超过这个时间没有任何帧（业务 ping 每 15 秒一轮）就算连接卡死。 */
        const val STALE_MS = 180_000L

        private const val RETRY_CHECK_MS = 30_000L

        private fun pendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, KeepAliveReceiver::class.java).apply {
                action = ACTION_KEEPALIVE_TICK
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /** 排下一次心跳。幂等（同一个 PendingIntent，FLAG_UPDATE_CURRENT），每次把时间往后推。 */
        fun schedule(context: Context) {
            val am = context.getSystemService(AlarmManager::class.java) ?: return
            val at = SystemClock.elapsedRealtime() + TICK_MS
            val ok = runCatching {
                am.setExactAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    at,
                    pendingIntent(context),
                )
            }.isSuccess
            if (!ok) {
                // 没有 SCHEDULE_EXACT_ALARM 权限 / 系统不给精确闹钟：退化成不精确的，一样能醒
                runCatching {
                    am.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pendingIntent(context))
                }.onFailure { Log.w(TAG, "守护心跳: 排闹钟失败", it) }
            }
        }

        /** 用户主动停 / 退出登录时取消，避免一条永远醒来却什么都不做的闹钟。 */
        fun cancel(context: Context) {
            val am = context.getSystemService(AlarmManager::class.java) ?: return
            runCatching { am.cancel(pendingIntent(context)) }
        }
    }
}
