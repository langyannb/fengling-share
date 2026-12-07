package com.fengling.share.service

import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.Context
import android.util.Log
import com.fengling.share.data.NativeSession

/**
 * MessageJobService - 常驻消息服务的「周期看护」（自旧版同文件移植）。
 *
 * 由 [MessageService.start] 注册（15 分钟一次，`setPersisted(true)` —— 重启手机后依然有效），
 * 每次触发只做一件事：该跑而没在跑，就把它拉起来。
 *
 * 为什么非要有它：App 被划掉 / 被 ROM 深度清理时进程是**直接被杀**的，
 * `onDestroy` 根本不会执行 —— 也就没机会排 AlarmManager 闹钟；只有写进系统的持久化
 * 周期任务能在随机窗口里把新进程叫起来。
 *
 * 与旧版一致的三重闸门：有 token、不是用户主动停、前台服务配额没用尽。
 * 必须在 manifest 里声明 `android:permission="android.permission.BIND_JOB_SERVICE"`。
 */
class MessageJobService : JobService() {

    override fun onStartJob(params: JobParameters?): Boolean {
        runCatching {
            NativeSession.init(applicationContext)
            val shouldRun = NativeSession.isActive && !NativeSession.fgsTimedOut
            Log.i(
                TAG,
                "周期看护任务触发: 该跑=$shouldRun 服务在跑=${MessageService.running}",
            )
            if (shouldRun && !MessageService.running) MessageService.start(applicationContext)
        }.onFailure { Log.w(TAG, "周期看护任务出错", it) }
        // 同步就做完了，不需要系统再回调 onStopJob
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = false

    companion object {
        /** 与 MessageService 用同一个日志 tag，核对时看一条日志就够。 */
        private const val TAG = "FLS_MSG"

        private const val JOB_ID_WATCHDOG = 1002

        /** 用户主动停时取消周期任务，免得一条永远空转的 job 留在系统里。 */
        fun cancel(context: Context) {
            val js = runCatching {
                context.getSystemService(JobScheduler::class.java)
            }.getOrNull() ?: return
            runCatching { js.cancel(JOB_ID_WATCHDOG) }
        }
    }
}
