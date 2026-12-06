import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/config/server_config.dart';

void main() {
  test('只给 api 时按旧版规则推导 ws 和 captcha', () {
    final endpoints = ServerEndpoints.fromJson(<String, Object?>{
      'api': 'http://43.248.184.131:9845/api.php',
    });

    expect(endpoints.api, 'http://43.248.184.131:9845/api.php');
    expect(endpoints.ws, 'ws://43.248.184.131:9845/ws');
    expect(endpoints.captcha, 'http://43.248.184.131:9845/captcha.php');
    expect(endpoints.configUrl, isNull);
  });

  test('显式值覆盖推导，https 推导成 wss', () {
    final explicit = ServerEndpoints.fromJson(<String, Object?>{
      'api': 'https://example.com/api.php',
      'ws': 'wss://example.com/custom',
      'captcha': 'https://example.com/captcha.php',
      'configUrl': 'https://example.com/config.json',
    });

    expect(explicit.ws, 'wss://example.com/custom');
    expect(explicit.captcha, 'https://example.com/captcha.php');
    expect(explicit.configUrl, 'https://example.com/config.json');

    final derived =
        ServerEndpoints.fromJson(<String, Object?>{'api': 'https://example.com/api.php'});
    expect(derived.ws, 'wss://example.com/ws');
  });

  test('配置缺 api 时抛 FormatException', () {
    expect(
      () => ServerEndpoints.fromJson(<String, Object?>{'ws': 'ws://x/ws'}),
      throwsFormatException,
    );
  });
}
