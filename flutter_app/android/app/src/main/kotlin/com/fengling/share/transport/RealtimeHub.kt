package com.fengling.share.transport

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * EventChannel `fengling/realtime` 的发布口：原生（服务线程 / receiver）把事件推给 Dart。
 *
 * 只做「转发」，不改 schema：服务端 `{"type":"pm","data":{...}}` 原样变成 Map，
 * Dart 侧继续用 M1b 的 `WsFrame.tryParse` 解析，协议解析只有一份。
 * 连接状态用同一条流里的 `{"type":"state","data":{...}}` 区分。
 *
 * EventSink 必须在主线程调用；事件按到达顺序 post 到主线程，不会因为跨线程乱序。
 * Dart 不在（Activity 不在、engine 已销毁）时 `sink == null`，事件直接丢弃——
 * 这段丢失由 M4-2 的系统通知兜住，连接层不缓存。
 */
object RealtimeHub {

    private const val TAG = "FLS_MSG"

    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var sink: EventChannel.EventSink? = null

    fun attach(next: EventChannel.EventSink?) {
        sink = next
    }

    fun detach(current: EventChannel.EventSink?) {
        if (sink === current) sink = null
    }

    /** 连接状态变化：connecting / connected / reconnecting / offline / unauthorized。 */
    fun emitState(
        status: String,
        attempt: Int = 0,
        nextRetryMs: Long? = null,
        reason: String? = null,
    ) {
        Log.i(TAG, "状态 -> $status (attempt=$attempt) sink=${sink != null}")
        val data = mutableMapOf<String, Any?>(
            "status" to status,
            "attempt" to attempt,
        )
        if (nextRetryMs != null) data["next_retry_ms"] = nextRetryMs
        if (!reason.isNullOrBlank()) data["reason"] = reason
        emit(mapOf("type" to "state", "data" to data))
    }

    /** 服务端原始帧（已转成 Map）。解析失败只记日志，不影响连接。 */
    fun emitFrame(text: String) {
        val obj = runCatching { JSONObject(text) }.getOrNull()
        if (obj == null) {
            Log.w(TAG, "WS 帧不是 JSON（已丢弃）")
            return
        }
        emit(Frames.toMap(obj))
    }

    fun emit(payload: Map<String, Any?>) {
        val target = sink ?: return
        main.post {
            runCatching { target.success(payload) }
                .onFailure { Log.w(TAG, "事件透传失败（engine 可能已销毁）", it) }
        }
    }
}

/** `org.json` -> 平台通道能编解码的 Map / List / 基本类型。 */
object Frames {

    fun toMap(obj: JSONObject): Map<String, Any?> {
        val out = LinkedHashMap<String, Any?>(obj.length())
        for (key in obj.keys()) {
            out[key] = value(obj.opt(key))
        }
        return out
    }

    fun toList(array: JSONArray): List<Any?> =
        (0 until array.length()).map { value(array.opt(it)) }

    private fun value(raw: Any?): Any? = when (raw) {
        null, JSONObject.NULL -> null
        is JSONObject -> toMap(raw)
        is JSONArray -> toList(raw)
        else -> raw
    }
}
