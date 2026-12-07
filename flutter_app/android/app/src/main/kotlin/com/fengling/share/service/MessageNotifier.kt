package com.fengling.share.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.fengling.share.MainActivity

/**
 * 通知单例（自旧版 `service/MessageNotifier.kt` 移植）。
 *
 * 渠道 id / 通知 id / 参数**一次定好、永不改名**：渠道创建参数在系统里是固定的，
 * 改声音或重要级必须删渠道重建，会把用户的静音选择一起重置。所以下面的常量
 * 与旧版保持一致（`msg_keepalive` / 2000+convId / 3000+groupId），保住已有用户的手动设置。
 */
object MessageNotifier {

    /** 常驻通知（前台服务必须有一条）：静音、无震动、不显示角标。 */
    const val CHANNEL_KEEPALIVE = "msg_keepalive"

    /** 系统与更新：保活降级说明、权限提醒。低优先级、静音。 */
    const val CHANNEL_SYSTEM = "msg_system"

    /** 常驻（保活）通知 id。 */
    const val NOTIF_ID_KEEPALIVE = 1000

    /** 前台服务起不来 / 超时降级的说明通知 id。 */
    const val NOTIF_ID_DEGRADED = 1003

    /** 小图标用系统自带的，免得为一个 24dp 图标加一份 mipmap。 */
    private const val SMALL_ICON = android.R.drawable.stat_notify_chat

    /**
     * 幂等建渠道（已存在是空操作，不会重置用户设置）。
     * 每个渠道必须建在 `kotlin` 侧一次就好，Dart 不再重复注册。
     */
    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return

        val keepalive = NotificationChannel(
            CHANNEL_KEEPALIVE,
            "后台消息接收",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "保持后台消息连接，常驻一条不打扰的通知"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }

        val system = NotificationChannel(
            CHANNEL_SYSTEM,
            "系统与更新",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "保活降级说明、权限提醒、版本更新"
            setShowBadge(false)
        }

        manager.createNotificationChannel(keepalive)
        manager.createNotificationChannel(system)
    }

    /** Android 13+ 没有 POST_NOTIFICATIONS 时 notify 会静默失败，先问一句免得白忙。 */
    fun canNotify(context: Context): Boolean =
        runCatching { NotificationManagerCompat.from(context).areNotificationsEnabled() }
            .getOrDefault(false)

    /** 常驻通知：标题「风铃分享库」，正文「正在接收消息」。 */
    fun keepAlive(context: Context, unread: Int = 0): Notification {
        val text = if (unread > 0) "正在接收消息 · 未读 $unread" else "正在接收消息"
        val pi = PendingIntent.getActivity(
            context,
            NOTIF_ID_KEEPALIVE,
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(context, CHANNEL_KEEPALIVE)
            .setSmallIcon(SMALL_ICON)
            .setContentTitle("风铃分享库")
            .setContentText(text)
            .setContentIntent(pi)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setSilent(true)
            .build()
    }

    /** 降级说明（前台服务被系统拒绝 / 配额超时）：自动消失，不打扰。 */
    fun notifyDegraded(context: Context) {
        if (!canNotify(context)) return
        runCatching {
            val notification = NotificationCompat.Builder(context, CHANNEL_SYSTEM)
                .setSmallIcon(SMALL_ICON)
                .setContentTitle("风铃分享库")
                .setContentText("后台实时连接已暂停，打开 App 后恢复")
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            NotificationManagerCompat.from(context).notify(NOTIF_ID_DEGRADED, notification)
        }
    }
}
