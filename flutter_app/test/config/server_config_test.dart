import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/config/server_config.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ServerConfig.resetForTest();
  });

  /// 预置一份缓存，`age` 控制新鲜度。
  Future<SharedPreferences> withCache({
    String apiBase = 'http://cache.local:1',
    Duration age = Duration.zero,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ServerConfig.prefsKey: jsonEncode(<String, Object?>{
        'api_base': apiBase,
        'config_base': 'http://cache.local:1',
        'fetched_at': DateTime.now().subtract(age).toIso8601String(),
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await ServerConfig.init(prefs: prefs);
    return prefs;
  }

  test('无缓存时用内置默认值，且标记为需要刷新', () async {
    final prefs = await SharedPreferences.getInstance();
    await ServerConfig.init(prefs: prefs);

    expect(ServerConfig.config.apiBase, ServerConfig.defaultApiBase);
    expect(ServerConfig.isFresh, isFalse);
    expect(
      ServerConfig.endpoints.api,
      '${ServerConfig.defaultApiBase}/api.php',
    );
  });

  test('内置默认地址运行时解码，不以明文留在源码', () {
    final base = ServerConfig.defaultApiBase;
    expect(base, matches(RegExp(r'^http://\d{1,3}(\.\d{1,3}){3}:\d+$')));
    final port = String.fromCharCodes(const [57, 56, 52, 53]);
    expect(base, endsWith(':$port'));
  });

  test('24h 内的缓存直接用，不触发拉取', () async {
    await withCache();

    expect(ServerConfig.config.apiBase, 'http://cache.local:1');
    expect(ServerConfig.isFresh, isTrue);
  });

  test('超过 24h 的缓存视为过期，需要刷新', () async {
    await withCache(age: const Duration(hours: 25));

    expect(ServerConfig.isFresh, isFalse);
    expect(ServerConfig.config.apiBase, 'http://cache.local:1');
  });

  test('拉取成功：解析字段、写缓存、立即生效', () async {
    final prefs = await withCache();
    Uri? requested;
    final client = MockClient((request) async {
      requested = request.url;
      return http.Response(
        jsonEncode(<String, Object?>{
          'api_base': 'http://new.local:2',
          'min_app_version': '1.2.0',
          'message': '维护公告',
          'updated_at': '2026-12-07T00:00:00Z',
        }),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    });

    await ServerConfig.refresh(client: client);

    expect(requested.toString(), 'http://cache.local:1/config.json');
    expect(ServerConfig.config.apiBase, 'http://new.local:2');
    expect(ServerConfig.config.minAppVersion, '1.2.0');
    expect(ServerConfig.config.message, '维护公告');
    expect(ServerConfig.config.updatedAt, isNotNull);
    expect(ServerConfig.isFresh, isTrue);
    expect(
      prefs.getString(ServerConfig.prefsKey),
      contains('http://new.local:2'),
    );
  });

  test('拉取失败保留原值，不抛异常', () async {
    await withCache();
    final client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );

    await ServerConfig.refresh(client: client);

    expect(ServerConfig.config.apiBase, 'http://cache.local:1');
  });

  test('坏 api_base 退回当前地址，其余字段仍生效', () async {
    await withCache();
    final cases = <Map<String, Object?>>[
      {'api_base': 'ftp://x'},
      {'api_base': ''},
    ];
    for (final body in cases) {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({...body, 'min_app_version': '1.0.0'}),
          200,
        ),
      );
      await ServerConfig.refresh(client: client);
      expect(
        ServerConfig.config.apiBase,
        'http://cache.local:1',
        reason: '$body',
      );
      expect(ServerConfig.config.minAppVersion, '1.0.0', reason: '$body');
    }
  });

  test('换 api_base 后仍从固定 config_base 拉配置，坏地址可恢复', () async {
    await withCache();
    final requested = <String>[];
    Future<http.Response> respond(http.Request request) async {
      requested.add(request.url.toString());
      return http.Response(
        jsonEncode(<String, Object?>{'api_base': 'http://127.0.0.1:1'}),
        200,
      );
    }

    await ServerConfig.refresh(client: MockClient(respond));
    await ServerConfig.refresh(client: MockClient(respond));

    expect(ServerConfig.config.apiBase, 'http://127.0.0.1:1');
    expect(requested, [
      'http://cache.local:1/config.json',
      'http://cache.local:1/config.json',
    ]);
  });

  test('换 api_base 清 token 并给出重新登录提示', () async {
    final prefs = await withCache();
    final store = AuthStore(prefs);
    await store.saveToken('old-token');
    await store.saveUserJson('{"id":1,"username":"old"}');
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode(<String, Object?>{'api_base': 'http://new.local:2'}),
        200,
      ),
    );

    await ServerConfig.refresh(client: client, store: store);

    expect(store.token, isEmpty);
    expect(store.userJson, isEmpty);
    expect(ServerConfig.takeNotice(), '服务器地址已更新，请重新登录');
    expect(ServerConfig.takeNotice(), isNull);
  });

  test('api_base 未变时不动登录态', () async {
    final prefs = await withCache();
    final store = AuthStore(prefs);
    await store.saveToken('token');
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode(<String, Object?>{'api_base': 'http://cache.local:1'}),
        200,
      ),
    );

    await ServerConfig.refresh(client: client, store: store);

    expect(store.token, 'token');
    expect(ServerConfig.takeNotice(), isNull);
  });

  test('公告配置：字段缺失为 null（回退接口），存在时按 enabled 解析', () {
    final absent = AppConfig.fromJson(<String, Object?>{
      'api_base': 'https://example.com',
    });
    expect(absent.notice, isNull);

    final off = AppConfig.fromJson(<String, Object?>{
      'api_base': 'https://example.com',
      'notice': {'enabled': false, 'mode': 'once', 'content': 'hi'},
    });
    expect(off.notice, isNotNull);
    expect(off.notice!.enabled, isFalse);
    expect(off.notice!.mode, 'once');
    expect(off.notice!.content, 'hi');

    // 缓存回读也要保留 notice（否则启动一次后会回退到旧接口）。
    final roundTripped = AppConfig.fromJson(off.toJson());
    expect(roundTripped.notice!.mode, 'once');
    expect(roundTripped.notice!.content, 'hi');
  });

  test('版本字段解析：合法格式保留，非法格式忽略', () {
    final config = AppConfig.fromJson(<String, Object?>{
      'api_base': 'https://example.com',
      'min_app_version': '1.2.3-beta.1',
    });
    expect(config.minAppVersion, '1.2.3-beta.1');

    final invalid = AppConfig.fromJson(<String, Object?>{
      'api_base': 'https://example.com',
      'min_app_version': 'v1.2',
    });
    expect(invalid.minAppVersion, isNull);
  });

  test('解析 register/feature/upload/links，缺失字段用默认', () {
    final config = AppConfig.fromJson(<String, Object?>{
      'api_base': 'http://example.test:8443/api.php',
      'site_name': '风铃分享库',
      'register': {'enabled': false, 'require_email': false},
      'feature': {'comments_enabled': false},
      'upload': {'image_max_mb': 5, 'video_max_mb': 60},
      'links': {
        'github': 'https://github.com/x/y',
        'feedback': '',
        'app_name': '风铃',
      },
    });

    expect(config.apiBase, 'http://example.test:8443');
    expect(config.siteName, '风铃分享库');
    expect(config.register.enabled, isFalse);
    expect(config.register.requireEmail, isFalse);
    expect(config.register.requireCaptcha, isTrue);
    expect(config.features.commentsEnabled, isFalse);
    expect(config.features.videoEnabled, isTrue);
    expect(config.upload.imageMaxMb, 5);
    expect(config.upload.videoMaxMb, 60);
    expect(config.upload.apkMaxMb, 150);
    expect(config.upload.commentMaxLength, 1000);
    expect(config.links.github, 'https://github.com/x/y');
    expect(config.links.feedback, isEmpty);
    expect(config.links.appName, '风铃');
  });

  test('endpoints 从 api_base 推导，https 推成 wss', () {
    final httpEndpoints = ServerEndpoints.fromApiBase('http://host:8443');
    expect(httpEndpoints.api, 'http://host:8443/api.php');
    expect(httpEndpoints.ws, 'ws://host:8443/ws');
    expect(httpEndpoints.captcha, 'http://host:8443/captcha.php');

    final httpsEndpoints = ServerEndpoints.fromApiBase(
      'https://example.com/prefix',
    );
    expect(httpsEndpoints.api, 'https://example.com/prefix/api.php');
    expect(httpsEndpoints.ws, 'wss://example.com/prefix/ws');
    expect(httpsEndpoints.captcha, 'https://example.com/prefix/captcha.php');
  });

  test('normalizeApiBase 容忍尾斜杠和误写的 api.php', () {
    expect(ServerConfig.normalizeApiBase('http://h:1/'), 'http://h:1');
    expect(ServerConfig.normalizeApiBase(' http://h:1/api.php '), 'http://h:1');
    expect(ServerConfig.normalizeApiBase('http://'), isNull);
    expect(ServerConfig.normalizeApiBase('http://h:1/?a=1'), isNull);
  });
}
