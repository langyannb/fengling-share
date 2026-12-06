package com.fengling.share

import android.app.ActivityManager
import android.content.Context
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fengling/capability")
            .setMethodCallHandler { call, result ->
                if (call.method == "gpu") {
                    result.success(gpuInfo(flutterEngine))
                } else {
                    result.notImplemented()
                }
            }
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
