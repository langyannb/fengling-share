package com.fengling.share.receiver

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.fengling.share.data.NativeSession
import com.fengling.share.data.safeInt
import com.fengling.share.service.MessageService

/**
 * ServiceRestartReceiver - 被划掉 / 被杀之后把常驻消息服务拉回来（自旧版同文件移植）。
 *
 * 触发链路：MessageService 排下 AlarmManager 闹钟（requestCode 1001，
 * action = [MessageService.ACTION_RESTART_SERVICE]）-> 这里收到 -> 重新 start 服务。
 *
 * 三重闸门，缺一不可 —— 用户主动关掉的开关绝不会被这个广播重新打开：
 * 1. `NativeSession.isActive`（有 token 且不是用户主动停）；
 * 2. `!NativeSession.fgsTimedOut`（后台启动配额已用尽时拉了也会立刻超时）；
 * 3. 服务真的不在跑。
 *
 * 重试策略（旧版契约 C14）：拉起是异步的，receiver 看不到成败，所以每次拉起后
 * 30 秒复查一次，最多连续 3 次；计数写 SP（`svc_restart`），进程被杀也不清零。
 */
class ServiceRestartReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MessageService.ACTION_RESTART_SERVICE) return
        val app = context.applicationContext
        runCatching {
            NativeSession.init(app)

            if (!NativeSession.isActive || NativeSession.fgsTimedOut) {
                Log.i(
                    TAG,
                    "收到重启请求但不需要重启: active=${NativeSession.isActive} " +
                        "超时=${NativeSession.fgsTimedOut}",
                )
                setAttempts(app, 0)
                return
            }
            if (MessageService.running) {
                setAttempts(app, 0)
                return
            }

            val n = attempts(app) + 1
            setAttempts(app, n)
            Log.i(TAG, "第 $n 次拉起常驻消息服务")
            MessageService.start(app)

            if (n <= MAX_ATTEMPTS) {
                scheduleCheck(app, RETRY_CHECK_MS)
            } else {
                Log.w(TAG, "已连续尝试 $n 次, 停止密集重试, 交给 15 分钟的周期看护任务")
            }
        }.onFailure { Log.w(TAG, "处理服务重启请求出错", it) }
    }

    private fun attempts(context: Context): Int = prefs(context).safeInt(KEY_ATTEMPTS, 0)

    private fun setAttempts(context: Context, n: Int) {
        prefs(context).edit().putInt(KEY_ATTEMPTS, n).apply()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    companion object {
        private const val TAG = "FLS_MSG"
        private const val PREFS_NAME = "svc_restart"
        private const val KEY_ATTEMPTS = "attempts"
        private const val REQUEST_CODE = 1001

        private const val RETRY_CHECK_MS = 30_000L
        private const val MAX_ATTEMPTS = 3

        private fun pending(context: Context): PendingIntent {
            val intent = Intent(context, ServiceRestartReceiver::class.java).apply {
                action = MessageService.ACTION_RESTART_SERVICE
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /** 排一次复查（守护心跳把服务拉起来后也排同一条）。 */
        fun scheduleCheck(context: Context, delayMs: Long) {
            runCatching {
                val am = context.getSystemService(AlarmManager::class.java)
                if (am == null) {
                    Log.w(TAG, "拿不到 AlarmManager, 不再安排复查, 交给周期任务")
                    return@runCatching
                }
                val at = System.currentTimeMillis() + delayMs
                val pi = pending(context)
                val exact = runCatching {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                    true
                }.getOrDefault(false)
                if (!exact) am.set(AlarmManager.RTC_WAKEUP, at, pi)
                Log.i(TAG, "已排定 ${delayMs / 1000} 秒后复查 (exact=$exact)")
            }.onFailure { Log.w(TAG, "排复查闹钟失败", it) }
        }
    }
}
