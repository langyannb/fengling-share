import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
// 只用它的 webViewIdentifier（native WebView 的句柄，见 WebViewBridge.kt）。
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../browser/browser_rules.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/states.dart';
import '../design/tokens.dart';
import '../download/download_providers.dart';
import '../theme/glass.dart';
import 'download_center_page.dart';
import 'page_bar.dart';

/// 内置浏览器：网盘地址在 App 内打开，非 http(s) 交系统，文件默认进下载中心。
///
/// 下载判定分两层：后缀命中常见类型（[downloadEndings]）直接入队；其余交给原生
/// 的 `DownloadListener`（见 `WebViewBridge.kt`）——蓝奏云这类网盘的下载按钮是
/// JS 触发的 `window.open` / 隐藏 iframe，Flutter 的 `onNavigationRequest` 根本
/// 看不到。原生那边还能带上网盘要的 Cookie / Referer / Content-Disposition。
/// 顶栏「下载此页」是兜底入口（图片直开时就是存图）。只有安装包弹确认。
///
/// 系统返回（[backActionOf]）：网页还有上一级就退网页，没有才关掉浏览器回原页；
/// 左上角 × 是关闭按钮，直接关，不参与网页历史。
///
/// shortcut: webview_flutter 没有 DownloadListener，这里用原生桥
/// （`WebViewBridge.kt`）补上；桥没起来时（非 Android）只剩 URL 后缀这条。
class WebPage extends ConsumerStatefulWidget {
  const WebPage({super.key, required this.url, this.password = '', this.title});

  final String url;
  final String password;
  final String? title;

  @override
  ConsumerState<WebPage> createState() => _WebPageState();
}

class _WebPageState extends ConsumerState<WebPage> {
  late final WebViewController _controller;
  late String _url = widget.url;

  /// 正在加载的主文档地址；`WebResourceRequest` 只有 uri，靠它区分主文档与子资源。
  String _loadingUrl = '';
  String? _pageTitle;

  BrowserChrome _chrome = const BrowserChrome();

  /// 地址栏展开的完整 URL 面板。
  bool _addressOpen = false;

  /// 刚复制走的文本，用来把「复制」短暂改成「已复制」。
  String? _copied;

  /// 点「重试」后、新文档画出来之前：用加载遮罩顶住，别让 WebView 自己的
  /// 英文错误页露出来（`onPageStarted` 时就换，WebView 还没画新页面）。
  bool _retrying = false;

  /// 本次主文档加载是否报过错。WebView 的错误页也会触发 `onPageFinished`，
  /// 靠它区分「加载成功」和「画完的是错误页」，别把错误态清掉。
  bool _loadFailed = false;

  /// WebView 自己的底色，跟着主题走，换页空档不闪白。
  Color? _background;

  /// 正在处理一次返回（`canGoBack` 走平台通道，期间不再接第二次）。
  bool _handlingBack = false;

  /// 探测用的 UA：和 WebView 现在这份一致，网盘才不会给残缺的 HEAD 响应。
  String? _userAgent;

  /// 原生侧（WebViewBridge.kt）握着的那个 WebView 的 id；页面切换后旧的
  /// stop / clearHistory 靠它作废，不会打到新页面上。
  int? _webViewId;

  /// 入口文档画完之后清一次 WebView 历史：蓝奏云的入口会先 302 到另一个域名，
  /// 那一条重定向会留在历史里，返回键第一次只会退到它并立刻被转回来 ——
  /// 用户看到的就是「返回一次没反应，返回两次才退出」。
  bool _historyCleared = false;

  /// 内置浏览器的原生通道：WebView 设置 / 历史 / 下载都走它。
  static const _webViewChannel = MethodChannel('fengling/webview');

  /// 诊断脚本：挂 XHR 钩子，再把站点自己的 `file()`（文件夹列表）调一次。
  /// 只在 `_logDom` 里跑，结果打到 logcat。
  static const _xhrHookJs = r'''
(function(){
  try {
    window.__flErr = window.__flErr || [];
    window.onerror = function(m, s, l){ window.__flErr.push(m + ' @' + l); };
    if (!window.__flXhr) {
      window.__flXhr = [];
      var open = XMLHttpRequest.prototype.open;
      var send = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(m,u){ this.__flU = u; return open.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(){
        var x = this;
        x.addEventListener('loadend', function(){
          var body = '';
          try { body = (x.responseText||'').slice(0, 200); } catch (e) { body = 'ERR'; }
          window.__flXhr.push({
            u: x.__flU||'?', s: x.status||0, b: body,
            ct: (function(){ try { return x.getResponseHeader('content-type')||''; } catch(e){ return ''; } })()
          });
        });
        return send.apply(this, arguments);
      };
    }
    if (typeof file === 'function') file();
  } catch (e) {}
})()
''';

  /// 主文档多久没画完就当卡住。WebView 卡在重定向链 / 渲染进程挂掉时不会
  /// 报 `onWebResourceError`，没有这个看门狗就只剩一个转不完的圈。
  static const _loadTimeout = Duration(seconds: 25);
  Timer? _loadTimer;

  /// 超时错误已经显示；之后页面真画出来了以页面为准，撤掉错误。
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      // 网盘页面（蓝奏 / 123 / 夸克）没有 JS 就不能用；只在 http(s) 页面里跑，
      // 且这个开关只作用于本页的 WebView 实例。
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _chrome = _chrome.copyWith(progress: progress));
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _loadingUrl = url;
              _addressOpen = false;
              // 新文档开始了，上一次的失败不再代表这一页。
              _loadFailed = false;
              // 重试中不清 error：清了错误页就没了，WebView 会露出自己的错误页，
              // 等 onPageFinished 新文档画出来再清。
              if (!_retrying) _chrome = _chrome.restarted();
            });
            _armLoadWatchdog();
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            _disarmLoadWatchdog();
            setState(() {
              // 新文档已经画出来，这才撤重试遮罩；getTitle 挂了也不能卡住。
              // 错误页也会走到这里，那种情况保留 error 让 ErrorState 继续盖着。
              _retrying = false;
              _url = url;
              // 超时之后又画出来的页面以页面为准：撤掉超时错误。
              if (!_loadFailed || _timedOut) {
                _timedOut = false;
                _loadFailed = false;
                _chrome = _chrome.restarted().copyWith(progress: 100);
              }
            });
            if (!_historyCleared && !_loadFailed) {
              _historyCleared = true;
              unawaited(_clearHistory());
            }
            final title = await _controller.getTitle().timeout(
              const Duration(seconds: 3),
              onTimeout: () => null,
            );
            if (!mounted) return;
            if (title != null && title.trim().isNotEmpty) {
              setState(() => _pageTitle = title);
            }
            await _syncChrome();
            unawaited(_logDom(url));
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url == null || !mounted) return;
            setState(() => _url = url);
          },
          onHttpError: (error) {
            // 只有主文档自己返回 4xx/5xx 才算页面失败；图片/脚本的 404 不打扰用户。
            final uri = error.request?.uri.toString() ?? '';
            if (uri.isEmpty || uri != _loadingUrl) return;
            _fail('服务器返回 ${error.response?.statusCode ?? 0}');
          },
          onWebResourceError: (error) {
            // 子资源失败不打扰用户，只有主文档打不开才算错误。
            if (error.isForMainFrame != true) return;
            _fail('打不开这个页面（${error.errorCode}）');
          },
          onNavigationRequest: _onNavigation,
        ),
      );
    _webViewChannel.setMethodCallHandler(_onNativeCall);
    // 平台视图要先真正进树、量出尺寸再加载：WebView 在 0 尺寸下开始加载时，
    // html/body 的百分比高度会解析成 0，DOM 有内容却整页空白，刷新也还是这套
    // 塌陷布局（旧版 Kotlin 踩过，见 WebViewBridge.kt 注释）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _disarmLoadWatchdog();
    _webViewChannel.setMethodCallHandler(null);
    // 离开就停掉加载：上一次的 WebView 还在跑重定向时再打开同一链接，两个实例
    // 会互相抢着加载，第二次进去就是白屏。
    final id = _webViewId;
    if (id != null) {
      _webViewChannel
          .invokeMethod<void>('stop', {'id': id})
          .catchError((Object _) {});
    }
    super.dispose();
  }

  /// 开始一次主文档加载的计时；`onPageFinished` 到了就撤。
  void _armLoadWatchdog() {
    _loadTimer?.cancel();
    _loadTimer = Timer(_loadTimeout, () {
      // 进度已经到 100 说明页面画出来了，只是回调慢；不要盖错误页。
      if (!mounted || _chrome.failed || _chrome.progress >= 100) return;
      _timedOut = true;
      _fail('页面加载超时，点「重试」再试一次');
    });
  }

  void _disarmLoadWatchdog() {
    _loadTimer?.cancel();
    _loadTimer = null;
  }

  /// 先把 UA 换掉再发第一个请求：网盘按 UA 判定 WebView 时会直接给残缺页。
  ///
  /// UA 那一步在个别机型上会一直等平台通道（WebView 还没建好时），所以整段
  /// 带超时：拿不到就照系统 UA 加载，绝不让它挡住第一次导航。
  Future<void> _start() async {
    if (!mounted) return;
    final attached = await _attachNative();
    if (!mounted) return;
    _armLoadWatchdog();
    await _normalizeUserAgent();
    if (!mounted) return;
    try {
      await _controller.loadRequest(Uri.parse(widget.url));
    } catch (_) {
      _fail('链接格式不对，打不开这个页面');
      return;
    }
    if (!attached) {
      // 冷启动时插件的 native WebView 还没建好，第一遍文档是按插件默认设置
      // （loadWithOverviewMode=true）画的 —— 那就是白屏。等它建好后重载一次。
      final late = await _attachNative(attempts: 12);
      if (late && mounted) await _controller.reload();
    }
  }

  /// 把 WebView 交给原生侧调参并挂上 DownloadListener。
  ///
  /// 拿不到 native WebView（非 Android、插件还没建好）就跳过：Flutter 侧的功能
  /// 都还在，只是少了浏览器级设置和 JS 触发的下载。返回是否接上了。
  Future<bool> _attachNative({int attempts = 8}) async {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return false;
    for (var attempt = 0; attempt < attempts; attempt++) {
      try {
        final id = platform.webViewIdentifier;
        final ok = await _webViewChannel.invokeMethod<bool>('attach', {'id': id});
        if (ok == true) {
          _webViewId = id;
          return true;
        }
      } catch (_) {
        // 插件还没把实例交给 native，下一轮再试。
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return false;
    }
    debugPrint('[FLWebView] attach failed after $attempts attempts');
    return false;
  }

  /// 入口文档画完就清掉重定向留下的历史条目，返回键才不会先「原地退一次」。
  Future<void> _clearHistory() async {
    final id = _webViewId;
    if (id == null) return;
    try {
      await _webViewChannel.invokeMethod<void>('clearHistory', {'id': id});
    } catch (_) {
      // 清不掉只是返回多一层，不影响页面。
    }
    if (mounted) unawaited(_syncChrome());
  }

  /// 诊断用：白屏时从 logcat 一眼看出是「文档本身空的」还是「DOM 有内容但高度塌了」。
  /// 打印 [正文长度, 文档高度, 视口高度, HTML 长度]，url 跟着看是哪一页。
  /// 真空白（正文 0 字、HTML 也是空壳）就直接给错误态 + 重试，别留一片白屏。
  Future<void> _logDom(String url) async {
    try {
      final probe = await _controller
          .runJavaScriptReturningResult(blankProbe)
          .timeout(const Duration(seconds: 3));
      debugPrint('[FLWebView] dom=$probe url=$url');
      if (blankFromProbe(probe) && !_chrome.failed) {
        _fail('页面是空白的，点「重试」再试一次');
      }
      await _logXhr();
    } catch (_) {
      // 页面已经跳走或 WebView 没了，不打日志就行。
    }
  }

  /// 诊断用：蓝奏云的文件夹列表是页面自己发的 XHR（`filemoreajax.php`）拿的，
  /// 卡在「努力加载中」就是那条请求没回来。这里挂个钩子把站点自己的 `file()`
  /// 再调一次，把每条 XHR 的 URL 与状态打到 logcat。
  Future<void> _logXhr() async {
    try {
      await _controller.runJavaScript(_xhrHookJs).timeout(
        const Duration(seconds: 3),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final result = await _controller
          .runJavaScriptReturningResult(
            'JSON.stringify([navigator.userAgent, window.__flXhr||[], window.__flErr||[]])',
          )
          .timeout(const Duration(seconds: 3));
      debugPrint('[FLWebView] xhr=$result');
    } catch (_) {
      // 不是蓝奏云那种页面（没有 file()）就算了。
    }
  }

  /// 原生 DownloadListener 报上来的下载：蓝奏云这类 JS 触发的下载只有它接得住。
  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'download') return;
    final raw = call.arguments;
    if (raw is! Map) return;
    await _handleNativeDownload(Map<Object?, Object?>.from(raw));
  }

  Future<void> _handleNativeDownload(Map<Object?, Object?> args) async {
    if (!mounted) return;
    final url = '${args['url'] ?? ''}'.trim();
    if (!url.startsWith('http')) return;
    final mime = '${args['mimeType'] ?? ''}';
    final disposition = '${args['contentDisposition'] ?? ''}';
    final referer = '${args['referer'] ?? ''}'.trim();
    final installable = isInstallableFile(url: url, mimeType: mime);
    if (installable) {
      final ok = await confirmDialog(
        context,
        title: '下载安装包？',
        message: '这个链接是安装包，将加入下载中心。\n\n$url',
        confirmLabel: '下载',
      );
      if (!ok || !mounted) return;
    }
    await _downloadToCenter(
      url,
      fileName: downloadFileNameOf(
        url,
        disposition: disposition,
        mimeType: mime,
        fallback: installable ? 'download.apk' : 'download',
      ),
      mimeType: mime,
      referer: referer.isEmpty ? _url : referer,
      cookie: '${args['cookie'] ?? ''}',
      userAgent: '${args['userAgent'] ?? ''}',
      doneHint: installable
          ? '安装包在后台下载，完成后在下载中心点「安装」。'
          : '文件在后台下载，完成后在下载中心查看。',
      // 网盘下载没有系统进度条，直接把下载中心推出来，点了就能看到条目。
      openCenter: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final color = prism.SurfaceLevel.page.colorOf(
      prism.Theme.of(context).colorScheme,
    );
    if (color == _background) return;
    _background = color;
    // 平台视图还没建好时设不了底色，失败也不影响加载。
    _controller.setBackgroundColor(color).catchError((Object _) {});
  }

  /// 旧版会去掉 UA 里的 WebView 标记，否则部分网盘判定「不是浏览器」返回残缺页。
  Future<void> _normalizeUserAgent() async {
    try {
      final userAgent = await _controller
          .getUserAgent()
          .timeout(const Duration(seconds: 3));
      if (userAgent == null) return;
      final normalized = browserUserAgentOf(userAgent);
      await _controller.setUserAgent(normalized).timeout(
        const Duration(seconds: 3),
      );
      _userAgent = normalized;
    } catch (_) {
      // 拿不到默认 UA 就保持系统值，不影响加载。
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    _disarmLoadWatchdog();
    setState(() {
      _retrying = false;
      _loadFailed = true;
      _chrome = _chrome.withError(message);
    });
  }

  /// 加载完成后量一次页面长度；只在页面切换时更新，滚动中不切换工具栏，
  /// 免得 WebView 跟着重新布局。
  Future<void> _syncChrome() async {
    try {
      final canGoBack = await _controller.canGoBack().timeout(
        const Duration(seconds: 3),
        onTimeout: () => false,
      );
      final canGoForward = await _controller.canGoForward().timeout(
        const Duration(seconds: 3),
        onTimeout: () => false,
      );
      final probe = await _controller.runJavaScriptReturningResult(
        scrollableProbe,
      ).timeout(const Duration(seconds: 3));
      if (!mounted) return;
      setState(
        () => _chrome = _chrome.copyWith(
          canGoBack: canGoBack,
          canGoForward: canGoForward,
          scrollable: scrollableFromProbe(probe),
        ),
      );
    } catch (_) {
      // about:blank 之类拿不到页面状态，保持原值。
    }
  }

  Future<NavigationDecision> _onNavigation(NavigationRequest request) async {
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final link = classifyLink(request.url);
    switch (link.kind) {
      case BrowserLinkKind.navigate:
        return NavigationDecision.navigate;

      case BrowserLinkKind.probe:
        // 后缀不明就照网页加载：真文件由原生 DownloadListener 接住（它带得上
        // Cookie / Referer / Content-Disposition，比这里发一次 HEAD 猜准得多），
        // 在这儿发 HEAD 只会给每次重定向白加 2 秒。
        return NavigationDecision.navigate;

      case BrowserLinkKind.apk:
        await _saveFile(request.url, installable: true);
        return NavigationDecision.prevent;

      case BrowserLinkKind.download:
        // 后缀已经说明是文件了，不再等 HEAD：直接入队，确认框只留给安装包。
        await _saveFile(request.url);
        return NavigationDecision.prevent;

      case BrowserLinkKind.externalApp:
        final app = link.appName;
        // 网盘（UC）分享页会强制唤起 App。先问一句再离开，然后**真的去拉起**：
        // 包名检测在 Android 11+ 会因 <queries> 覆盖不到而误判「没装」，
        // 把已经装好的 UC 当成没装是最糟的默认分支，所以只在拉起失败后提示。
        final ok = await _confirmExternal(
          title: '打开 $app？',
          message: '要离开风铃分享，用 $app打开这个链接。',
          url: request.url,
        );
        if (!ok || !mounted) return NavigationDecision.prevent;
        final launched = await _launchExternal(request.url);
        final guide = installGuideFor(request.url);
        // 只在「没拉起来、又有安装引导」时才去查包名：查它本身就是误判的来源。
        final installed = !launched && guide != null && await _isInstalled(guide);
        final action = externalOpenActionOf(
          launched: launched,
          hasInstallGuide: guide != null,
          installed: installed,
        );
        if (action == ExternalOpenAction.installGuide) {
          if (guide != null) await _guideInstall(guide);
        } else if (action == ExternalOpenAction.noApp && mounted) {
          await showMessage(
            context,
            title: '没有应用能打开',
            message: '系统里没有找到能处理这个链接的应用，可以复制链接到浏览器里打开。',
          );
        }
        return NavigationDecision.prevent;

      case BrowserLinkKind.otherScheme:
        final ok = await _confirmExternal(
          title: '用浏览器打开？',
          message: '这个链接内置浏览器打不开，交给系统浏览器处理。',
          url: request.url,
        );
        if (ok) await _openExternal(request.url);
        return NavigationDecision.prevent;
    }
  }

  /// 外链确认框：只显示应用名和域名，完整 URL 不铺进对话框（有些 scheme 长到没法看），
  /// 需要时用「复制链接」拿走。按确认返回 true。
  Future<bool> _confirmExternal({
    required String title,
    required String message,
    required String url,
  }) async {
    final host = externalLinkHost(url);
    final ok = await prism.showFloatingDialog<bool>(
      context: context,
      child: prism.AlertDialog(
        title: title,
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          prism.TextButton(
            onPressed: () async {
              await _copy(url);
              if (mounted) Navigator.of(context).pop(false);
            },
            child: const Text('复制链接'),
          ),
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('打开'),
          ),
        ],
        child: Text(host.isEmpty ? message : '$message\n\n$host'),
      ),
    );
    return ok ?? false;
  }

  Future<bool> _isInstalled(ExternalAppInstall guide) async {
    try {
      return await ref
          .read(downloadPlatformProvider)
          .isInstalled(guide.packages);
    } catch (_) {
      // 查不到就当装了：宁可让系统报「没有应用能打开」，也不要误弹下载引导。
      return true;
    }
  }

  /// 没装 UC：主按钮把官方安装包丢进下载中心，次按钮用系统浏览器继续。
  Future<void> _guideInstall(ExternalAppInstall guide) async {
    final choice = await missingAppDialog(context, guide);
    if (!mounted) return;
    if (choice == 2) {
      await _downloadToCenter(
        guide.apkUrl,
        fileName: guide.fileName,
        mimeType: 'application/vnd.android.package-archive',
        doneHint:
            '安装包在后台下载，完成后在下载中心点「安装」；'
            '装好回网盘页面重新点链接。',
      );
    } else if (choice == 1) {
      await _openExternal(_url);
    }
  }

  /// 进下载中心：安装包先确认（装错了要卸载），其它文件直接入队，只给一条提示。
  Future<void> _saveFile(
    String url, {
    HeadInfo? head,
    bool installable = false,
  }) async {
    if (installable) {
      if (!mounted) return;
      final ok = await confirmDialog(
        context,
        title: '下载安装包？',
        message: '这个链接是安装包，将加入下载中心。\n\n$url',
        confirmLabel: '下载',
      );
      if (!ok) return;
    }
    if (!mounted) return;
    await _downloadToCenter(
      url,
      fileName: downloadFileNameOf(
        url,
        disposition: head?.disposition,
        mimeType: head?.contentType,
        fallback: installable ? 'download.apk' : 'download',
      ),
      mimeType: installable ? apkMime : (head?.mimeType ?? ''),
      doneHint: installable ? '安装包在后台下载，完成后在下载中心点「安装」。' : '文件在后台下载，完成后在下载中心查看。',
      openCenter: installable,
    );
  }

  /// 顶栏「下载此页」：把当前地址交给下载中心。图片直开时这就是「保存图片」。
  Future<void> _downloadCurrentPage() async {
    final url = _url;
    if (url.isEmpty || !url.startsWith('http')) return;
    final head = await _probe(url);
    if (!mounted) return;
    await _saveFile(
      url,
      head: head,
      installable: isInstallableFile(url: url, mimeType: head?.contentType),
    );
  }

  /// HEAD 探一下这个地址到底是什么。2 秒内没有答案（超时、断网、地址不合法）
  /// 就返回 null，调用方照网页处理——判断不了别拦。
  Future<HeadInfo?> _probe(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasAuthority) return null;
    final headers = <String, String>{};
    final userAgent = _userAgent;
    if (userAgent != null) headers['user-agent'] = userAgent;
    if (_url.isNotEmpty) headers['referer'] = _url;
    final client = http.Client();
    try {
      final response = await client
          .head(uri, headers: headers)
          .timeout(const Duration(seconds: 2));
      return HeadInfo(
        statusCode: response.statusCode,
        contentType: response.headers['content-type'],
        disposition: response.headers['content-disposition'],
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> _downloadToCenter(
    String url, {
    required String fileName,
    String mimeType = '',
    required String doneHint,
    bool openCenter = true,
    String referer = '',
    String cookie = '',
    String userAgent = '',
  }) async {
    try {
      await ref
          .read(downloadControllerProvider)
          .enqueue(
            url: url,
            fileName: fileName,
            mimeType: mimeType,
            title: _pageTitle ?? widget.title ?? '',
            // 网盘防盗链要 Referer，用当前页面地址。
            referer: referer.isEmpty ? _url : referer,
            cookie: cookie,
            userAgent: userAgent,
          );
      if (!mounted) return;
      await showMessage(context, title: '已加入下载中心', message: doneHint);
      if (!mounted || !openCenter) return;
      await prism.BaseNavigator.push(context, const DownloadCenterPage());
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    }
  }

  /// 交给系统打开这个链接，返回是否真的拉起来了。
  ///
  /// 不在这里弹提示：调用方才知道失败后该引导装 App、还是只提示一句。
  Future<bool> _launchExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// 顶栏 / 地址面板的「系统浏览器」：拉不起来就提示，没有别的分支。
  Future<void> _openExternal(String url) async {
    if (await _launchExternal(url) || !mounted) return;
    await showMessage(
      context,
      title: '没有应用能打开',
      message: '系统里没有找到能处理这个链接的应用，可以复制链接到浏览器里打开。',
    );
  }

  /// 重试时保留错误态并换成加载遮罩：`ErrorState` 一撤，WebView 会先画自己
  /// 的英文错误页，直到新文档真正画出来（`onPageFinished`）才该撤。
  void _reload() {
    setState(() {
      _loadFailed = false;
      _timedOut = false;
      if (_chrome.failed) {
        _retrying = true;
      } else {
        _chrome = _chrome.restarted();
      }
    });
    _armLoadWatchdog();
    _controller.reload();
  }

  void _goBackInPage() => _controller.goBack();

  void _goForwardInPage() => _controller.goForward();

  /// 系统返回：WebView 还有历史就退网页，没有才关掉回原页。
  ///
  /// 历史每次现问，不看 [_chrome] 的缓存值——网盘页在页面内跳转不换文档，
  /// 缓存值停在加载完成那一刻。
  ///
  /// 平台通道也会卡（WebView 渲染进程挂掉时 `canGoBack` 可能一直不回）：等
  /// 1.2 秒拿不到答案就当没有历史，直接把浏览器关掉。以前这里没有超时，
  /// 一次挂住就永久占着 [_handlingBack]，返回键从此全是死的。
  Future<void> _handleBack() async {
    // 问历史要过一次平台通道：这期间再来一次返回不再排一次队，免得连环退。
    if (_handlingBack) return;
    _handlingBack = true;
    try {
      var canGoBack = false;
      try {
        canGoBack = await _controller.canGoBack().timeout(
          const Duration(milliseconds: 1200),
        );
      } catch (_) {
        canGoBack = false;
      }
      if (!mounted) return;
      if (backActionOf(canGoBack: canGoBack, failed: _chrome.failed) ==
          BrowserBackAction.closeBrowser) {
        Navigator.of(context).pop();
        return;
      }
      final before = await _currentUrl();
      await _controller.goBack();
      // 退到的还是同一页：历史里那一层只是 http→https / 302 跳板，等于没退。
      // 蓝奏云点广告和文件夹都会压一层跳板，用户看到的就是「返回一次没反应」。
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      if (before != null && await _currentUrl() == before) {
        Navigator.of(context).pop();
      }
    } finally {
      _handlingBack = false;
    }
  }

  Future<String?> _currentUrl() async {
    try {
      return await _controller.currentUrl().timeout(
        const Duration(milliseconds: 800),
      );
    } catch (_) {
      return null;
    }
  }

  /// 左上角关闭：直接关页面，不走网页历史，也不受 [PopScope] 拦截
  /// （`maybePop` 会被拦成「网页后退」）。
  void _close() => Navigator.of(context).pop();

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = text);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() => _copied = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final background = _background ?? prism.SurfaceLevel.page.colorOf(scheme);
    final address = BrowserAddress.of(_url);
    final page = prism.PrismScaffold(
      bar: PageBar(
        leading: PageBar.action(
          context,
          glyph: Glyphs.close,
          tooltip: '关闭',
          onPressed: _close,
        ),
        titleWidget: _AddressPill(
          address: address,
          expanded: _addressOpen,
          onPressed: () => setState(() => _addressOpen = !_addressOpen),
        ),
        actions: [
          prism.IconButton(
            onPressed: _downloadCurrentPage,
            icon: const Icon(CupertinoIcons.tray_arrow_down, size: 20),
            tooltip: '下载此页',
          ),
          prism.IconButton(
            onPressed: _reload,
            icon: const Icon(CupertinoIcons.refresh, size: 20),
            tooltip: '刷新',
          ),
        ],
      ),
      body: PageBody(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                SizedBox(
                  height: 2,
                  child: _chrome.loading
                      ? prism.LinearProgressIndicator(
                          value: _chrome.fraction,
                          minHeight: 2,
                        )
                      : null,
                ),
                if (widget.password.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.page,
                      AppSpacing.sm,
                      AppSpacing.page,
                      0,
                    ),
                    child: prism.Card(
                      child: prism.ListRow(
                        title: Text(
                          '提取码 ${widget.password}',
                          style: prism.AppTextStyle.subheadline
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onSurface),
                        ),
                        trailing: prism.TonalButton(
                          label: _copied == widget.password ? '已复制' : '复制',
                          size: prism.TonalButtonSize.compact,
                          onPressed: () => _copy(widget.password),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: background,
                        child: WebViewWidget(controller: _controller),
                      ),
                      if (_chrome.booting)
                        ColoredBox(
                          color: background,
                          child: const Center(
                            child: prism.ActivityIndicator.page(),
                          ),
                        ),
                      if (_chrome.failed)
                        ColoredBox(
                          color: background,
                          child: _retrying
                              ? const Center(
                                  child: prism.ActivityIndicator.page(),
                                )
                              : ErrorState(
                                  message: _chrome.error ?? '页面打不开',
                                  onRetry: _reload,
                                ),
                        ),
                    ],
                  ),
                ),
                if (_chrome.showToolbar)
                  _BrowserToolbar(
                    chrome: _chrome,
                    onBack: _goBackInPage,
                    onForward: _goForwardInPage,
                    onReload: _reload,
                    onOpenExternal: () => _openExternal(_url),
                    onCopyLink: () => _copy(_url),
                  ),
              ],
            ),
            if (_addressOpen)
              Positioned(
                top: 0,
                left: AppSpacing.page,
                right: AppSpacing.page,
                child: _UrlPanel(
                  url: _url,
                  copied: _copied == _url,
                  onCopy: () => _copy(_url),
                  onOpenExternal: () => _openExternal(_url),
                ),
              ),
          ],
        ),
      ),
    );
    return PopScope(
      // 返回一律先问本页：WebView 有历史就退网页，没有才关掉回原页。
      //
      // `canPop: false` 同时把 prism 的拖拽返回关掉了：`ModalRoute.popGestureEnabled`
      // 见到 `popGestureDisabled` 就为 false，`DragBackRouteMixin` 连指针都不收。
      // 这一页必须这样——WebView 是平台视图，不参加 Flutter 的手势竞技场，
      // prism 那个横向识别器是场上唯一的选手，横向漂移只要够就把它判成返回，
      // 上下滑动时手指画个弧就可能在滚动的同时把页面 pop 掉。
      // 返回被本页消费掉了：网页有历史就退网页，没有才关页面。
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBack());
      },
      child: page,
    );
  }
}

/// 紧凑地址栏：锁 + 域名，点开看完整 URL。
class _AddressPill extends StatelessWidget {
  const _AddressPill({
    required this.address,
    required this.expanded,
    required this.onPressed,
  });

  final BrowserAddress address;
  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: AppRadii.pill,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            address.secure
                ? CupertinoIcons.lock_fill
                : CupertinoIcons.exclamationmark_triangle,
            size: 12,
            color: address.secure ? scheme.onSurfaceVariant : scheme.error,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              address.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
          ),
          const SizedBox(width: AppSpacing.xxs),
          GlyphIcon(
            expanded ? Glyphs.chevronDown : Glyphs.chevronForward,
            size: 12,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// 展开后的完整 URL：可选中、可复制、可丢给系统浏览器。
class _UrlPanel extends StatelessWidget {
  const _UrlPanel({
    required this.url,
    required this.copied,
    required this.onCopy,
    required this.onOpenExternal,
  });

  final String url;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          prism.SelectableText(
            url,
            maxLines: 4,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              prism.TonalButton(
                label: copied ? '已复制' : '复制链接',
                size: prism.TonalButtonSize.compact,
                onPressed: onCopy,
              ),
              const SizedBox(width: AppSpacing.xs),
              prism.TonalButton(
                label: '系统浏览器',
                size: prism.TonalButtonSize.compact,
                onPressed: onOpenExternal,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 底部工具栏：后退 / 前进 / 刷新 / 系统浏览器 / 复制链接。
/// 只在用得上时出现（[BrowserChrome.showToolbar]）；不压网页，出现时 WebView
/// 自己让出一截，跟手机浏览器收放工具栏一样。
class _BrowserToolbar extends StatelessWidget {
  const _BrowserToolbar({
    required this.chrome,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onOpenExternal,
    required this.onCopyLink,
  });

  final BrowserChrome chrome;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onReload;
  final VoidCallback onOpenExternal;
  final VoidCallback onCopyLink;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.xs,
          AppSpacing.page,
          AppSpacing.xs,
        ),
        // 浮在网页之上的工具排：玻璃；画质关掉时 GlassSurface 自己退成实心。
        child: GlassSurface(
          layer: AppGlassLayer.glass,
          radius: AppRadii.card,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xxs,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              prism.IconButton(
                onPressed: chrome.canGoBackInPage ? onBack : null,
                icon: const GlyphIcon(Glyphs.chevronBack),
                tooltip: '网页后退',
              ),
              prism.IconButton(
                onPressed: chrome.canGoForward ? onForward : null,
                icon: const GlyphIcon(Glyphs.chevronForward),
                tooltip: '网页前进',
              ),
              prism.IconButton(
                onPressed: onReload,
                icon: const Icon(CupertinoIcons.refresh, size: 20),
                tooltip: '刷新',
              ),
              prism.IconButton(
                onPressed: onOpenExternal,
                icon: const Icon(CupertinoIcons.square_arrow_right, size: 20),
                tooltip: '在系统浏览器打开',
              ),
              prism.IconButton(
                onPressed: onCopyLink,
                icon: const GlyphIcon(Glyphs.copy),
                tooltip: '复制链接',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
