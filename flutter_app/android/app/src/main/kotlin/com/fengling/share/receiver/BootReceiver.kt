package com.fengling.share.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.fengling.share.data.NativeSession
import com.fengling.share.service.MessageService

/**
 * BootReceiver - 开机 / 应用更新后自动恢复后台常驻消息服务（自旧版同文件移植）。
 *
 * 手机重启、系统更新、覆盖安装之后常驻服务不会自己回来，用户不打开 App 就漏消息。
 * 满足「有 token + 不是用户主动停 + 配额没用尽」就把 [MessageService] 拉起来。
 *
 * 注意：receiver 里 NativeSession 还没初始化（只在 Bridge/Service 里 init 过），
 * 必须先 init。整段 runCatching 包住：开机广播崩了会被系统记 Crash，宁可静默失败。
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action !in BOOT_ACTIONS) return

        runCatching {
            val app = context.applicationContext
            NativeSession.init(app)
            if (NativeSession.isActive && !NativeSession.fgsTimedOut) {
                MessageService.start(app)
            }
        }
    }

    companion object {
        private val BOOT_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_LOCKED_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
        )
    }
}
