/// 易支付的 H5 跳转：`pay_url` 上补齐服务端签好的参数（含 sign），
/// 由 `Uri` 统一做 URL 编码，系统浏览器负责后续的 `alipays://` / `weixin://`。
Uri buildPaymentUrl(String payUrl, Map<String, String> params) {
  final base = Uri.parse(payUrl);
  return base.replace(
    queryParameters: {...base.queryParameters, ...params},
  );
}
