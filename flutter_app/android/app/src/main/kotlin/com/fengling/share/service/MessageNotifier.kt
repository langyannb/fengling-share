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
import java.util.concurrent.ConcurrentHashMap

/**
 * 通知单例（自旧版 `service/MessageNotifier.kt` 移植 + M4-2 的渠道拆分）。
 *
 * 渠道 id 与参数**一次定好、永不改名**：渠道创建参数在系统里是固定的，
 * 改声音或重要级必须删渠道重建，会把用户的静音选择一起重置。
 *
 * 渠道一览（名称是用户可见的中文）：
 * | id | 名称 | 重要级 | 用途 |
 * |---|---|---|---|
 * | `msg_keepalive` | 后台消息接收 | LOW，静音 | 前台服务常驻通知（id 1000） |
 * | `msg_pm` | 私聊消息 | HIGH，铃声+震动 | 私聊（id 2000+convId） |
 * | `msg_group` | 群聊消息 | HIGH，铃声+震动 | 群（id 3000+groupId） |
 * | `msg_activity` | 系统与活动 | LOW，静音 | 保活降级说明、抽奖（id 1003） |
 *
 * 归类策略：同一会话只保留一条通知（id 复用覆盖），用 `setGroup` 归到同一个通知组，
 * 多会话时再挂一条 summary，避免刷屏；单会话累计 5 条后正文折叠成「N 条新消息」。
 */
object MessageNotifier {

    /** 常驻通知（前台服务必须有一条）：静音、无震动、不显示角标。 */
    const val CHANNEL_KEEPALIVE = "msg_keepalive"

    /** 私聊消息：有声音与震动。 */
    const val CHANNEL_PM = "msg_pm"

    /** 群聊消息：有声音与震动。 */
    const val CHANNEL_GROUP = "msg_group"

    /** 系统与活动：低优先级、静音（降级说明、以后接的抽奖）。 */
    const val CHANNEL_ACTIVITY = "msg_activity"

    const val NOTIF_ID_KEEPALIVE = 1000
    const val NOTIF_ID_DEGRADED = 1003
    const val NOTIF_ID_SUMMARY = 1999

    /** 私聊通知 id 基址：实际 id = 2000 + convId；群 = 3000 + groupId。 */
    const val NOTIF_ID_PM_BASE = 2000
    const val NOTIF_ID_GROUP_BASE = 3000

    /** 所有消息通知共用的通知组。 */
    const val GROUP_KEY = "fls_msg"

    /** 通知点击后交给 Flutter 的 extra 名（冷启动读 intent，热启动走 onNewIntent）。 */
    const val EXTRA_OPEN_PM_CONV = "open_pm_conv"
    const val EXTRA_OPEN_GROUP = "open_group"

    /** 单会话折叠阈值：第 5 条起正文改成「N 条新消息」。 */
    private const val COLLAPSE_AFTER = 5

    /** 小图标用系统自带的，免得为一个 24dp 图标加一份 mipmap。 */
    private const val SMALL_ICON = android.R.drawable.stat_notify_chat

    /** 每个会话收到了几条（进程内计数，进程重启归零）。 */
    private val counts = ConcurrentHashMap<String, Int>()

    /** 幂等建渠道（已存在是空操作，不会重置用户设置）。 */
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

        val pm = NotificationChannel(
            CHANNEL_PM,
            "私聊消息",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "有人给你发私聊时提醒"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 200, 120, 200)
            setShowBadge(true)
        }

        val group = NotificationChannel(
            CHANNEL_GROUP,
            "群聊消息",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "群里有人发消息时提醒"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 200, 120, 200)
            setShowBadge(true)
        }

        val activity = NotificationChannel(
            CHANNEL_ACTIVITY,
            "系统与活动",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "保活降级说明、抽奖中奖等系统提醒"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }

        manager.createNotificationChannel(keepalive)
        manager.createNotificationChannel(pm)
        manager.createNotificationChannel(group)
        manager.createNotificationChannel(activity)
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

    /** 降级说明（前台服务被拒绝 / 配额超时）：自动消失，不打扰。 */
    fun notifyDegraded(context: Context) {
        if (!canNotify(context)) return
        runCatching {
            val notification = NotificationCompat.Builder(context, CHANNEL_ACTIVITY)
                .setSmallIcon(SMALL_ICON)
                .setContentTitle("风铃分享库")
                .setContentText("后台实时连接已暂停，打开 App 后恢复")
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            NotificationManagerCompat.from(context).notify(NOTIF_ID_DEGRADED, notification)
        }
    }

    /** 私聊：每个会话一条，id = 2000 + convId，新消息覆盖旧的那条。 */
    fun notifyPm(
        context: Context,
        convId: Int,
        nickname: String,
        fromUser: Int,
        content: String,
        image: String = "",
        video: String = "",
    ) {
        val key = "pm:$convId"
        val count = bump(key)
        post(
            context = context,
            channel = CHANNEL_PM,
            id = NOTIF_ID_PM_BASE + convId,
            title = nickname.ifBlank { "用户 $fromUser" },
            body = bodyFor(count, summaryOf(content, image, video)),
            count = count,
            pmConvId = convId,
            groupId = 0,
        )
    }

    /** 群：每个群一条，id = 3000 + groupId。 */
    fun notifyGroup(
        context: Context,
        groupId: Int,
        groupName: String,
        nickname: String,
        content: String,
        image: String = "",
        video: String = "",
    ) {
        val key = "group:$groupId"
        val count = bump(key)
        val who = nickname.ifBlank { "有人" }
        post(
            context = context,
            channel = CHANNEL_GROUP,
            id = NOTIF_ID_GROUP_BASE + groupId,
            title = groupName.ifBlank { "群 $groupId" },
            body = bodyFor(count, "$who：${summaryOf(content, image, video)}"),
            count = count,
            pmConvId = 0,
            groupId = groupId,
        )
    }

    /** App 回到前台后清掉进程内计数，下次进后台从 1 开始。 */
    fun resetCounters() {
        counts.clear()
    }

    /**
     * 用户打开/读完某个会话时撤掉它的通知（Dart 上报 `read` 时调）。
     * 前台也会弹通知，靠这一步避免「正在看的聊天还挂在状态栏」。
     */
    fun cancelConversation(context: Context, pmConvId: Int, groupId: Int) {
        val id = when {
            groupId > 0 -> NOTIF_ID_GROUP_BASE + groupId
            pmConvId > 0 -> NOTIF_ID_PM_BASE + pmConvId
            else -> return
        }
        counts.remove(if (groupId > 0) "group:$groupId" else "pm:$pmConvId")
        runCatching { NotificationManagerCompat.from(context).cancel(id) }
        refreshSummary(context)
    }

    private fun bump(key: String): Int = counts.merge(key, 1) { old, _ -> old + 1 } ?: 1

    /** 第 5 条起折叠成「N 条新消息」，但不吞掉最新一条的摘要。 */
    private fun bodyFor(count: Int, latest: String): String =
        if (count >= COLLAPSE_AFTER) "$count 条新消息 · $latest" else latest

    private fun summaryOf(content: String, image: String, video: String): String {
        val prefix = buildString {
            if (image.isNotBlank()) append("[图片]")
            if (video.isNotBlank()) append("[视频]")
        }
        return when {
            content.isBlank() -> prefix.ifBlank { "新消息" }
            prefix.isEmpty() -> content
            else -> "$prefix $content"
        }
    }

    private fun post(
        context: Context,
        channel: String,
        id: Int,
        title: String,
        body: String,
        count: Int,
        pmConvId: Int,
        groupId: Int,
    ) {
        if (!canNotify(context)) return
        runCatching {
            val intent = Intent(context, MainActivity::class.java).apply {
                // CLEAR_TOP + singleTop：App 已在前台/后台时走 onNewIntent，不会叠出第二个 Activity
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                if (groupId > 0) {
                    putExtra(EXTRA_OPEN_GROUP, groupId)
                } else {
                    putExtra(EXTRA_OPEN_PM_CONV, pmConvId)
                }
            }
            val pi = PendingIntent.getActivity(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val notification = NotificationCompat.Builder(context, channel)
                .setSmallIcon(SMALL_ICON)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(pi)
                .setAutoCancel(true)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setGroup(GROUP_KEY)
                .setNumber(count)
                .setWhen(System.currentTimeMillis())
                .build()
            NotificationManagerCompat.from(context).notify(id, notification)
            refreshSummary(context)
        }
    }

    /** 两个以上会话有通知时挂一条静音 summary，通知栏收成一组。 */
    private fun refreshSummary(context: Context) {
        val manager = NotificationManagerCompat.from(context)
        runCatching {
            if (counts.size <= 1) {
                manager.cancel(NOTIF_ID_SUMMARY)
                return@runCatching
            }
            val summary = NotificationCompat.Builder(context, CHANNEL_ACTIVITY)
                .setSmallIcon(SMALL_ICON)
                .setContentTitle("风铃分享库")
                .setContentText("${counts.size} 个会话有新消息")
                .setGroup(GROUP_KEY)
                .setGroupSummary(true)
                .setAutoCancel(true)
                .setOnlyAlertOnce(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            manager.notify(NOTIF_ID_SUMMARY, summary)
        }
    }
}
