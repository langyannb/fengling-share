import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../browse/widgets/dialogs.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 内置浏览器：网盘地址在 App 内打开，非 http(s) 与下载意图先确认再交给系统。
///
/// shortcut: 下载拦截只认 URL 后缀（apk/zip/...），没有接 DownloadListener；
/// 接下载中心时改成拦截真实的下载请求。
class WebPage extends StatefulWidget {
  const WebPage({super.key, required this.url, this.password = '', this.title});

  final String url;
  final String password;
  final String? title;

  @override
  State<WebPage> createState() => _WebPageState();
}

class _WebPageState extends State<WebPage> {
  static const _downloadEndings = {
    '.apk',
    '.apks',
    '.xapk',
    '.zip',
    '.rar',
    '.7z',
    '.exe',
    '.ipa',
    '.dmg',
    '.torrent',
  };

  /// 非 http(s) 的 scheme 对应要拉起的应用名（旧版 ExternalJumpDialog 的子集）。
  static const _schemes = {
    'uclink': 'UC 浏览器',
    'ucbrowser': 'UC 浏览器',
    'weixin': '微信',
    'wechat': '微信',
    'mqq': 'QQ',
    'mqqapi': 'QQ',
    'mqqwpa': 'QQ',
    'mqqopensdkapi': 'QQ',
    'alipay': '支付宝',
    'alipays': '支付宝',
    'taobao': '淘宝',
    'bilibili': '哔哩哔哩',
    'baiduboxapp': '百度',
    'thunder': '迅雷',
    'mailto': '电子邮件',
    'tel': '电话',
    'sms': '短信',
  };

  late final WebViewController _controller;
  late String _url = widget.url;
  String? _title;
  String? _error;
  bool _loading = true;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _loading = progress < 100);
          },
          onPageFinished: (url) async {
            final title = await _controller.getTitle();
            if (!mounted) return;
            setState(() {
              _url = url;
              _loading = false;
              if (title != null && title.trim().isNotEmpty) _title = title;
            });
          },
          onWebResourceError: (error) {
            // 子资源失败不打扰用户，只有主文档打不开才算错误。
            if (error.isForMainFrame != true || !mounted) return;
            setState(() {
              _loading = false;
              _error = '打不开这个页面（${error.errorCode}）';
            });
          },
          onNavigationRequest: _onNavigation,
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<NavigationDecision> _onNavigation(NavigationRequest request) async {
    final url = request.url;
    final uri = Uri.tryParse(url);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (scheme == 'http' || scheme == 'https') {
      if (!request.isMainFrame) return NavigationDecision.navigate;
      final path = uri?.path.toLowerCase() ?? '';
      final isDownload = _downloadEndings.any(path.endsWith);
      if (!isDownload) return NavigationDecision.navigate;
      final ok = await confirmDialog(
        context,
        title: '下载文件？',
        message: '这个链接看起来是要下载文件：\n$url\n\n本批由系统浏览器接手下载。',
        confirmLabel: '用浏览器打开',
      );
      if (ok) await _launchExternal(url);
      return NavigationDecision.prevent;
    }

    final app = _schemes[scheme];
    if (app == null) return NavigationDecision.navigate;
    final label = app;
    final ok = await confirmDialog(
      context,
      title: '打开 $label？',
      message: '要离开风铃分享，用 $label 打开这个链接。\n\n$url',
      confirmLabel: '打开',
    );
    if (ok) await _launchExternal(url);
    return NavigationDecision.prevent;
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

  Future<void> _copyPassword() async {
    await Clipboard.setData(ClipboardData(text: widget.password));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(
        title: _title ?? widget.title ?? '内置浏览器',
        leading: PageBar.back(context),
        actions: [
          prism.IconButton(
            onPressed: () => _controller.reload(),
            icon: const Icon(CupertinoIcons.refresh, size: 20),
            tooltip: '刷新',
          ),
          prism.IconButton(
            onPressed: () => _launchExternal(_url),
            icon: const GlyphIcon(Glyphs.chevronForward),
            tooltip: '在系统浏览器打开',
          ),
        ],
      ),
      body: PageBody(
        child: Column(
          children: [
            SizedBox(
              height: prism.LoadingBar.extent,
              child: prism.LoadingBar(active: _loading),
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
                      label: _copied ? '已复制' : '复制',
                      size: prism.TonalButtonSize.compact,
                      onPressed: _copyPassword,
                    ),
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.page),
                child: Text(
                  _error!,
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.error),
                ),
              ),
            Expanded(
              child: WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
    );
  }
}
