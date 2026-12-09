package com.fengling.share.data

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * 旧 Compose 版和 Flutter 原生层共用几个 SP 文件，同一个 key 可能以不同基本类型落盘。
 * 这里按「真实 key → 旧类型 → 期望结果」把每个读点喂一遍错误类型，确认：
 * 1. 不抛 ClassCastException；
 * 2. 能转的值原样保留（尤其是游标，不能因兜底被归零）；
 * 3. 转不了才回落默认值，并打一条 log。
 */
class SafePrefsTest {

    private val logs = mutableListOf<String>()

    @Before
    fun setUp() {
        logs.clear()
        SafePrefs.log = { message -> logs += message }
    }

    @After
    fun tearDown() {
        SafePrefs.log = { _ -> }
    }

    /** 数字读点：布尔、非数字字符串、集合、Map、Char 都读不出来。 */
    private val badNumbers: List<Any> =
        listOf(true, false, 'c', "abc", "", "1.5", listOf("a"), mapOf("a" to 1))

    /** 字符串读点：任何非 String 都不硬转（避免造出假 token / 假 JSON）。 */
    private val badStrings: List<Any> =
        listOf(true, 1, 1L, 1.5f, 2.5, 'c', listOf("a"), mapOf("a" to 1))

    /** 布尔读点：只有布尔、0/1 数字、"true"/"false"/"1"/"0" 能读。 */
    private val badBooleans: List<Any> =
        listOf(1.5f, 2.5, 'c', "yes", "maybe", listOf("a"), mapOf("a" to 1))

    private fun assertLoggedOnce(key: String) {
        assertEquals("$key 应该打 1 条 log", 1, logs.size)
        assertTrue(logs[0].contains(key))
    }

    @Test
    fun `long key 喂错误类型回落默认且不抛`() {
        // key → 默认值：旧版 Int 游标 owner、原生 user_id、Dart 写的迁移版本号
        val keys = mapOf(
            "sse_owner_uid" to -1L,
            "user_id" to 0L,
            "flutter.legacy_migration_version" to 0L,
        )
        for ((key, fallback) in keys) {
            for (bad in badNumbers) {
                logs.clear()
                assertEquals(key, fallback, SafePrefs.long(mapOf(key to bad), key, fallback))
                assertLoggedOnce(key)
            }
            // 旧版 Int、当前 Long、数字字符串都必须读成同一个值（游标不能丢）
            logs.clear()
            assertEquals(key, 7L, SafePrefs.long(mapOf(key to 7), key, -1L))
            assertEquals(key, 7L, SafePrefs.long(mapOf(key to 7L), key, -1L))
            assertEquals(key, 7L, SafePrefs.long(mapOf(key to " 7 "), key, -1L))
            assertEquals(key, fallback, SafePrefs.long(emptyMap(), key, fallback))
            assertTrue("$key 类型正确时不该打 log", logs.isEmpty())
        }
    }

    @Test
    fun `int key 喂错误类型回落默认且不抛`() {
        val keys = mapOf(
            "sse_last_pm_id" to 0,
            "sse_last_group_id" to 0,
            "attempts" to 0,
        )
        for ((key, fallback) in keys) {
            for (bad in badNumbers) {
                logs.clear()
                assertEquals(key, fallback, SafePrefs.int(mapOf(key to bad), key, fallback))
                assertLoggedOnce(key)
            }
            // 超出 Int 的 Long 不能截断成乱七八糟的 id
            logs.clear()
            assertEquals(
                key,
                fallback,
                SafePrefs.int(mapOf(key to 3_000_000_000L), key, fallback),
            )
            assertLoggedOnce(key)

            logs.clear()
            assertEquals(key, 7, SafePrefs.int(mapOf(key to 7), key, -1))
            assertEquals(key, 7, SafePrefs.int(mapOf(key to 7L), key, -1))
            assertEquals(key, 7, SafePrefs.int(mapOf(key to "7"), key, -1))
            assertEquals(key, fallback, SafePrefs.int(emptyMap(), key, fallback))
            assertTrue("$key 类型正确时不该打 log", logs.isEmpty())
        }
    }

    @Test
    fun `string key 喂错误类型回落默认且不抛`() {
        val keys = listOf(
            "token",
            "ws_endpoint",
            "tasks",
            "flutter.legacy_download_tasks",
        )
        for (key in keys) {
            for (bad in badStrings) {
                logs.clear()
                assertNull(key, SafePrefs.string(mapOf(key to bad), key, null))
                assertLoggedOnce(key)
            }
            logs.clear()
            assertEquals(key, "abc", SafePrefs.string(mapOf(key to "abc"), key, null))
            // 空字符串是合法值（比如未登录时的 token），不能当脏值
            assertEquals(key, "", SafePrefs.string(mapOf(key to ""), key, null))
            assertNull(key, SafePrefs.string(emptyMap(), key, null))
            assertTrue("$key 类型正确时不该打 log", logs.isEmpty())
        }
    }

    @Test
    fun `boolean key 喂错误类型回落默认且不抛`() {
        val keys = mapOf(
            "stopped_by_user" to false,
            "fgs_timed_out" to false,
        )
        for ((key, fallback) in keys) {
            for (bad in badBooleans) {
                logs.clear()
                assertEquals(key, fallback, SafePrefs.boolean(mapOf(key to bad), key, fallback))
                assertLoggedOnce(key)
            }
            logs.clear()
            assertEquals(key, true, SafePrefs.boolean(mapOf(key to true), key, false))
            assertEquals(key, true, SafePrefs.boolean(mapOf(key to "TRUE"), key, false))
            assertEquals(key, true, SafePrefs.boolean(mapOf(key to 1), key, false))
            assertEquals(key, false, SafePrefs.boolean(mapOf(key to 0L), key, true))
            assertEquals(key, false, SafePrefs.boolean(mapOf(key to "false"), key, true))
            assertEquals(key, fallback, SafePrefs.boolean(emptyMap(), key, fallback))
            assertTrue("$key 类型正确时不该打 log", logs.isEmpty())
        }
    }

    @Test
    fun `旧版 Int owner 原样读成 Long，不会触发游标归零`() {
        assertEquals(
            7L,
            SafePrefs.long(mapOf("sse_owner_uid" to 7), "sse_owner_uid", -1L),
        )
        assertTrue("类型正确时不该打 log", logs.isEmpty())
    }
}
