package com.fengling.share

import android.annotation.SuppressLint
import android.app.Activity
import android.webkit.CookieManager
import android.webkit.DownloadListener
import android.webkit.WebView
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * 内置浏览器的原生侧：把 webview_flutter 建出来的 WebView 调成「真浏览器」，
 * 并接住 JS 触发的下载。
 *
 * webview_flutter 的 Android 实现有两处够不着，而这两处正好是蓝奏云链路
 * 卡死 / 白屏 / 下载没反应的全部原因：
 *
 *  1. 插件构造时固定 `loadWithOverviewMode=true` + `useWideViewPort=false`。
 *     WebView 在拿到真实尺寸前开始加载，html/body 的百分比高度会解析成 0：
 *     DOM 里有内容，画出来却整页空白，而且刷新也还是同一套塌陷布局。
 *     旧版 Kotlin 的 WebViewScreen 踩过同一个坑（见那段 layoutParams 注释）。
 *  2. 没有 DownloadListener。蓝奏云的下载按钮是 JS 触发的（window.open /
 *     隐藏 iframe），Flutter 的 onNavigationRequest 只看主文档导航，看不到
 *     这些请求，点了就静默失败。
 *
 * 插件自己提供了拿 native WebView 的 external API，这里用它补上这两块。
 * `attach` 只认当前页面的 id：上一页 dispose 时才到的 stop/clearHistory 不会
 * 打到新页面的 WebView 上。
 */
class WebViewBridge(private val activity: Activity, private val engine: FlutterEngine) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "fengling/webview"
    }

    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
    private var webView: WebView? = null
    private var webViewId = -1L

    fun register() {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        webView?.setDownloadListener(null)
        webView = null
        webViewId = -1L
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong() ?: -1L
        when (call.method) {
            "attach" -> {
                val view = if (id >= 0) {
                    WebViewFlutterAndroidExternalApi.getWebView(engine, id)
                } else {
                    null
                }
                if (view == null) {
                    Log.w("FLWebView", "attach id=$id miss")
                    result.success(false)
                    return
                }
                webView = view
                webViewId = id
                configure(view)
                Log.i("FLWebView", "attach id=$id ok")
                result.success(true)
            }

            // 下列动作都带 id：页面已切走时是空操作，不能影响新页面的 WebView。
            "clearHistory" -> {
                if (id == webViewId) webView?.clearHistory()
                result.success(null)
            }

            "stop" -> {
                if (id == webViewId) webView?.stopLoading()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun configure(view: WebView) {
        val settings = view.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        // 只留这几行：WebView 在 0 尺寸下加载时 html/body 的百分比高度会算成 0
        // （DOM 有内容却整页空白）。其余全用 webview_flutter / WebView 的默认值。
        settings.loadWithOverviewMode = false
        settings.useWideViewPort = true
        // window.open 落到当前 WebView：插件默认开多窗口但没实现 onCreateWindow，
        // 新窗口请求会被直接丢掉（蓝奏云的下载/新窗口链接就是这种）。
        settings.setSupportMultipleWindows(false)
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(view, true)
        }
        view.setDownloadListener(
            DownloadListener { url, userAgent, contentDisposition, mimeType, _ ->
                if (!url.startsWith("http")) return@DownloadListener
                // 网盘防盗链：URL 是页面 JS 签出来的，要带页面 Cookie 与 Referer。
                Log.i("FLWebView", "download $url mime=$mimeType")
                channel.invokeMethod(
                    "download",
                    mapOf(
                        "url" to url,
                        "userAgent" to userAgent,
                        "contentDisposition" to contentDisposition,
                        "mimeType" to mimeType,
                        "cookie" to (CookieManager.getInstance().getCookie(url) ?: ""),
                        "referer" to (view.url ?: ""),
                    ),
                )
            },
        )
    }
}
