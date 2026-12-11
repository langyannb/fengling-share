package com.fengling.share.data

import android.content.Context
import android.content.SharedPreferences

/**
 * 原生层的登录态（token / userId / WS 地址）。
 *
 * 为什么单独一个 SP 文件：旧版 `fengling_user` 是 Dart 与旧 Kotlin 共用的，
 * 退出登录后里面**仍留着 token**。原生若从那里读，用户点了「退出」也会被
 * 后台服务拿旧 token 重新连上，等于会话复活。这里只接受 Dart 显式推过来的值，
 * `stop()` 时一并清空。
 *
 * 同时保存两个保活标记：
 * - `stopped_by_user`：用户主动停（退出登录 / 关开关），receiver 一律不得再拉起；
 * - `fgs_timed_out`：targetSdk 37 下 dataSync 前台服务超了 24h/6h 上限，
 *   在被拒配额内不再由后台路径硬拉，等用户下次打开 App（前台）再重置。
 */
object NativeSession {

    private const val PREFS_NAME = "fls_native_session"
    private const val KEY_TOKEN = "token"
    private const val KEY_USER_ID = "user_id"
    private const val KEY_ENDPOINT = "ws_endpoint"
    private const val KEY_STOPPED = "stopped_by_user"
    private const val KEY_TIMED_OUT = "fgs_timed_out"

    @Volatile
    private var prefs: SharedPreferences? = null

    fun init(context: Context) {
        if (prefs != null) return
        prefs = runCatching {
            context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        }.getOrNull()
    }

    /** Dart 登录 / 刷新 token 后推过来。`stop()` 时不清 endpoint，重启后仍能复用。 */
    fun save(token: String, userId: Long, endpoint: String) {
        val p = prefs ?: return
        runCatching {
            p.edit()
                .putString(KEY_TOKEN, token)
                .putLong(KEY_USER_ID, userId)
                .putString(KEY_ENDPOINT, endpoint)
                .putBoolean(KEY_STOPPED, false)
                .putBoolean(KEY_TIMED_OUT, false)
                .commit()
        }
    }

    /** 退出登录：清 token 与用户，保住 endpoint 与「用户主动停」标记。 */
    fun clear() {
        val p = prefs ?: return
        runCatching {
            p.edit()
                .remove(KEY_TOKEN)
                .putLong(KEY_USER_ID, 0L)
                .putBoolean(KEY_STOPPED, true)
                .commit()
        }
    }

    val token: String
        get() = prefs?.safeString(KEY_TOKEN, "") ?: ""

    val userId: Long
        get() = prefs?.safeLong(KEY_USER_ID, 0L) ?: 0L

    val endpoint: String
        get() = prefs?.safeString(KEY_ENDPOINT, "") ?: ""

    /** 用户主动停：receiver / JobService 不得再拉起服务。 */
    var stoppedByUser: Boolean
        get() = prefs?.safeBoolean(KEY_STOPPED, false) ?: false
        set(value) {
            runCatching { prefs?.edit()?.putBoolean(KEY_STOPPED, value)?.commit() }
        }

    /** 前台服务配额用尽（onTimeout）：后台路径不再硬拉，等前台重建。 */
    var fgsTimedOut: Boolean
        get() = prefs?.safeBoolean(KEY_TIMED_OUT, false) ?: false
        set(value) {
            runCatching { prefs?.edit()?.putBoolean(KEY_TIMED_OUT, value)?.commit() }
        }

    /** 该不该有连接：有 token 且不是用户主动停的。 */
    val isActive: Boolean
        get() = token.isNotBlank() && !stoppedByUser
}
