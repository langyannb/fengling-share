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

  late List<http.Request> requests;

  Future<FenglingApi> apiWith(Map<String, Object?> dataByAction) async {
    requests = [];
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      final action = request.url.queryParameters['action'] ?? '';
      return http.Response(
        jsonEncode({'code': 0, 'msg': '', 'data': dataByAction[action]}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    return FenglingApi(
      ApiClient(
        baseUrl: () => 'http://example.test/api.php',
        store: AuthStore(prefs),
        client: client,
      ),
    );
  }

  Map<String, Object?> bodyOf(http.Request request) =>
      Map<String, Object?>.from(jsonDecode(request.body) as Map);

  test('login：解析 token + user，POST JSON', () async {
    final api = await apiWith({
      'login': {
        'token': 'tok-1',
        'user': {
          'id': 1,
          'username': 'zjyzjy',
          'nickname': '浪颜',
          'email': 'a@b.com',
          'email_verified': 1,
          'avatar': '',
          'bio': '',
          'role': 'admin',
          'is_active': 1,
          'created_at': '2026-08-01 17:49:04',
          'tags': ['最帅之人'],
        },
      },
    });

    final result = await api.login(username: 'zjyzjy', password: 'secret');

    expect(result.token, 'tok-1');
    expect(result.user.nickname, '浪颜');
    expect(result.user.tags, ['最帅之人']);
    expect(requests.single.method, 'POST');
    expect(bodyOf(requests.single), {
      'username': 'zjyzjy',
      'password': 'secret',
    });
  });

  test('login：成功但 token 为空按 malformed 处理', () async {
    final api = await apiWith({
      'login': {
        'token': '',
        'user': {'id': 1},
      },
    });

    await expectLater(
      api.login(username: 'a', password: 'b'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.malformed,
        ),
      ),
    );
  });

  test('register：昵称非空才提交，返回注册即登录', () async {
    final api = await apiWith({
      'register': {
        'token': 'tok-2',
        'user': {'id': 2, 'username': 'newbie', 'nickname': '新人'},
      },
    });

    final result = await api.register(
      username: 'newbie',
      password: '123456',
      email: 'a@b.com',
      code: '012345',
      nickname: '  新人  ',
    );

    expect(result.token, 'tok-2');
    expect(bodyOf(requests.single), {
      'username': 'newbie',
      'password': '123456',
      'email': 'a@b.com',
      'code': '012345',
      'nickname': '新人',
    });
  });

  test('send_code：purpose 与图形验证码参数', () async {
    final api = await apiWith({
      'send_code': {'expires_in': 300},
    });

    await api.sendCode(
      email: 'a@b.com',
      captchaToken: 'cap-tok',
      captchaCode: 'ab12',
      purpose: 'register',
    );

    expect(bodyOf(requests.single), {
      'email': 'a@b.com',
      'purpose': 'register',
      'captcha_token': 'cap-tok',
      'captcha_code': 'ab12',
    });
  });

  test('reset_password：email/code/new_password 三字段 POST', () async {
    final api = await apiWith({'reset_password': null});

    await api.resetPassword(
      email: ' a@b.com ',
      code: '012345',
      newPassword: 'newpass',
    );

    expect(requests.single.method, 'POST');
    expect(bodyOf(requests.single), {
      'email': 'a@b.com',
      'code': '012345',
      'new_password': 'newpass',
    });
  });

  test('email_verify_send：省略 email 时不提交 email 字段', () async {
    final api = await apiWith({
      'email_verify_send': {'ok': true, 'email': 'a@b.com', 'expires_in': 300},
    });

    await api.emailVerifySend(captchaToken: 'cap', captchaCode: 'xy');

    expect(bodyOf(requests.single), {
      'captcha_token': 'cap',
      'captcha_code': 'xy',
    });
  });

  test('email_verify：data 是 {user}，取出 User', () async {
    final api = await apiWith({
      'email_verify': {
        'user': {'id': 1, 'username': 'zjyzjy', 'email_verified': 1},
      },
    });

    final user = await api.emailVerify(email: 'a@b.com', code: '012345');

    expect(user.username, 'zjyzjy');
    expect(user.emailVerified, 1);
  });

  test('user_update：只提交显式字段', () async {
    final api = await apiWith({
      'user_update': {'id': 1, 'username': 'zjyzjy', 'nickname': '新昵称'},
    });

    final user = await api.updateUser(nickname: '新昵称');

    expect(user.nickname, '新昵称');
    expect(bodyOf(requests.single), {'nickname': '新昵称'});
  });

  test('user_avatar：multipart 返回 url', () async {
    final dir = await Directory.systemTemp.createTemp('fengling-api-avatar');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/a.png')
      ..writeAsBytesSync(utf8.encode('PNGDATA'));
    final api = await apiWith({
      'user_avatar': {'url': 'https://example.test/avatar.jpg'},
    });

    final url = await api.uploadAvatar(file);

    expect(url, 'https://example.test/avatar.jpg');
    expect(requests.single.method, 'POST');
  });

  test('user_password：old/new 两个字段', () async {
    final api = await apiWith({'user_password': null});

    await api.changePassword(oldPassword: 'old123', newPassword: 'new123');

    expect(bodyOf(requests.single), {
      'old_password': 'old123',
      'new_password': 'new123',
    });
  });

  test('logout：token 放 body（Authorization 头对该接口无效）', () async {
    final api = await apiWith({'logout': null});

    await api.logout('tok-9');

    expect(requests.single.method, 'POST');
    expect(bodyOf(requests.single), {'token': 'tok-9'});
  });

  test('captcha / notice / about 解析', () async {
    final api = await apiWith({
      'captcha': {'token': 'c1', 'image': 'data:image/png;base64,AAA'},
      'notice_get': {'content': '<b>公告</b>', 'mode': 'daily', 'enabled': 1},
      'about_config_get': {
        'qq_group': '1026766589',
        'qq_channel': 'https://pd.qq.com/x',
        'website': 'https://link3.cc/aevum',
        'banner_text': '风铃',
      },
    });

    final captcha = await api.captcha();
    final notice = await api.notice();
    final about = await api.aboutConfig();

    expect(captcha.token, 'c1');
    expect(captcha.image, contains('base64'));
    expect(notice.content, '<b>公告</b>');
    expect(notice.enabled, 1);
    expect(about.qqGroup, '1026766589');
    expect(about.website, 'https://link3.cc/aevum');
    expect(about.github, isEmpty);
  });
}
