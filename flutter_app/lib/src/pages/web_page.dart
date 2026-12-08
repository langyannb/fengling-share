import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../browser/browser_rules.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/states.dart';
import '../design/tokens.dart';
import '../download/download_providers.dart';
import 'download_center_page.dart';
import 'page_bar.dart';

/// 内置浏览器：网盘地址在 App 内打开，非 http(s) 与下载意图先确认再交给系统。
///
/// 系统返回（[backActionOf]）：网页还有上一级就退网页，没有才关掉浏览器回原页；
/// 左上角 × 是关闭按钮，直接关，不参与网页历史。
///
/// shortcut: webview_flutter 没有 DownloadListener，`Content-Disposition` 看不到，
/// 下载意图只能按 URL 后缀判断；网盘二次跳转后的真实下载仍由系统浏览器接手。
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
              // 重试中不清 error：清了错误页就没了，WebView 会露出自己的错误页，
              // 等 onPageFinished 新文档画出来再清。
              if (!_retrying) _chrome = _chrome.restarted();
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              // 新文档已经画出来，这才撤重试遮罩；getTitle 挂了也不能卡住。
              // 错误页也会走到这里，那种情况保留 error 让 ErrorState 继续盖着。
              _retrying = false;
              _url = url;
              if (!_loadFailed) {
                _chrome = _chrome.restarted().copyWith(progress: 100);
              }
            });
            final title = await _controller.getTitle();
            if (!mounted) return;
            if (title != null && title.trim().isNotEmpty) {
              setState(() => _pageTitle = title);
            }
            await _syncChrome();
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
    _load();
  }

  /// 先把 UA 换掉再发第一个请求：网盘按 UA 判定 WebView 时会直接给残缺页。
  Future<void> _load() async {
    await _normalizeUserAgent();
    if (!mounted) return;
    try {
      await _controller.loadRequest(Uri.parse(widget.url));
    } catch (_) {
      _fail('链接格式不对，打不开这个页面');
    }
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
      final userAgent = await _controller.getUserAgent();
      if (userAgent == null) return;
      await _controller.setUserAgent(browserUserAgentOf(userAgent));
    } catch (_) {
      // 拿不到默认 UA 就保持系统值，不影响加载。
    }
  }

  void _fail(String message) {
    if (!mounted) return;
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
      final canGoBack = await _controller.canGoBack();
      final canGoForward = await _controller.canGoForward();
      final probe = await _controller.runJavaScriptReturningResult(
        scrollableProbe,
      );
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

      case BrowserLinkKind.apk:
        final ok = await confirmDialog(
          context,
          title: '下载安装包？',
          message: '这个链接是 APK 直链，将加入下载中心。\n\n${request.url}',
          confirmLabel: '下载',
        );
        if (ok) {
          await _downloadToCenter(
            request.url,
            fileName: downloadFileNameOf(request.url, fallback: 'download.apk'),
            mimeType: 'application/vnd.android.package-archive',
            doneHint: '安装包在后台下载，完成后在下载中心点「安装」。',
          );
        }
        return NavigationDecision.prevent;

      case BrowserLinkKind.download:
        final ok = await confirmDialog(
          context,
          title: '下载文件？',
          message: '这个链接看起来是要下载文件，将加入下载中心。\n\n${request.url}',
          confirmLabel: '下载',
        );
        if (ok) {
          await _downloadToCenter(
            request.url,
            fileName: downloadFileNameOf(request.url),
            doneHint: '文件在后台下载，完成后在下载中心查看。',
          );
        }
        return NavigationDecision.prevent;

      case BrowserLinkKind.externalApp:
        final app = link.appName;
        // 网盘（UC）分享页会强制唤起 App，没装就先引导下载，否则点了只会「打不开」。
        final guide = installGuideFor(request.url);
        if (guide != null && !await _isInstalled(guide)) {
          await _guideInstall(guide);
          return NavigationDecision.prevent;
        }
        final ok = await _confirmExternal(
          title: '打开 $app？',
          message: '要离开风铃分享，用 $app打开这个链接。',
          url: request.url,
        );
        if (ok) await _launchExternal(request.url);
        return NavigationDecision.prevent;

      case BrowserLinkKind.otherScheme:
        final ok = await _confirmExternal(
          title: '用浏览器打开？',
          message: '这个链接内置浏览器打不开，交给系统浏览器处理。',
          url: request.url,
        );
        if (ok) await _launchExternal(request.url);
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
        doneHint: '安装包在后台下载，完成后在下载中心点「安装」；'
            '装好回网盘页面重新点链接。',
      );
    } else if (choice == 1) {
      await _launchExternal(_url);
    }
  }

  Future<void> _downloadToCenter(
    String url, {
    required String fileName,
    String mimeType = '',
    required String doneHint,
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
            referer: _url,
          );
      if (!mounted) return;
      await showMessage(context, title: '已加入下载中心', message: doneHint);
      if (!mounted) return;
      await prism.BaseNavigator.push(context, const DownloadCenterPage());
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    }
  }

  Future<void> _launchExternal(String url) async {
    final uri = Uri.tryParse(url);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }
    if (launched || !mounted) return;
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
      if (_chrome.failed) {
        _retrying = true;
      } else {
        _chrome = _chrome.restarted();
      }
    });
    _controller.reload();
  }

  void _goBackInPage() => _controller.goBack();

  void _goForwardInPage() => _controller.goForward();

  /// 系统返回：WebView 还有历史就退网页，没有才关掉回原页。
  ///
  /// 历史每次现问，不看 [_chrome] 的缓存值——网盘页在页面内跳转不换文档，
  /// 缓存值停在加载完成那一刻。
  Future<void> _handleBack() async {
    // 问历史要过一次平台通道：这期间再来一次返回不再排一次队，免得连环退。
    if (_handlingBack) return;
    _handlingBack = true;
    try {
      var canGoBack = false;
      try {
        canGoBack = await _controller.canGoBack();
      } catch (_) {
        canGoBack = false;
      }
      if (backActionOf(canGoBack: canGoBack, failed: _chrome.failed) ==
          BrowserBackAction.goBackInPage) {
        await _controller.goBack();
        return;
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      _handlingBack = false;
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
    final background =
        _background ?? prism.SurfaceLevel.page.colorOf(scheme);
    final address = BrowserAddress.of(_url);
    final page = prism.PrismScaffold(
      bar: PageBar(
        leading: prism.IconButton(
          onPressed: _close,
          icon: const GlyphIcon(Glyphs.close),
          tooltip: '关闭',
        ),
        titleWidget: _AddressPill(
          address: address,
          expanded: _addressOpen,
          onPressed: () => setState(() => _addressOpen = !_addressOpen),
        ),
        actions: [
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
                          onPressed: () =>
                              _copy(widget.password),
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
                    onOpenExternal: () => _launchExternal(_url),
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
                  onOpenExternal: () => _launchExternal(_url),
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
      // 代价是浏览器这一段没有预测返回预览：返回被本页消费掉了，不是路由转场。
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
            style: prism.AppTextStyle.footnote.of(context).copyWith(
              color: scheme.onSurfaceVariant,
            ),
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
        child: prism.Card(
          radius: AppRadii.card,
          inert: true,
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
