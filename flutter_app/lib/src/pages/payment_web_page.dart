import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;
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
class PaymentWebPage extends StatefulWidget {
  const PaymentWebPage({super.key, required this.html, this.title = '支付'});

  final String html;
  final String title;

  @override
  State<PaymentWebPage> createState() => _PaymentWebPageState();
}

class _PaymentWebPageState extends State<PaymentWebPage> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadHtmlString(widget.html);
    });
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        title: widget.title,
        leading: PageBar.action(
          context,
          glyph: Glyphs.close,
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: PageBody(child: WebViewWidget(controller: _controller)),
    );
  }
}
