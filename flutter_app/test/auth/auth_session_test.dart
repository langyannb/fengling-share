import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/auth/auth_session.dart';
import 'package:fengling_share/src/models/auth.dart';
import 'package:fengling_share/src/models/user.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

User makeUser({String nickname = '浪颜', String email = ''}) => User(
  id: 1,
  username: 'zjyzjy',
  nickname: nickname,
  email: email,
  emailVerified: email.isEmpty ? 0 : 1,
  avatar: 'https://example.test/a.jpg',
  bio: '',
  role: 'user',
  isActive: 1,
  createdAt: '2026-08-01 17:49:04',
  tags: const ['最帅之人'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AuthStore> makeStore({
    String token = '',
    Map<String, Object?>? user,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (token.isNotEmpty) AuthStore.keyToken: token,
      if (user != null) AuthStore.keyUser: jsonEncode(user),
    });
    return AuthStore(await SharedPreferences.getInstance());
  }

  test('save 写入 token + user，重新建 store 也能读出来', () async {
    final store = await makeStore();
    final session = AuthSession(store);
    final user = makeUser();

    await session.save(AuthResult(token: 'tok-1', user: user));

    expect(session.status, AuthStatus.signedIn);
    expect(session.user?.username, 'zjyzjy');
    expect(store.token, 'tok-1');

    final reopened = AuthStore(await SharedPreferences.getInstance());
    expect(reopened.token, 'tok-1');
    expect(reopened.user?.nickname, '浪颜');
  });

  test('启动有 token：user_me 成功进入已登录并刷新本地缓存', () async {
    final store = await makeStore(token: 'tok');
    final session = AuthSession(store);
    final fresh = makeUser(nickname: '新昵称');

    await session.restore(() async => fresh);

    expect(session.status, AuthStatus.signedIn);
    expect(session.user?.nickname, '新昵称');
    expect(store.user?.nickname, '新昵称');
  });

  test('启动无 token：直接未登录，不调 user_me', () async {
    final store = await makeStore();
    final session = AuthSession(store);
    var called = false;

    await session.restore(() async {
      called = true;
      return makeUser();
    });

    expect(called, isFalse);
    expect(session.status, AuthStatus.signedOut);
    expect(session.message, isNull);
  });

  test('启动 401：清 token、未登录、提示登录已过期', () async {
    final store = await makeStore(token: 'tok', user: {'id': 1});
    final session = AuthSession(store);

    await session.restore(
      () async => throw const UnauthorizedException(message: '登录已失效'),
    );

    expect(session.status, AuthStatus.signedOut);
    expect(session.message, '登录已过期，请重新登录');
    expect(store.token, isEmpty);
  });

  test('启动网络失败但有缓存用户：先进首页，不踢下线', () async {
    final store = await makeStore(
      token: 'tok',
      user: {'id': 1, 'username': 'zjyzjy', 'nickname': '缓存昵称'},
    );
    final session = AuthSession(store);

    await session.restore(
      () async => throw const ApiException(
        kind: ApiErrorKind.transport,
        message: '网络异常',
      ),
    );

    expect(session.status, AuthStatus.signedIn);
    expect(session.user?.nickname, '缓存昵称');
  });

  test('启动网络失败且无缓存用户：回登录页并给出网络文案', () async {
    final store = await makeStore(token: 'tok');
    final session = AuthSession(store);

    await session.restore(
      () async => throw const ApiException(
        kind: ApiErrorKind.transport,
        message: '网络异常',
      ),
    );

    expect(session.status, AuthStatus.signedOut);
    expect(session.message, '网络异常');
  });

  test('updateUser 同步内存与磁盘', () async {
    final store = await makeStore(token: 'tok');
    final session = AuthSession(store);
    await session.save(AuthResult(token: 'tok', user: makeUser()));

    await session.updateUser(makeUser(nickname: '改过的昵称'));

    expect(session.user?.nickname, '改过的昵称');
    expect(store.user?.nickname, '改过的昵称');
  });

  test('handleUnauthorized 清会话与 token', () async {
    final store = await makeStore(token: 'tok');
    final session = AuthSession(store);
    await session.save(AuthResult(token: 'tok', user: makeUser()));

    session.handleUnauthorized();
    await pumpEventQueue();

    expect(session.status, AuthStatus.signedOut);
    expect(session.message, '登录已过期，请重新登录');
    expect(store.token, isEmpty);
  });

  test('换 base 清 token 后，迟到的 user_me 失败不再复活内存用户', () async {
    final store = await makeStore(
      token: 'tok',
      user: {'id': 1, 'username': 'zjyzjy', 'nickname': '缓存昵称'},
    );
    final session = AuthSession(store);

    await session.restore(() async {
      // 模拟后台 refresh 在 user_me 返回前换了 api_base 并清 token。
      await store.clear();
      throw const ApiException(kind: ApiErrorKind.transport, message: '网络异常');
    });

    expect(session.status, AuthStatus.signedOut);
    expect(session.user, isNull);
    expect(store.token, isEmpty);
  });

  test('换 base 清 token 后，迟到的 user_me 成功也不复活登录', () async {
    final store = await makeStore(token: 'tok', user: makeUser().toJson());
    final session = AuthSession(store);

    await session.restore(() async {
      await store.clear();
      return makeUser();
    });

    expect(session.status, AuthStatus.signedOut);
    expect(session.user, isNull);
  });

  test('handleServerChanged 清登录态并提示重新登录', () async {
    final store = await makeStore(token: 'tok');
    final session = AuthSession(store);
    await session.save(AuthResult(token: 'tok', user: makeUser()));

    session.handleServerChanged();
    await pumpEventQueue();

    expect(session.status, AuthStatus.signedOut);
    expect(session.message, '服务器地址已更新，请重新登录');
    expect(store.token, isEmpty);
  });
}
