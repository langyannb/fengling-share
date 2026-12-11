package com.fengling.share

import android.app.Activity
import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.content.FileProvider
import com.fengling.share.data.safeLong
import com.fengling.share.data.safeString
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.io.File

/**
 * 下载中心原生侧：把系统 DownloadManager 包成一条 MethodChannel。
 *
 * 为什么这次用系统 DownloadManager：它自己持有任务、断点续传与完成通知，
 * 进程被杀后任务还在；代价是只能带 Cookie 之类有限请求头，网盘防盗链的
 * Referer 带不上，所以只用于 APK 直链与版本更新包。
 *
 * 旧版 Kotlin 客户端自己用 OkHttp 下载并把记录写在 `fengling_downloads` 的
 * `tasks` JSON 里；这里只读那份记录（legacy=true），不写回、不改结构。
 */
class DownloadBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "fengling/download"
        private const val LEGACY_PREFS = "fengling_downloads"
        private const val LEGACY_KEY_TASKS = "tasks"

        /**
         * M4-3 迁移后的新记录在 Flutter 的 prefs 文件里（shared_preferences 会加
         * `flutter.` 前缀）。key 与 Dart 侧 `LegacyMigration` 必须一致。
         */
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val FLUTTER_PREFIX = "flutter."
        private const val KEY_MIGRATION_VERSION = "legacy_migration_version"
        private const val KEY_MIGRATED_TASKS = "legacy_download_tasks"
        private const val USER_AGENT =
            "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) " +
                "Chrome/131.0.0.0 Mobile Safari/537.36"
    }

    private val context: Context = activity.applicationContext
    private val manager: DownloadManager? =
        context.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager

    private var channel: MethodChannel? = null
    private var receiver: BroadcastReceiver? = null

    fun register(engine: io.flutter.embedding.engine.FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        val filter = IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE)
        val callback = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val id = intent?.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L) ?: -1L
                if (id <= 0L) return
                // 通知渠道留到 M4；这里只把「某个任务结束了」转给 Dart 刷新列表。
                channel?.invokeMethod("downloadComplete", mapOf("id" to id))
            }
        }
        receiver = callback
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(callback, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(callback, filter)
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        receiver?.let { runCatching { context.unregisterReceiver(it) } }
        receiver = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "list" -> result.success(listTasks())
                "enqueue" -> enqueue(call, result)
                "cancel" -> simple(result) { manager?.remove(idOf(call)) }
                "remove" -> simple(result) { manager?.remove(idOf(call)) }
                "install" -> install(idOf(call), result)
                "open" -> result.success(openFile(call))
                "canInstall" -> result.success(canInstall())
                // 网盘引导：没装目标 App 就先引导下载它（Android 11+ 要在 manifest 里声明 <queries>）。
                "isInstalled" -> {
                    val packages = call.argument<List<String>>("packages") ?: emptyList()
                    result.success(packages.any { isPackageInstalled(it) })
                }
                "openInstallSettings" -> {
                    openInstallSettings()
                    result.success(null)
                }
                "storage" -> result.success(storageUsage())
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            result.error("native_error", readable(t), null)
        }
    }

    private fun idOf(call: MethodCall): Long =
        call.argument<Number>("id")?.toLong()
            ?: throw IllegalArgumentException("缺少任务 id")

    private fun simple(result: MethodChannel.Result, block: () -> Unit) {
        if (manager == null) throw IllegalStateException("系统下载服务不可用")
        block()
        result.success(true)
    }

    // ---------------- 任务列表 ----------------

    private fun listTasks(): List<Map<String, Any?>> {
        val tasks = mutableListOf<Map<String, Any?>>()
        tasks += legacyTasks()
        val dm = manager ?: return tasks
        val ids = queryIds(dm)
        if (ids.isEmpty()) return tasks
        dm.query(DownloadManager.Query().setFilterById(*ids))?.use { cursor ->
            while (cursor.moveToNext()) {
                tasks += readTask(cursor)
            }
        }
        return tasks
    }

    /** 只列本 App 发起的任务；系统 DownloadManager 也只返回调用方自己的。 */
    private fun queryIds(dm: DownloadManager): LongArray {
        val ids = mutableListOf<Long>()
        dm.query(DownloadManager.Query())?.use { cursor ->
            val index = cursor.getColumnIndex(DownloadManager.COLUMN_ID)
            while (cursor.moveToNext()) ids += cursor.getLong(index)
        }
        return ids.toLongArray()
    }

    private fun readTask(cursor: Cursor): Map<String, Any?> {
        fun text(column: String): String {
            val index = cursor.getColumnIndex(column)
            return if (index < 0 || cursor.isNull(index)) "" else cursor.getString(index) ?: ""
        }

        fun number(column: String): Long {
            val index = cursor.getColumnIndex(column)
            return if (index < 0 || cursor.isNull(index)) 0L else cursor.getLong(index)
        }

        val id = number(DownloadManager.COLUMN_ID)
        val fileName = text(DownloadManager.COLUMN_TITLE).ifBlank {
            text(DownloadManager.COLUMN_LOCAL_URI).substringAfterLast('/').ifBlank { "下载文件" }
        }
        val localUri = text(DownloadManager.COLUMN_LOCAL_URI)
        val filePath = filePathOf(localUri)
        val status = number(DownloadManager.COLUMN_STATUS).toInt()
        return mapOf(
            "id" to id,
            "url" to text(DownloadManager.COLUMN_URI),
            "fileName" to fileName,
            "mimeType" to text(DownloadManager.COLUMN_MEDIA_TYPE)
                .ifBlank { mimeOf(fileName) },
            "totalBytes" to number(DownloadManager.COLUMN_TOTAL_SIZE_BYTES).coerceAtLeast(0L),
            "downloadedBytes" to number(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                .coerceAtLeast(0L),
            "status" to when (status) {
                DownloadManager.STATUS_PENDING -> "pending"
                DownloadManager.STATUS_RUNNING -> "running"
                DownloadManager.STATUS_PAUSED -> "paused"
                DownloadManager.STATUS_SUCCESSFUL -> "done"
                else -> "failed"
            },
            "error" to if (status == DownloadManager.STATUS_FAILED) {
                failureText(number(DownloadManager.COLUMN_REASON).toInt())
            } else {
                ""
            },
            "filePath" to if (status == DownloadManager.STATUS_SUCCESSFUL) filePath else "",
            "createdAt" to number(DownloadManager.COLUMN_LAST_MODIFIED_TIMESTAMP),
            "legacy" to false,
        )
    }

    /**
     * 旧版记录：M4-3 迁移完成（版本标记已写）后读新结构
     * `legacy_download_tasks`；迁移未跑/失败才回退读旧 `fengling_downloads`。
     * 两个来源都只读，解析失败整块忽略，不能让新下载中心打不开。
     */
    private fun legacyTasks(): List<Map<String, Any?>> =
        migratedTasks() ?: legacyFileTasks()

    private fun migratedTasks(): List<Map<String, Any?>>? {
        val prefs = runCatching {
            context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        }.getOrNull() ?: return null
        // 这些 key 在新版是 Dart 写、旧版是 Kotlin 写，类型可能不同；统一走安全读取。
        val version = prefs.safeLong(FLUTTER_PREFIX + KEY_MIGRATION_VERSION, 0L)
        if (version < 1L) return null
        val raw = prefs.safeString(FLUTTER_PREFIX + KEY_MIGRATED_TASKS, null) ?: return null
        val array = runCatching { JSONArray(raw) }.getOrNull() ?: return null
        val tasks = mutableListOf<Map<String, Any?>>()
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            val fileName = item.optString("fileName")
            if (fileName.isEmpty()) continue
            val status = item.optString("status")
            val path = item.optString("filePath")
            // 迁移后用户可能又清理了文件：仍按「文件已丢失」展示，不给不可用的安装按钮。
            val done = status == "done" && path.isNotEmpty() && File(path).exists()
            tasks += mapOf(
                "id" to item.optLong("id"),
                "url" to item.optString("url"),
                "fileName" to fileName,
                "mimeType" to item.optString("mimeType").ifBlank { mimeOf(fileName) },
                "totalBytes" to item.optLong("totalBytes"),
                "downloadedBytes" to item.optLong("downloadedBytes"),
                "status" to if (status == "done" && !done) "failed" else status,
                "error" to if (status == "done" && !done) "文件已丢失" else item.optString("error"),
                "filePath" to if (done) path else "",
                "createdAt" to item.optLong("createdAt"),
                "legacy" to true,
            )
        }
        return tasks
    }

    private fun legacyFileTasks(): List<Map<String, Any?>> {
        val raw = runCatching {
            context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
                .safeString(LEGACY_KEY_TASKS, null)
        }.getOrNull() ?: return emptyList()
        val array = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
        val tasks = mutableListOf<Map<String, Any?>>()
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            val fileName = item.optString("fileName")
            val filePath = item.optString("filePath")
            // 旧记录里的状态是枚举名（PENDING/RUNNING/PAUSED/DONE/FAILED）。
            val status = item.optString("state").lowercase().let {
                if (it in setOf("pending", "running", "paused", "done", "failed")) it else "failed"
            }
            val done = status == "done" && filePath.isNotEmpty() && File(filePath).exists()
            tasks += mapOf(
                "id" to item.optLong("id"),
                "url" to item.optString("url"),
                "fileName" to fileName,
                "mimeType" to item.optString("mimeType").ifBlank { mimeOf(fileName) },
                "totalBytes" to item.optLong("totalBytes"),
                "downloadedBytes" to item.optLong("downloadedBytes"),
                // 旧文件已经不在的「已完成」只保留记录，不再显示可安装。
                "status" to if (status == "done" && !done) "failed" else status,
                "error" to if (status == "done" && !done) "文件已丢失" else item.optString("error"),
                "filePath" to if (done) filePath else "",
                "createdAt" to item.optLong("createdAt"),
                "legacy" to true,
            )
        }
        return tasks
    }

    // ---------------- 入队 ----------------

    private fun enqueue(call: MethodCall, result: MethodChannel.Result) {
        val dm = manager ?: throw IllegalStateException("系统下载服务不可用")
        val url = call.argument<String>("url")?.trim().orEmpty()
        if (url.isEmpty()) throw IllegalArgumentException("链接为空")
        val uri = runCatching { Uri.parse(url) }.getOrNull()
        val scheme = uri?.scheme?.lowercase() ?: ""
        if (uri == null || (scheme != "http" && scheme != "https")) {
            throw IllegalArgumentException("只支持 http(s) 直链")
        }
        val fileName = safeFileName(
            call.argument<String>("fileName")?.trim().orEmpty()
                .ifBlank { uri.lastPathSegment.orEmpty().substringAfterLast('/') }
                .ifBlank { "download_${System.currentTimeMillis()}" },
        )
        // 同名文件已存在时 DownloadManager 会直接失败，先删掉再入队（重试/重新下载）。
        val existing = File(downloadDir(), fileName)
        if (existing.exists()) runCatching { existing.delete() }
        val mime = call.argument<String>("mimeType")?.takeIf { it.isNotBlank() }
            ?: mimeOf(fileName)
        val request = DownloadManager.Request(uri)
            .setTitle(fileName)
            .setMimeType(mime)
            .setNotificationVisibility(
                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
            )
            .setDestinationInExternalFilesDir(
                context,
                Environment.DIRECTORY_DOWNLOADS,
                fileName,
            )
            .addRequestHeader("User-Agent", USER_AGENT)
        call.argument<String>("title")?.takeIf { it.isNotBlank() }?.let { request.setDescription(it) }
        call.argument<String>("referer")?.takeIf { it.isNotBlank() }?.let {
            request.addRequestHeader("Referer", it)
        }
        // 内置浏览器触发的下载：蓝奏云这类网盘的直链是页面 JS 签出来的，
        // 少了页面 Cookie / 真实 UA 会被防盗链挡成 403 或一张错误网页。
        call.argument<String>("userAgent")?.takeIf { it.isNotBlank() }?.let {
            request.addRequestHeader("User-Agent", it)
        }
        call.argument<String>("cookie")?.takeIf { it.isNotBlank() }?.let {
            request.addRequestHeader("Cookie", it)
        }
        val id = runCatching { dm.enqueue(request) }.getOrElse {
            throw IllegalArgumentException("无法开始下载，链接可能已失效")
        }
        result.success(id)
    }

    // ---------------- 安装 ----------------

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    /** 包是否已安装。Android 11+ 未在 `<queries>` 声明的包一律查不到（会被当成没装）。 */
    private fun isPackageInstalled(packageName: String): Boolean = runCatching {
        context.packageManager.getApplicationInfo(packageName, 0)
    }.isSuccess

    private fun install(id: Long, result: MethodChannel.Result) {
        val file = fileOf(id)
        if (file == null || !file.exists()) {
            result.success(mapOf("status" to "error", "message" to "安装包不存在，可能已被清理"))
            return
        }
        if (!canInstall()) {
            openInstallSettings()
            result.success(
                mapOf("status" to "need_permission", "message" to "请先允许安装未知应用"),
            )
            return
        }
        val opened = runCatching {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file,
            )
            activity.startActivity(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                },
            )
        }.isSuccess
        result.success(
            if (opened) {
                mapOf("status" to "ok")
            } else {
                mapOf("status" to "error", "message" to "没有能安装这个安装包的应用")
            },
        )
    }

    /**
     * 非 APK 文件交给系统「打开方式」：FileProvider 出 content:// URI，
     * MIME 优先用下载时记下的 Content-Type（Dart 侧已按后缀兜底）。
     * 返回 false 表示文件不在 / 系统里没有应用能接这个类型。
     */
    private fun openFile(call: MethodCall): Boolean {
        val given = call.argument<String>("path")?.trim().orEmpty()
        val file = given.takeIf { it.isNotEmpty() }?.let(::File)?.takeIf { it.exists() }
            ?: fileOf(idOf(call))?.takeIf { it.exists() }
            ?: return false
        val type = call.argument<String>("mimeType")?.takeIf { it.isNotBlank() }
            ?: mimeOf(file.name)
        return runCatching {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file,
            )
            activity.startActivity(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, type)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                },
            )
        }.isSuccess
    }

    private fun openInstallSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        runCatching {
            activity.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${context.packageName}"),
                ),
            )
        }
    }

    private fun fileOf(id: Long): File? {
        val dm = manager ?: return null
        dm.query(DownloadManager.Query().setFilterById(id))?.use { cursor ->
            if (!cursor.moveToFirst()) return null
            val index = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
            val uri = if (index < 0) "" else cursor.getString(index).orEmpty()
            val path = filePathOf(uri)
            return if (path.isEmpty()) null else File(path)
        }
        return null
    }

    /**
     * `COLUMN_LOCAL_URI` 是百分号编码的 URI（文件名带中文时是 `...UC%E6%B5%8F%E8%A7%88%E5%99%A8.apk`），
     * 直接去掉 `file://` 会得到一个不存在的路径，安装就会报「安装包不存在」。按 URI 解析回真路径。
     */
    private fun filePathOf(localUri: String): String {
        if (!localUri.startsWith("file://")) return ""
        return runCatching { Uri.parse(localUri).path }.getOrNull().orEmpty()
    }

    // ---------------- 存储 ----------------

    private fun storageUsage(): Map<String, Any?> = mapOf(
        "cacheBytes" to sizeOf(imageCacheDir()),
        "downloadBytes" to sizeOf(downloadDir()),
    )

    /** cached_network_image / flutter_cache_manager 的默认磁盘目录。 */
    private fun imageCacheDir(): File = File(context.cacheDir, "libCachedImageData")

    private fun downloadDir(): File =
        context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: File(context.filesDir, "downloads")

    private fun sizeOf(dir: File): Long {
        if (!dir.exists()) return 0L
        var total = 0L
        dir.walkTopDown().forEach { if (it.isFile) total += it.length() }
        return total
    }

    // ---------------- 小工具 ----------------

    private fun mimeOf(fileName: String): String =
        if (fileName.endsWith(".apk", ignoreCase = true)) {
            "application/vnd.android.package-archive"
        } else {
            "application/octet-stream"
        }

    /** 文件名要能落盘：去掉路径分隔符与 Windows 非法字符。 */
    private fun safeFileName(name: String): String =
        name.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifBlank {
            "download_${System.currentTimeMillis()}"
        }

    private fun failureText(reason: Int): String = when (reason) {
        DownloadManager.ERROR_INSUFFICIENT_SPACE -> "存储空间不足"
        DownloadManager.ERROR_FILE_ERROR -> "写入文件失败"
        DownloadManager.ERROR_HTTP_DATA_ERROR -> "网络中断，可重试"
        DownloadManager.ERROR_UNHANDLED_HTTP_CODE -> "服务器返回了错误状态"
        DownloadManager.ERROR_TOO_MANY_REDIRECTS -> "链接跳转过多"
        DownloadManager.ERROR_CANNOT_RESUME -> "无法继续下载，需重新开始"
        DownloadManager.ERROR_DEVICE_NOT_FOUND -> "存储不可用"
        DownloadManager.ERROR_FILE_ALREADY_EXISTS -> "同名文件已存在"
        else -> "下载失败，可重试"
    }

    /** 异常原文可能带服务器地址或签名，不回传给 Dart。 */
    private fun readable(t: Throwable): String = when (t) {
        is IllegalArgumentException -> t.message ?: "参数不正确"
        is IllegalStateException -> t.message ?: "系统下载服务不可用"
        else -> "下载操作失败"
    }
}
