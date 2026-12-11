import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// 内置浏览器：网盘地址在 App 内打开，非 http(s) 交系统，文件进下载中心。
///
/// 页面本身不做加载判定：一切以 WebView 自己的 [NavigationDelegate] 为准
/// （onPageStarted / onPageFinished / onProgress / onWebResourceError），
/// 不设超时、不探类型、不拦 URL。http(s) 一律照网页加载，文件由原生
/// DownloadListener 接住（蓝奏云的下载按钮是 JS 触发的，Flutter 层看不到）。
///
/// 系统返回：`canGoBack()` 有历史就退一层，到底了才关掉浏览器回原页。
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

  /// 原生侧（WebViewBridge.kt）：WebView 设置 / 历史 / 下载。
  static const _native = MethodChannel('fengling/webview');

  int _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;
  String? _error;
  String? _pageTitle;
  bool _addressOpen = false;
  String? _copied;
  Color? _background;

  /// 原生侧握着的 WebView id；页面切走后旧的 stop 靠它作废。
  int? _webViewId;

  /// 入口文档画完清一次历史：入口的 302 跳转不该占掉一次「返回」。
  bool _historyCleared = false;

  /// 正在处理一次返回，期间不再接第二次（平台通道没回来时按没有历史处理）。
  bool _handlingBack = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      // 网盘页面（蓝奏 / 123 / 夸克）没有 JS 就不能用；只在 http(s) 页面里跑。
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _addressOpen = false;
              // 新文档开始了，上一次的错误不再代表这一页。
              _error = null;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              _url = url;
              _progress = 100;
              _error = null;
            });
            final title = await _controller.getTitle().timeout(
              const Duration(seconds: 3),
              onTimeout: () => null,
            );
            if (mounted && title != null && title.trim().isNotEmpty) {
              setState(() => _pageTitle = title);
            }
            await _syncHistory();
            if (!_historyCleared) {
              _historyCleared = true;
              unawaited(_clearHistory());
            }
            unawaited(_probeTimer());
          },
          onWebResourceError: (error) {
            // 子资源失败不打扰用户，只有主文档打不开才算错误。
            if (error.isForMainFrame != true || !mounted) return;
            setState(() => _error = '打不开这个页面（${error.errorCode}）');
          },
          onNavigationRequest: _onNavigation,
        ),
      );
    _native.setMethodCallHandler(_onNativeCall);
    // 平台视图先真正进树、量出尺寸再加载：0 尺寸下加载时 html/body 的百分比
    // 高度会算成 0，DOM 有内容却整页空白（旧版 Kotlin 踩过同一个坑）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _native.setMethodCallHandler(null);
    // 离开就停掉加载：上一页还在跑重定向时又打开同一链接，两个 WebView 会抢加载。
    final id = _webViewId;
    if (id != null) {
      _native.invokeMethod<void>('stop', {'id': id}).catchError((Object _) {});
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (!mounted) return;
    await _attachNative();
    if (!mounted) return;
    // 网盘按 UA 判定 WebView 时会直接给残缺页，换成普通手机浏览器的 UA 再加载。
    try {
      final ua = await _controller.getUserAgent().timeout(
        const Duration(seconds: 3),
      );
      if (ua != null) {
        await _controller.setUserAgent(browserUserAgentOf(ua));
      }
    } catch (_) {
      // 拿不到默认 UA 就保持系统值，不影响加载。
    }
    if (!mounted) return;
    try {
      await _controller.loadRequest(Uri.parse(widget.url));
    } catch (_) {
      setState(() => _error = '链接格式不对，打不开这个页面');
    }
  }

  /// 把 WebView 交给原生侧调成真浏览器并挂上 DownloadListener。
  ///
  /// 冷启动时插件的 native WebView 可能还没建好，隔一会儿再试几次；
  /// 一直拿不到（非 Android / 插件没起来）就只少了原生那两块能力。
  Future<void> _attachNative() async {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        final id = platform.webViewIdentifier;
        final ok = await _native.invokeMethod<bool>('attach', {'id': id});
        if (ok == true) {
          _webViewId = id;
          return;
        }
      } catch (_) {
        // 插件还没把实例交给 native，下一轮再试。
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
    }
  }

  /// 临时诊断：蓝奏云的文件列表靠 jQuery 1.2.6 的 `$.ajax`，它的回调是
  /// `setTimeout(..., 13)` 里派发的。如果 WebView 的定时器不跑，请求 200 了
  /// 回调也不会执行 —— 页面就永远停在站点自己的「努力加载中」。
  Future<void> _probeTimer() async {
    try {
      await _controller.runJavaScript(
        'window.__flT=0;setTimeout(function(){window.__flT=1},120)',
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final value = await _controller.runJavaScriptReturningResult(
        'window.__flT',
      );
      debugPrint('[FLWebView] timer=$value');
    } catch (_) {
      // 页面已经跳走，忽略。
    }
  }

  Future<void> _clearHistory() async {
    final id = _webViewId;
    if (id == null) return;
    try {
      await _native.invokeMethod<void>('clearHistory', {'id': id});
    } catch (_) {
      // 清不掉只是返回多一层，不影响页面。
    }
    await _syncHistory();
  }

  Future<void> _syncHistory() async {
    try {
      final back = await _controller.canGoBack().timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
      final forward = await _controller.canGoForward().timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
      if (!mounted) return;
      setState(() {
        _canGoBack = back;
        _canGoForward = forward;
      });
    } catch (_) {
      // about:blank 之类拿不到页面状态，保持原值。
    }
  }

  /// 原生 DownloadListener 报上来的下载：蓝奏云这类 JS 触发的下载只有它接得住。
  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'download' || !mounted) return;
    final args = call.arguments;
    if (args is! Map) return;
    final url = '${args['url'] ?? ''}'.trim();
    if (!url.startsWith('http')) return;
    final mime = '${args['mimeType'] ?? ''}';
    final installable = isInstallableFile(url: url, mimeType: mime);
    await _download(
      url,
      fileName: downloadFileNameOf(
        url,
        disposition: '${args['contentDisposition'] ?? ''}',
        mimeType: mime,
        fallback: installable ? 'download.apk' : 'download',
      ),
      mimeType: mime,
      referer: '${args['referer'] ?? ''}',
      cookie: '${args['cookie'] ?? ''}',
      userAgent: '${args['userAgent'] ?? ''}',
    );
  }

  /// 入队并打开下载中心：点下去就有条目，不会静默失败。
  Future<void> _download(
    String url, {
    required String fileName,
    String mimeType = '',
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
            // 网盘防盗链要 Referer / Cookie / 真实 UA。
            referer: referer.isEmpty ? _url : referer,
            cookie: cookie,
            userAgent: userAgent,
          );
      if (!mounted) return;
      await prism.BaseNavigator.push(context, const DownloadCenterPage());
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    }
  }

  /// 顶栏「下载此页」：把当前地址交给下载中心（图片直开时就是存图）。
  void _downloadCurrentPage() {
    if (!_url.startsWith('http')) return;
    unawaited(
      _download(_url, fileName: downloadFileNameOf(_url, fallback: 'download')),
    );
  }

  /// 只拦非 http(s)：其余一律交给 WebView 自己加载，文件由 DownloadListener 接。
  Future<NavigationDecision> _onNavigation(NavigationRequest request) async {
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final scheme = schemeOf(request.url);
    if (scheme != 'http' && scheme != 'https') {
      if (scheme == 'about' || scheme == 'data' || scheme == 'blob') {
        return NavigationDecision.navigate;
      }
      await _openExternal(request.url, scheme: scheme);
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  /// 非 http(s) 链接：问一句再交给系统，拉不起来时按需引导装 App。
  Future<void> _openExternal(String url, {required String scheme}) async {
    final app = externalSchemes[scheme];
    final host = externalLinkHost(url);
    final ok = await prism.showFloatingDialog<bool>(
      context: context,
      child: prism.AlertDialog(
        title: app == null ? '用其它应用打开？' : '打开 $app？',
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
        child: Text(host.isEmpty ? '要离开风铃分享，用其它应用打开这个链接。' : '要离开风铃分享，用其它应用打开这个链接。\n\n$host'),
      ),
    );
    if (ok != true || !mounted) return;
    if (await _launch(url)) return;
    final guide = installGuideFor(url);
    if (guide != null && !await _isInstalled(guide)) {
      if (!mounted) return;
      final choice = await missingAppDialog(context, guide);
      if (!mounted) return;
      if (choice == 2) {
        await _download(
          guide.apkUrl,
          fileName: guide.fileName,
          mimeType: apkMime,
        );
      } else if (choice == 1) {
        await _launch(_url);
      }
      return;
    }
    if (!mounted) return;
    await showMessage(
      context,
      title: '没有应用能打开',
      message: '系统里没有找到能处理这个链接的应用，可以复制链接到浏览器里打开。',
    );
  }

  Future<bool> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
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

  /// 系统返回：有历史就退一层，到底了才关浏览器。
  Future<void> _handleBack() async {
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
      if (canGoBack) {
        await _controller.goBack();
        return;
      }
      Navigator.of(context).pop();
    } finally {
      _handlingBack = false;
    }
  }

  /// 左上角关闭：直接关页面，不走网页历史，也不受 [PopScope] 拦截。
  void _close() => Navigator.of(context).pop();

  void _reload() {
    setState(() {
      _error = null;
      _progress = 0;
    });
    unawaited(_controller.reload());
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = text);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() => _copied = null);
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

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final background = _background ?? prism.SurfaceLevel.page.colorOf(scheme);
    final page = prism.PrismScaffold(
      bar: PageBar(
        leading: PageBar.action(
          context,
          glyph: Glyphs.close,
          tooltip: '关闭',
          onPressed: _close,
        ),
        titleWidget: _AddressPill(
          address: BrowserAddress.of(_url),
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
                  child: _progress < 100 && _error == null
                      ? prism.LinearProgressIndicator(
                          value: _progress / 100,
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
                      if (_error case final error?)
                        ColoredBox(
                          color: background,
                          child: ErrorState(message: error, onRetry: _reload),
                        ),
                    ],
                  ),
                ),
                if (_canGoBack || _canGoForward)
                  _BrowserToolbar(
                    canGoBack: _canGoBack,
                    canGoForward: _canGoForward,
                    onBack: _controller.goBack,
                    onForward: _controller.goForward,
                    onReload: _reload,
                    onOpenExternal: () => _openExternal(
                      _url,
                      scheme: schemeOf(_url),
                    ),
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
                  onOpenExternal: () => _openExternal(
                    _url,
                    scheme: schemeOf(_url),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return PopScope(
      // 返回一律先问本页：有历史就退网页，没有才关掉回原页。
      //
      // `canPop: false` 同时把 prism 的拖拽返回关掉了：WebView 是平台视图，
      // 不参加 Flutter 的手势竞技场，横向漂移会被判成返回而 pop 掉整页。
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
/// 只在网页有历史时出现；出现时 WebView 让出一截，不压内容。
class _BrowserToolbar extends StatelessWidget {
  const _BrowserToolbar({
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onOpenExternal,
    required this.onCopyLink,
  });

  final bool canGoBack;
  final bool canGoForward;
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
                onPressed: canGoBack ? onBack : null,
                icon: const GlyphIcon(Glyphs.chevronBack),
                tooltip: '网页后退',
              ),
              prism.IconButton(
                onPressed: canGoForward ? onForward : null,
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
