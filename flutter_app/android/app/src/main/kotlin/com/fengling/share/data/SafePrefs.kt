package com.fengling.share.data

import android.content.SharedPreferences
import android.util.Log

/**
 * 跨版本 SharedPreferences 的安全读取。
 *
 * 旧 Compose 版和新原生层共用同一批 SP 文件（`fls_stream_cursor` /
 * `svc_restart` / `fengling_downloads`），同一个 key 在不同版本可能落成
 * Int / Long / String。`getLong` / `getInt` 是直接强转，类型不符会抛
 * `ClassCastException`；这些读点又都在 `Service.onCreate` 之类的主线程上，
 * 一抛就是整包闪退。
 *
 * 统一用 `getAll()` 拿到 Object 再按实际类型转换：能转的值原样转
 * （Int→Long、数字字符串→数字），转不了才回落默认值并打一条 log。
 * 只放宽「怎么读」，不改变值的含义——能读出来的游标仍按原值参与比较，
 * 不会因为兜底被归零。
 */
internal object SafePrefs {
    private const val TAG = "FLS_PREFS"

    /** 单测替换成收集器；生产默认写 logcat。 */
    var log: (String) -> Unit = { message -> Log.w(TAG, message) }

    fun long(values: Map<String, Any?>, key: String, fallback: Long): Long =
        read(values, key, "Long", fallback) { raw ->
            when (raw) {
                is Long -> raw
                is Int -> raw.toLong()
                is Short -> raw.toLong()
                is Byte -> raw.toLong()
                is Float -> raw.toLong()
                is Double -> raw.toLong()
                is String -> raw.trim().toLongOrNull()
                else -> null
            }
        }

    fun int(values: Map<String, Any?>, key: String, fallback: Int): Int =
        read(values, key, "Int", fallback) { raw ->
            val number = when (raw) {
                is Long -> raw
                is Int -> raw.toLong()
                is Short -> raw.toLong()
                is Byte -> raw.toLong()
                is Float -> raw.toLong()
                is Double -> raw.toLong()
                is String -> raw.trim().toLongOrNull()
                else -> null
            }
            number
                ?.takeIf { it in Int.MIN_VALUE.toLong()..Int.MAX_VALUE.toLong() }
                ?.toInt()
        }

    /**
     * 只认真正的 String。数字/布尔硬转成字符串会造出假 token、假 JSON，
     * 比回落默认值更危险，所以这里不做类型转换。
     */
    fun string(values: Map<String, Any?>, key: String, fallback: String?): String? =
        read(values, key, "String", fallback) { raw -> raw as? String }

    fun boolean(values: Map<String, Any?>, key: String, fallback: Boolean): Boolean =
        read(values, key, "Boolean", fallback) { raw ->
            when (raw) {
                is Boolean -> raw
                is Int -> raw != 0
                is Long -> raw != 0L
                is String -> when (raw.trim().lowercase()) {
                    "true", "1" -> true
                    "false", "0", "" -> false
                    else -> null
                }
                else -> null
            }
        }

    private inline fun <T> read(
        values: Map<String, Any?>,
        key: String,
        expected: String,
        fallback: T,
        parse: (Any) -> T?,
    ): T {
        val raw = values[key] ?: return fallback
        val parsed = parse(raw)
        if (parsed != null) return parsed
        log("prefs.$key 期望 $expected，实际 ${raw.javaClass.simpleName}，回落默认值")
        return fallback
    }
}

internal fun SharedPreferences.safeLong(key: String, fallback: Long): Long =
    SafePrefs.long(all, key, fallback)

internal fun SharedPreferences.safeInt(key: String, fallback: Int): Int =
    SafePrefs.int(all, key, fallback)

internal fun SharedPreferences.safeString(key: String, fallback: String?): String? =
    SafePrefs.string(all, key, fallback)

internal fun SharedPreferences.safeBoolean(key: String, fallback: Boolean): Boolean =
    SafePrefs.boolean(all, key, fallback)
