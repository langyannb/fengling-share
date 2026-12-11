package com.fengling.share.service

/**
 * 补拉决策：纯 Kotlin（不碰 Android / org.json），方便 JVM 单测。
 *
 * 输入是 `pm_conversations` / `social_groups` 两个列表里「每个会话/群的最新一条」，
 * 输出是要补弹的通知与推进后的游标。规则与 WS 实时分支完全一致：
 * - 自己发的、早于游标的、免打扰的群、群系统消息都不弹；
 * - 非成员的群拿不到 WS fanout，也不弹；
 * - 游标只增不减，**没弹的也要推进**（免打扰 / 自己发的都算「已处理」），否则下一轮还会重看。
 */
internal object CatchUpRules {

    /** 一条私聊会话的最新消息（`last`）。 */
    data class PmConversation(
        val convId: Int,
        val peerId: Int,
        val peerName: String,
        val lastId: Int,
        val lastFromMe: Boolean,
        val content: String,
        val image: String,
        val video: String,
    )

    /** 一个群的最新消息（`last_message`）。 */
    data class GroupSummary(
        val groupId: Int,
        val name: String,
        val isMember: Boolean,
        val muted: Boolean,
        val lastId: Int,
        val lastUserId: Int,
        val msgType: String,
        val nickname: String,
        val content: String,
        val image: String,
        val video: String,
    )

    data class PmAlert(
        val convId: Int,
        val nickname: String,
        val fromUser: Int,
        val content: String,
        val image: String,
        val video: String,
    )

    data class GroupAlert(
        val groupId: Int,
        val groupName: String,
        val nickname: String,
        val content: String,
        val image: String,
        val video: String,
    )

    data class Result(
        val pm: List<PmAlert>,
        val groups: List<GroupAlert>,
        val pmCursor: Int,
        val groupCursor: Int,
    )

    fun decide(
        conversations: List<PmConversation>,
        groups: List<GroupSummary>,
        myId: Long,
        pmCursor: Int,
        groupCursor: Int,
    ): Result {
        var pmMax = pmCursor
        var groupMax = groupCursor
        val pm = mutableListOf<PmAlert>()
        val grp = mutableListOf<GroupAlert>()

        for (conv in conversations) {
            if (conv.lastId > pmMax) pmMax = conv.lastId
            if (conv.convId <= 0 || conv.lastId <= pmCursor) continue
            if (conv.lastFromMe) continue
            if (myId > 0 && conv.peerId.toLong() == myId) continue
            pm += PmAlert(
                convId = conv.convId,
                nickname = conv.peerName,
                fromUser = conv.peerId,
                content = conv.content,
                image = conv.image,
                video = conv.video,
            )
        }

        for (g in groups) {
            if (g.lastId > groupMax) groupMax = g.lastId
            if (g.groupId <= 0 || g.lastId <= groupCursor) continue
            if (!g.isMember || g.muted) continue
            if (myId > 0 && g.lastUserId.toLong() == myId) continue
            // 「xxx 加入了群聊」这类系统消息不提醒（与 WS 分支一致）
            if (g.msgType == "system") continue
            grp += GroupAlert(
                groupId = g.groupId,
                groupName = g.name,
                nickname = g.nickname,
                content = g.content,
                image = g.image,
                video = g.video,
            )
        }

        return Result(pm = pm, groups = grp, pmCursor = pmMax, groupCursor = groupMax)
    }
}
