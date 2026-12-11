import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'page_bar.dart';

/// 把服务端签好的 `pay_url + params` 拼成自动提交的 POST 表单。
String buildPaymentFormHtml({
  required String action,
  required String method,
  required Map<String, String> params,
}) {
  const escape = HtmlEscape(HtmlEscapeMode.attribute);
  final inputs = params.entries
      .map(
        (entry) =>
            '<input type="hidden" name="${escape.convert(entry.key)}" '
            'value="${escape.convert(entry.value)}">',
      )
      .join();
  final verb = method.trim().toUpperCase() == 'GET' ? 'GET' : 'POST';
  return '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '</head><body>'
      '<form id="payform" method="$verb" action="${escape.convert(action)}">'
      '$inputs</form>'
      '<script>document.getElementById("payform").submit();</script>'
      '</body></html>';
}

/// 支付表单页：只加载一段本地 HTML（服务端签名后的 form），不当作浏览器用。
///
/// 支付页面必须只有右上角关闭能退出：
/// - `PopScope(canPop:false)` 挡住系统返回/边缘手势；
/// - 拦截 return_url（后台 9851 端口或 `/pay/return`），回到 App 让调用方刷新订单；
/// - `alipays://` / `weixin://` / `intent://` 交给系统应用，不在 WebView 里白屏。
class PaymentWebPage extends StatefulWidget {
  const PaymentWebPage({super.key, required this.html, this.title = '支付'});

  final String html;
  final String title;

  @override
  State<PaymentWebPage> createState() => _PaymentWebPageState();
}

class _PaymentWebPageState extends State<PaymentWebPage> {
  late final WebViewController _controller;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(onNavigationRequest: _onNavigation),
      );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadHtmlString(widget.html);
    });
  }

  /// 后台 return_url：`http://<admin>:9851/` 或路径 `/pay/return`。
  bool _isReturnUrl(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final path = uri.path.toLowerCase();
    return uri.port == 9851 ||
        path == '/pay/return' ||
        path.startsWith('/pay/return/');
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    // 直接 pop：canPop:false 只挡系统返回，不挡显式关闭。
    Navigator.of(context).pop();
  }

  Future<NavigationDecision> _onNavigation(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;

    if (_isReturnUrl(uri)) {
      _close();
      return NavigationDecision.prevent;
    }

    final scheme = uri.scheme.toLowerCase();
    // 拒绝历史回退到空白页（WebView 的 overscroll 返回）。
    if (scheme == 'about') return NavigationDecision.prevent;
    if (scheme.isEmpty ||
        scheme == 'http' ||
        scheme == 'https' ||
        scheme == 'data' ||
        scheme == 'file') {
      return NavigationDecision.navigate;
    }

    final opened = await _launchExternal(uri);
    if (!opened) _showInstallHint(uri);
    return NavigationDecision.prevent;
  }

  Future<bool> _launchExternal(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      // 落到下面的 intent:// 兼容分支。
    }
    if (uri.scheme == 'intent') {
      final match = RegExp(r'scheme=([^;]+)').firstMatch(uri.fragment);
      final scheme = match?.group(1);
      if (scheme != null) {
        try {
          return await launchUrl(
            Uri.parse('$scheme://'),
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          return false;
        }
      }
    }
    return false;
  }

  void _showInstallHint(Uri uri) {
    final text = '${uri.scheme} ${uri.fragment} ${uri.query}'.toLowerCase();
    final app = text.contains('alipay')
        ? '支付宝'
        : text.contains('weixin') || text.contains('wechat')
        ? '微信'
        : '支付宝或微信';
    prism.BannerHost.maybeOf(
      context,
    )?.show('请先安装$app', level: prism.BannerLevel.warning);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: prism.PrismScaffold(
        bar: PageBar(
          title: widget.title,
          leading: PageBar.action(
            context,
            glyph: Glyphs.close,
            tooltip: '关闭',
            onPressed: _close,
          ),
        ),
        body: PageBody(child: WebViewWidget(controller: _controller)),
      ),
    );
  }
}
