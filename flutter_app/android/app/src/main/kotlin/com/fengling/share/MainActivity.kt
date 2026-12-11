package com.fengling.share

import android.app.ActivityManager
import android.content.Context
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.content.Intent
import android.opengl.GLES20
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var downloadBridge: DownloadBridge? = null
    private var realtimeBridge: RealtimeBridge? = null
    private var mediaBridge: MediaBridge? = null
    private var webViewBridge: WebViewBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 下载中心（M3e）：系统 DownloadManager + FileProvider 安装 APK。
        downloadBridge = DownloadBridge(this).also { it.register(flutterEngine) }

        // M4-1 实时通道：EventChannel 透传服务端原始帧 + MethodChannel `fengling/transport`。
        realtimeBridge = RealtimeBridge(this).also { it.register(flutterEngine) }

        // 群聊视频首帧封面：MediaMetadataRetriever 抽帧 + 磁盘缓存。
        mediaBridge = MediaBridge(this).also { it.register(flutterEngine) }

        // 内置浏览器：补 webview_flutter 够不着的 WebView 设置与 DownloadListener。
        webViewBridge = WebViewBridge(this, flutterEngine).also { it.register() }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fengling/capability")
            .setMethodCallHandler { call, result ->
                if (call.method == "gpu") {
                    result.success(gpuInfo(flutterEngine))
                } else {
                    result.notImplemented()
                }
            }

        // 主题：Android 12+ 系统取色。低版本返回 supported=false，Flutter 侧回退种子色。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fengling/dynamicColor")
            .setMethodCallHandler { call, result ->
                if (call.method == "systemColors") {
                    result.success(systemColors())
                } else {
                    result.notImplemented()
                }
            }

        // M1a 迁移桥：读旧 Kotlin 版的任意 SharedPreferences 文件（登录态 / 游标 / 主题设置）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "native.legacyPrefs")
            .setMethodCallHandler { call, result ->
                if (call.method == "readLegacyPrefs") {
                    val prefsName = call.argument<String>("prefs")
                    val keys = call.argument<List<String>>("keys")
                    if (prefsName == null || keys == null) {
                        result.error("bad_args", "prefs/keys 缺失", null)
                        return@setMethodCallHandler
                    }
                    val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                    val values = mutableMapOf<String, Any?>()
                    for (key in keys) {
                        val value = prefs.all[key] ?: continue
                        // 平台通道不认 Set；旧版没有这类 key，兜底转成 List。
                        values[key] = if (value is Set<*>) value.toList() else value
                    }
                    result.success(values)
                } else {
                    result.notImplemented()
                }
            }
    }

    /**
     * 点通知时的热启动：singleTop + CLEAR_TOP 会把 Intent 送到已存在的 Activity。
     * 交给桥存起来并立刻推 `notify_tap`，Dart 不用等下次启动。
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        realtimeBridge?.onNewIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        realtimeBridge?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        downloadBridge?.dispose()
        downloadBridge = null
        realtimeBridge?.dispose()
        realtimeBridge = null
        mediaBridge?.dispose()
        mediaBridge = null
        webViewBridge?.dispose()
        webViewBridge = null
        super.onDestroy()
    }

    /** system_accent1 作为动态取色的种子，其余 accent / neutral 一并回传供调试展示。 */
    private fun systemColors(): Map<String, Any?> {
        val sdk = Build.VERSION.SDK_INT
        if (sdk < Build.VERSION_CODES.S) {
            return mapOf("sdkInt" to sdk, "supported" to false)
        }
        fun colorOf(id: Int): Int? = try {
            getColor(id)
        } catch (_: Throwable) {
            null
        }
        val accent1 = colorOf(android.R.color.system_accent1_500)
        return mapOf(
            "sdkInt" to sdk,
            "supported" to (accent1 != null),
            "accent1" to accent1,
            "accent2" to colorOf(android.R.color.system_accent2_500),
            "accent3" to colorOf(android.R.color.system_accent3_500),
            "neutral1" to colorOf(android.R.color.system_neutral1_500),
            "neutral2" to colorOf(android.R.color.system_neutral2_500),
        )
    }

    /**
     * 宿主侧探测：EGL/GL 字符串来自一个 1x1 pbuffer 上下文，Impeller 本身可能走
     * Vulkan 而不经过 GL，所以这只说明设备的 GLES 驱动，真正的后端由 Dart 侧的
     * isShaderFilterSupported 和 logcat 交叉判断。
     */
    private fun gpuInfo(engine: FlutterEngine): Map<String, Any?> {
        val info = mutableMapOf<String, Any?>(
            "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "hardware" to Build.HARDWARE,
            "sdkInt" to Build.VERSION.SDK_INT,
            "abi" to Build.SUPPORTED_ABIS.firstOrNull(),
            "glEsVersion" to null,
            "glRenderer" to null,
            "glVendor" to null,
            "glVersion" to null,
        )
        (getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager)
            ?.deviceConfigurationInfo
            ?.let { info["glEsVersion"] = it.glEsVersion }

        var display: EGLDisplay? = null
        var context: EGLContext? = null
        var surface: EGLSurface? = null
        try {
            val eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            display = eglDisplay
            check(eglDisplay != EGL14.EGL_NO_DISPLAY) { "eglGetDisplay 返回 EGL_NO_DISPLAY" }
            val version = IntArray(2)
            check(EGL14.eglInitialize(eglDisplay, version, 0, version, 1)) {
                "eglInitialize 失败"
            }

            val configAttribs = intArrayOf(
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_NONE,
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            check(
                EGL14.eglChooseConfig(
                    eglDisplay, configAttribs, 0, configs, 0, 1, numConfigs, 0,
                ) && numConfigs[0] > 0,
            ) { "没有可用的 EGLConfig" }
            val config = configs[0] ?: throw IllegalStateException("EGLConfig 为空")

            context = EGL14.eglCreateContext(
                eglDisplay, config, EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
            )
            check(context != EGL14.EGL_NO_CONTEXT) { "eglCreateContext 失败" }

            surface = EGL14.eglCreatePbufferSurface(
                eglDisplay, config,
                intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0,
            )
            check(surface != EGL14.EGL_NO_SURFACE) { "eglCreatePbufferSurface 失败" }
            check(EGL14.eglMakeCurrent(eglDisplay, surface, surface, context)) {
                "eglMakeCurrent 失败"
            }

            info["glRenderer"] = GLES20.glGetString(GLES20.GL_RENDERER)
            info["glVendor"] = GLES20.glGetString(GLES20.GL_VENDOR)
            info["glVersion"] = GLES20.glGetString(GLES20.GL_VERSION)
        } catch (t: Throwable) {
            info["eglError"] = t.message ?: t::class.java.simpleName
        } finally {
            try {
                if (display != null) {
                    EGL14.eglMakeCurrent(
                        display, EGL14.EGL_NO_SURFACE,
                        EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT,
                    )
                    surface?.let { EGL14.eglDestroySurface(display, it) }
                    context?.let { EGL14.eglDestroyContext(display, it) }
                    EGL14.eglTerminate(display)
                }
            } catch (_: Throwable) {
                // 清理失败不影响探测结果
            }
        }

        info["impellerFlag"] = impellerFlag(engine)
        return info
    }

    /** 引擎没有公开的 Impeller 开关查询，尽力反射；读不到就返回 null。 */
    private fun impellerFlag(engine: FlutterEngine): String? {
        try {
            var cls: Class<*>? = engine.javaClass
            while (cls != null) {
                for (field in cls.declaredFields) {
                    if (field.name.contains("impeller", ignoreCase = true)) {
                        field.isAccessible = true
                        return "${field.name}=${field.get(engine)}"
                    }
                }
                cls = cls.superclass
            }
            val jni = Class.forName("io.flutter.embedding.engine.FlutterJNI")
            jni.declaredFields
                .firstOrNull { it.name.contains("impeller", ignoreCase = true) }
                ?.let { field ->
                    field.isAccessible = true
                    return "FlutterJNI.${field.name}=${field.get(null)}"
                }
        } catch (t: Throwable) {
            return "读不到(${t::class.java.simpleName})"
        }
        return null
    }
}
