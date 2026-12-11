package com.fengling.share.service

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 补拉决策：自己发的 / 早于游标 / 免打扰 / 群系统消息都不能弹，
 * 但游标必须照样推进（否则每轮唤醒都会重看同一批）。
 */
class CatchUpRulesTest {

    private fun pm(
        convId: Int = 3,
        peerId: Int = 28,
        lastId: Int = 10,
        mine: Boolean = false,
    ) = CatchUpRules.PmConversation(
        convId = convId,
        peerId = peerId,
        peerName = "览夜",
        lastId = lastId,
        lastFromMe = mine,
        content = "在吗",
        image = "",
        video = "",
    )

    private fun group(
        groupId: Int = 8,
        lastId: Int = 20,
        member: Boolean = true,
        muted: Boolean = false,
        userId: Int = 28,
        msgType: String = "",
    ) = CatchUpRules.GroupSummary(
        groupId = groupId,
        name = "风铃群",
        isMember = member,
        muted = muted,
        lastId = lastId,
        lastUserId = userId,
        msgType = msgType,
        nickname = "览夜",
        content = "大家好",
        image = "",
        video = "",
    )

    @Test
    fun `新私聊补一条，游标推进到最后一条`() {
        val r = CatchUpRules.decide(listOf(pm(lastId = 10)), emptyList(), myId = 1, pmCursor = 5, groupCursor = 0)
        assertEquals(1, r.pm.size)
        assertEquals(3, r.pm[0].convId)
        assertEquals("览夜", r.pm[0].nickname)
        assertEquals(10, r.pmCursor)
    }

    @Test
    fun `自己发的和早于游标的都不弹，游标仍然只增`() {
        val r = CatchUpRules.decide(
            listOf(pm(convId = 3, lastId = 10, mine = true), pm(convId = 4, lastId = 4)),
            emptyList(),
            myId = 1,
            pmCursor = 5,
            groupCursor = 0,
        )
        assertTrue(r.pm.isEmpty())
        assertEquals(10, r.pmCursor)
    }

    @Test
    fun `免打扰、系统消息、非成员、自己发的群消息都不弹`() {
        val r = CatchUpRules.decide(
            emptyList(),
            listOf(
                group(groupId = 1, lastId = 21, muted = true),
                group(groupId = 2, lastId = 22, msgType = "system"),
                group(groupId = 3, lastId = 23, member = false),
                group(groupId = 4, lastId = 24, userId = 1),
                group(groupId = 5, lastId = 25),
            ),
            myId = 1,
            pmCursor = 0,
            groupCursor = 20,
        )
        assertEquals(1, r.groups.size)
        assertEquals(5, r.groups[0].groupId)
        assertEquals(25, r.groupCursor)
    }

    @Test
    fun `全部是旧消息时游标不变`() {
        val r = CatchUpRules.decide(
            listOf(pm(lastId = 10)),
            listOf(group(lastId = 20)),
            myId = 1,
            pmCursor = 10,
            groupCursor = 20,
        )
        assertTrue(r.pm.isEmpty())
        assertTrue(r.groups.isEmpty())
        assertEquals(10, r.pmCursor)
        assertEquals(20, r.groupCursor)
    }
}
