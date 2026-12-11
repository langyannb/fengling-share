import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/config/community_links.dart';

void main() {
  test('服务端有加群链接就用链接', () {
    final uri = qqGroupTarget('https://qun.qq.com/x', '1026766589');
    expect(uri.toString(), 'https://qun.qq.com/x');
  });

  test('没有链接时按群号拼 mqqapi 加群卡片', () {
    final uri = qqGroupTarget('', '1026766589')!;
    expect(uri.scheme, 'mqqapi');
    expect(uri.host, 'card');
    expect(uri.queryParameters['uin'], '1026766589');
    expect(uri.queryParameters['card_type'], 'group');
  });

  test('群号夹着文字也能取数字', () {
    final uri = qqGroupTarget('', '群号 1026766589');
    expect(uri?.queryParameters['uin'], '1026766589');
  });

  test('链接和群号都没有时隐藏入口', () {
    expect(qqGroupTarget('', ''), isNull);
  });

  test('webTarget 只放行 http/https，并补 https', () {
    expect(webTarget('pd.qq.com/x')?.toString(), 'https://pd.qq.com/x');
    expect(webTarget(''), isNull);
    expect(webTarget('mqqapi://card/show_pslcard'), isNull);
  });
}
