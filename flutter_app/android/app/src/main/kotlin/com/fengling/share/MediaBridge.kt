package com.fengling.share

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * 视频首帧封面（MethodChannel `fengling/media`）。
 *
 * 为什么自己抽帧：服务端只存视频文件，没有 cover/thumb 字段；Flutter 的
 * video_player 拿不到静帧。旧 Kotlin 版用 coil-video 抽帧，这里用
 * MediaMetadataRetriever 做同一件事，结果按 URL 落一份 JPEG 磁盘缓存，
 * 之后的会话只读文件、不再解码。
 *
 * 抽的是第 1.5 秒：0 帧常是黑帧或淡入，用户看到的就是「封面永远黑屏」。
 * 每个请求一个后台线程（不是单线程队列）：远端地址卡住时不能堵住后面的封面。
 */
class MediaBridge(private val activity: Activity) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "fengling/media"

        /** 0 帧常是黑帧/淡入，跟旧版取第 1.5 秒一致。 */
        private const val FRAME_US = 1_500_000L
        private const val JPEG_QUALITY = 82

        /** 目录只放缩略图；超过这个数删最旧的一半（都可再生）。 */
        private const val MAX_FILES = 300
    }

    private val context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()
    private var channel: MethodChannel? = null
    private var disposed = false

    fun register(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    fun dispose() {
        disposed = true
        channel?.setMethodCallHandler(null)
        channel = null
        pool.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "videoThumb") {
            result.notImplemented()
            return
        }
        val src = call.argument<String>("src") ?: ""
        val maxWidth = (call.argument<Int>("maxWidth") ?: 640).coerceIn(64, 1280)
        if (src.isEmpty()) {
            result.success(null)
            return
        }
        pool.execute {
            val path = try {
                thumb(src, maxWidth)
            } catch (_: Throwable) {
                // 远端不可达 / 不是视频 / 解码失败：让 Flutter 停在主题占位。
                null
            }
            main.post {
                if (!disposed) result.success(path)
            }
        }
    }

    private fun thumb(src: String, maxWidth: Int): String? {
        val dir = File(context.cacheDir, "video_thumbs")
        if (!dir.isDirectory && !dir.mkdirs()) return null
        val file = File(dir, "${sha1(src)}.jpg")
        if (file.length() > 0) return file.absolutePath

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(src, emptyMap<String, String>())
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val frame = frameAt(retriever, maxWidth) ?: return null
            val upright = rotate(frame, rotation)
            return write(dir, file, upright)
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun frameAt(retriever: MediaMetadataRetriever, maxWidth: Int): Bitmap? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            return retriever.getScaledFrameAtTime(
                FRAME_US,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                maxWidth,
                maxWidth,
            )
        }
        val full = retriever.getFrameAtTime(
            FRAME_US,
            MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
        ) ?: return null
        if (full.width <= maxWidth) return full
        val scaled = Bitmap.createScaledBitmap(
            full,
            maxWidth,
            (full.height.toLong() * maxWidth / full.width).toInt().coerceAtLeast(1),
            true,
        )
        if (scaled != full) full.recycle()
        return scaled
    }

    /** 手机竖拍的视频宽高是横的，旋转信息在 metadata 里，先转正再存。 */
    private fun rotate(bitmap: Bitmap, degrees: Int): Bitmap {
        if (degrees % 360 == 0) return bitmap
        val matrix = Matrix().apply { postRotate(degrees.toFloat()) }
        val rotated = Bitmap.createBitmap(
            bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true,
        )
        if (rotated != bitmap) bitmap.recycle()
        return rotated
    }

    private fun write(dir: File, file: File, bitmap: Bitmap): String? {
        val temp = File(dir, "${file.name}.tmp")
        try {
            FileOutputStream(temp).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
            }
            if (!temp.renameTo(file)) {
                temp.delete()
                return null
            }
        } finally {
            bitmap.recycle()
        }
        trim(dir)
        return file.absolutePath
    }

    private fun trim(dir: File) {
        val files = dir.listFiles { it -> it.isFile && it.name.endsWith(".jpg") }
            ?: return
        if (files.size <= MAX_FILES) return
        // 删最旧的一半，刚写进去的那张一定保留。
        files.sortedBy { it.lastModified() }
            .take(files.size - MAX_FILES / 2)
            .forEach { it.delete() }
    }

    private fun sha1(value: String): String = MessageDigest.getInstance("SHA-1")
        .digest(value.toByteArray())
        .joinToString("") { "%02x".format(it) }
}
