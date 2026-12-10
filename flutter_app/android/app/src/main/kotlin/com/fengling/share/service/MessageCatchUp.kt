package com.fengling.share.service

import android.content.Context
import android.util.Log
import com.fengling.share.AppVisibility
import com.fengling.share.data.NativeSession
import com.fengling.share.data.StreamCursor
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 后台补拉：进程被 ROM 冻结时 WS 一帧都收不到，`/ws` 也不重放历史，
 * 于是「消息到了但没有任何提示」。这里在后台每次唤醒时拉一次会话列表，
 * 和 [StreamCursor] 比大小，把漏掉的最新一条补成系统通知。
 *
 * 与旧 Kotlin 版 `service/MessageCatchUp.kt` 同一套规则（去重、免打扰、自己发的），
 * 只是不再维护第二份消息模型：只取「每个会话/群的最新一条」，更早的积压交给
 * 聊天页按需加载，避免一次补拉刷一屏通知。
 *
 * 前台不跑：那时 WS 是活的，Dart 的 `HttpCatchUpSource` 会补，原生别抢游标。
 */
object MessageCatchUp {

    private const val TAG = "FLS_MSG"

    /** 同一时刻只跑一轮；唤醒很频繁，别把请求叠起来。 */
    private val running = AtomicBoolean(false)

    private val client by lazy {
        OkHttpClient.Builder()
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(8, TimeUnit.SECONDS)
            .build()
    }

    /** 后台线程调用；前台 / 未登录 / 已在跑都直接返回。 */
    fun pull(context: Context, reason: String) {
        if (AppVisibility.isForeground) return
        NativeSession.init(context)
        if (!NativeSession.isActive) return
        if (!running.compareAndSet(false, true)) return
        val started = System.currentTimeMillis()
        try {
            val api = apiBase() ?: return
            val token = NativeSession.token
            val basePm = StreamCursor.lastPmId
            val baseGrp = StreamCursor.lastGroupId
            // 游标 0 = 还没有基线（首连的 hello 会落盘），语义是「从现在开始」，不重放历史
            if (basePm <= 0 && baseGrp <= 0) {
                Log.i(TAG, "补拉($reason): 游标为 0，跳过")
                return
            }

            val conversations = fetch("$api?action=pm_conversations", token)?.let(::parseConversations)
            val groups = fetch("$api?action=social_groups", token)?.let(::parseGroups)
            if (conversations == null && groups == null) {
                Log.w(TAG, "补拉($reason): 会话列表与群列表都拉取失败")
                return
            }

            val plan = CatchUpRules.decide(
                conversations = conversations.orEmpty(),
                groups = groups.orEmpty(),
                myId = NativeSession.userId,
                pmCursor = basePm,
                groupCursor = baseGrp,
            )
            MessageNotifier.ensureChannels(context)
            for (item in plan.pm) {
                Log.i(TAG, "补拉($reason): 私聊 conv=${item.convId} 有新消息")
                MessageNotifier.notifyPm(
                    context = context,
                    convId = item.convId,
                    nickname = item.nickname,
                    fromUser = item.fromUser,
                    content = item.content,
                    image = item.image,
                    video = item.video,
                )
            }
            for (item in plan.groups) {
                Log.i(TAG, "补拉($reason): 群 ${item.groupId} 有新消息")
                MessageNotifier.notifyGroup(
                    context = context,
                    groupId = item.groupId,
                    groupName = item.groupName,
                    nickname = item.nickname,
                    content = item.content,
                    image = item.image,
                    video = item.video,
                )
            }
            // 只增不减：没弹的（免打扰 / 自己发的）也算处理过，否则每轮都会重看
            StreamCursor.markPm(plan.pmCursor)
            StreamCursor.markGroup(plan.groupCursor)
            Log.i(
                TAG,
                "补拉($reason): 完成 补弹=${plan.pm.size + plan.groups.size} " +
                    "耗时=${System.currentTimeMillis() - started}ms " +
                    "游标 pm=$basePm->${plan.pmCursor} grp=$baseGrp->${plan.groupCursor}",
            )
        } catch (t: Throwable) {
            Log.w(TAG, "补拉($reason) 异常", t)
        } finally {
            running.set(false)
        }
    }

    /**
     * `.../ws` -> `.../api.php`：原生只存了 WS 地址，接口地址由它反推
     * （[com.fengling.share.data.NativeSession.endpoint] 是 Dart 从 api_base 推出来的）。
     */
    private fun apiBase(): String? {
        val ws = NativeSession.endpoint.trim()
        val http = when {
            ws.startsWith("wss://") -> "https://" + ws.substring(6)
            ws.startsWith("ws://") -> "http://" + ws.substring(5)
            else -> return null
        }
        val idx = http.lastIndexOf("/ws")
        if (idx <= 0) return null
        return http.substring(0, idx) + "/api.php"
    }

    /** 信封 `{code,msg,data}`，只有 code == 0 才拿 data。 */
    private fun fetch(url: String, token: String): JSONObject? = runCatching {
        val request = Request.Builder()
            .url(url)
            .header("Authorization", "Bearer $token")
            .header("Accept", "application/json")
            .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) return@use null
            val body = response.body?.string().orEmpty()
            val root = JSONObject(body)
            if (root.optInt("code", -1) != 0) return@use null
            root.optJSONObject("data")
        }
    }.getOrNull()

    private fun parseConversations(data: JSONObject): List<CatchUpRules.PmConversation> {
        val list = data.optJSONArray("list") ?: return emptyList()
        val out = ArrayList<CatchUpRules.PmConversation>(list.length())
        for (i in 0 until list.length()) {
            val row = list.optJSONObject(i) ?: continue
            val last = row.optJSONObject("last") ?: continue
            val peer = row.optJSONObject("user")
            val peerId = peer?.optInt("id", 0) ?: 0
            val name = peer?.optString("nickname").orEmpty().ifBlank {
                peer?.optString("username").orEmpty()
            }.ifBlank { if (peerId > 0) "用户 $peerId" else "新消息" }
            out += CatchUpRules.PmConversation(
                convId = row.optInt("conv_id", 0),
                peerId = peerId,
                peerName = name,
                lastId = last.optInt("id", 0),
                lastFromMe = last.optInt("mine", 0) == 1,
                content = last.optString("content"),
                image = last.optString("image"),
                video = last.optString("video"),
            )
        }
        return out
    }

    private fun parseGroups(data: JSONObject): List<CatchUpRules.GroupSummary> {
        val list = data.optJSONArray("list") ?: return emptyList()
        val out = ArrayList<CatchUpRules.GroupSummary>(list.length())
        for (i in 0 until list.length()) {
            val row = list.optJSONObject(i) ?: continue
            val last = row.optJSONObject("last_message") ?: continue
            val groupId = row.optInt("id", 0)
            out += CatchUpRules.GroupSummary(
                groupId = groupId,
                name = row.optString("name").ifBlank { "群 $groupId" },
                isMember = row.optInt("is_member", 0) == 1,
                muted = row.optInt("muted", 0) == 1,
                lastId = last.optInt("id", 0),
                lastUserId = last.optInt("user_id", 0),
                msgType = last.optString("msg_type"),
                nickname = last.optString("nickname"),
                content = last.optString("content"),
                image = last.optString("image"),
                video = last.optString("video"),
            )
        }
        return out
    }
}
