package com.fengling.share.data

import android.content.Context
import android.content.SharedPreferences
import android.util.Log

/**
 * WS 游标 /「已处理过的最大 id」持久化（自旧版 `data/StreamCursor.kt` 移植）。
 *
 * 服务端 `/ws` 的语义：`pm_id/group_id <= 0` = 从现在开始（服务端取该表 MAX(id)），
 * `> 0` = 从该 id 之后开始推。游标只增不减；换账号必须归零，
 * 否则会拿上一个账号的消息 id 当基线，把新账号的历史消息当「积压」重放。
 *
 * 写者只有原生（设计 §3.5）：Dart 只通过 `cursor` / `setCursor` 读写，
 * 不再维护第二份 `ws_pm_id`。
 */
object StreamCursor {

    private const val TAG = "FLS_MSG"
    private const val PREFS_NAME = "fls_stream_cursor"
    private const val KEY_PM = "sse_last_pm_id"
    private const val KEY_GROUP = "sse_last_group_id"
    private const val KEY_OWNER = "sse_owner_uid"

    @Volatile
    private var prefs: SharedPreferences? = null

    /** 初始化 / 换账号检查。幂等，Service、Receiver 都可以随时调。 */
    fun init(context: Context) {
        val p = prefs ?: runCatching {
            context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        }.getOrNull() ?: return
        prefs = p
        NativeSession.init(context)
        val me = NativeSession.userId
        // 旧 Kotlin 版在同一个文件里用 putInt 写 owner：直接 getLong 会 ClassCastException，
        // 覆盖安装后服务在 onCreate 里崩掉（整包闪退）。读不出就当没有 owner，重新归零。
        val saved = runCatching { p.getLong(KEY_OWNER, -1L) }
            .getOrElse { runCatching { p.getInt(KEY_OWNER, -1).toLong() }.getOrDefault(-1L) }
        if (saved != me) {
            runCatching { p.edit().putLong(KEY_OWNER, me).putInt(KEY_PM, 0).putInt(KEY_GROUP, 0).commit() }
            Log.i(TAG, "游标: 账号变更 -> 归零 (当前 uid=$me, 原 uid=$saved)")
        }
    }

    val lastPmId: Int
        get() = runCatching { prefs?.getInt(KEY_PM, 0) ?: 0 }.getOrDefault(0)

    val lastGroupId: Int
        get() = runCatching { prefs?.getInt(KEY_GROUP, 0) ?: 0 }.getOrDefault(0)

    /** 只增不减；用 commit() 是为了「刚记下游标就被 ROM 杀掉」时不丢。 */
    fun markPm(id: Int) {
        val p = prefs ?: return
        runCatching {
            if (id <= 0 || id <= p.getInt(KEY_PM, 0)) return@runCatching
            p.edit().putInt(KEY_PM, id).commit()
        }
    }

    fun markGroup(id: Int) {
        val p = prefs ?: return
        runCatching {
            if (id <= 0 || id <= p.getInt(KEY_GROUP, 0)) return@runCatching
            p.edit().putInt(KEY_GROUP, id).commit()
        }
    }

    /** Dart 补拉后把见到过的最大 id 写回来（仍然只增不减）。 */
    fun markBoth(pmId: Int, groupId: Int) {
        markPm(pmId)
        markGroup(groupId)
    }

    /** 归零（退出登录 / 换账号时用）。 */
    fun reset() {
        val p = prefs ?: return
        runCatching { p.edit().putInt(KEY_PM, 0).putInt(KEY_GROUP, 0).commit() }
        Log.i(TAG, "游标: 已归零")
    }
}
