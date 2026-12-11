import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AuthStore> storeWith({String token = 'tok'}) async {
    SharedPreferences.setMockInitialValues(
      token.isEmpty ? <String, Object>{} : {AuthStore.keyToken: token},
    );
    return AuthStore(await SharedPreferences.getInstance());
  }

  ApiClient apiWith(
    http.Client mock,
    AuthStore store, {
    void Function()? onUnauthorized,
  }) => ApiClient(
    baseUrl: () => 'http://example.test/api.php',
    store: store,
    client: mock,
    onUnauthorized: onUnauthorized,
  );

  http.Response envelope(Object? data, {int status = 200}) => http.Response(
    jsonEncode({'code': 0, 'msg': '', 'data': data}),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  http.Response failure(int code, String msg, {int status = 400}) =>
      http.Response(
        jsonEncode({'code': code, 'msg': msg}),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  group('请求形态', () {
    test('无参数用 GET，action 进 query', () async {
      late http.Request captured;
      final store = await storeWith(token: '');
      final api = apiWith(
        MockClient((request) async {
          captured = request;
          return envelope(<Object?>[]);
        }),
        store,
      );

      await api.call('categories');

      expect(captured.method, 'GET');
      expect(captured.url.path, '/api.php');
      expect(captured.url.queryParameters['action'], 'categories');
      expect(captured.headers['Authorization'], isNull);
    });

    test('有参数用 POST JSON，并带 Bearer token', () async {
      late http.Request captured;
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((request) async {
          captured = request;
          return envelope(null);
        }),
        store,
      );

      await api.call('apps', params: {'page': 1, 'keyword': '风铃'});

      expect(captured.method, 'POST');
      expect(captured.headers['Authorization'], 'Bearer tok');
      expect(captured.headers['content-type'], contains('application/json'));
      expect(jsonDecode(captured.body), {'page': 1, 'keyword': '风铃'});
    });
  });

  group('三种 data 形状', () {
    test('顶层数组（categories）', () async {
      final store = await storeWith(token: '');
      final api = apiWith(
        MockClient(
          (_) async => envelope([
            {
              'id': '1',
              'parent_id': 0,
              'name': '工具',
              'color': '#fff',
              'icon': '',
              'sort_order': '2',
              'created_at': '',
            },
          ]),
        ),
        store,
      );

      final categories = await FenglingApi(api).categories();

      expect(categories.single.id, 1);
      expect(categories.single.name, '工具');
    });

    test('对象（version）', () async {
      final store = await storeWith(token: '');
      final api = apiWith(
        MockClient(
          (_) async => envelope({
            'version': '1.1.26',
            'url': '',
            'update_log': '',
            'update_mode': 'internal',
            'force_update': 0,
            'size_mb': '7.5',
            'release_date': '2026-01-02',
          }),
        ),
        store,
      );

      final version = await FenglingApi(api).version();

      expect(version.version, '1.1.26');
      expect(version.sizeMb, 7.5);
    });

    test('data 为 null 的成功响应', () async {
      final store = await storeWith(token: 'tok');
      final api = apiWith(MockClient((_) async => envelope(null)), store);

      await api.none('logout');
    });
  });

  group('错误映射', () {
    test('HTTP 401（未登录文案）抛 UnauthorizedException 并清 token', () async {
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((_) async => failure(401, '未登录', status: 401)),
        store,
      );

      await expectLater(
        api.call('user_me'),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(store.token, isEmpty);
    });

    test('HTTP 400 + “登录已失效” 文案同样按未登录处理', () async {
      final store = await storeWith(token: 'tok');
      final api = apiWith(MockClient((_) async => failure(1, '登录已失效')), store);

      await expectLater(
        api.call('user_me'),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(store.token, isEmpty);
    });

    test('HTTP 400 + code 1 映射为参数错误', () async {
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((_) async => failure(1, '缺少参数 id')),
        store,
      );

      await expectLater(
        api.call('apps'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.badRequest)
              .having((e) => e.code, 'code', 1)
              .having((e) => e.httpStatus, 'httpStatus', 400)
              .having((e) => e.message, 'message', '缺少参数 id'),
        ),
      );
    });

    test('HTTP 500 + code -1 映射为服务端异常', () async {
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((_) async => failure(-1, '服务器错误: boom', status: 500)),
        store,
      );

      await expectLater(
        api.call('apps'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.server)
              .having((e) => e.code, 'code', -1)
              .having((e) => e.httpStatus, 'httpStatus', 500),
        ),
      );
    });

    test('非 JSON 响应映射为 malformed', () async {
      final store = await storeWith(token: '');
      final api = apiWith(
        MockClient((_) async => http.Response('<html>502</html>', 502)),
        store,
      );

      await expectLater(
        api.call('apps'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.malformed)
              .having((e) => e.httpStatus, 'httpStatus', 502),
        ),
      );
    });

    test('网络异常映射为 transport', () async {
      final store = await storeWith(token: '');
      final api = apiWith(
        MockClient((_) async => throw http.ClientException('boom')),
        store,
      );

      await expectLater(
        api.call('apps'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.kind,
            'kind',
            ApiErrorKind.transport,
          ),
        ),
      );
    });
  });

  group('401 全局回调', () {
    test('401 清 token 并回调一次', () async {
      var signedOut = 0;
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((_) async => failure(401, '登录已失效', status: 401)),
        store,
        onUnauthorized: () => signedOut++,
      );

      await expectLater(
        api.call('user_me'),
        throwsA(isA<UnauthorizedException>()),
      );

      expect(store.token, isEmpty);
      expect(signedOut, 1);
    });

    test('403 是业务错误，不触发登录过期回调', () async {
      var signedOut = 0;
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((_) async => failure(403, '没有权限', status: 403)),
        store,
        onUnauthorized: () => signedOut++,
      );

      await expectLater(api.call('admin_users'), throwsA(isA<ApiException>()));

      expect(store.token, 'tok');
      expect(signedOut, 0);
    });
  });

  group('multipart 上传', () {
    test('user_avatar 用 file 字段并带 Bearer token', () async {
      final dir = await Directory.systemTemp.createTemp('fengling-avatar');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/a.png')
        ..writeAsBytesSync(utf8.encode('PNGDATA'));

      late http.Request captured;
      final store = await storeWith(token: 'tok');
      final api = apiWith(
        MockClient((request) async {
          captured = request;
          return envelope({'url': 'https://example.test/a.jpg'});
        }),
        store,
      );

      final data = await api.upload('user_avatar', file: file);

      expect(data, {'url': 'https://example.test/a.jpg'});
      expect(captured.method, 'POST');
      expect(captured.url.queryParameters['action'], 'user_avatar');
      expect(captured.headers['Authorization'], 'Bearer tok');
      expect(captured.headers['content-type'], contains('multipart/form-data'));
      expect(captured.body, contains('name="file"'));
      expect(captured.body, contains('a.png'));
    });
  });
}
