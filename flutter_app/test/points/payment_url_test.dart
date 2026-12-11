import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/points/payment_url.dart';

void main() {
  test('pay_url 拼参数：保留原 query 并编码 sign', () {
    final url = buildPaymentUrl(
      'https://pay.example/submit.php?channel=alipay',
      {'subject': '积分 600', 'sign': 'a+b/c=', 'money': '6.00'},
    );
    final uri = Uri.parse(url);
    expect(uri.host, 'pay.example');
    expect(uri.path, '/submit.php');
    expect(uri.queryParameters['channel'], 'alipay');
    expect(uri.queryParameters['subject'], '积分 600');
    expect(uri.queryParameters['sign'], 'a+b/c=');
    expect(uri.queryParameters['money'], '6.00');
    expect(url, contains('%2B'));
    expect(url, contains('%2F'));
  });
}
