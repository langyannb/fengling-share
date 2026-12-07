import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config/server_config.dart';
import '../models/auth.dart';
import '../models/user.dart';
import '../network/api_exception.dart';
import '../storage/auth_store.dart';

enum AuthStatus { checking, signedOut, signedIn }

/// 登录态的唯一可变来源。
///
/// - 启动时 [restore] 用 token 调 `user_me` 校验；
/// - 登录/注册成功后 [save]；
/// - 改资料后 [updateUser]；
/// - 401 由 [ApiClient] 回调 [handleUnauthorized]（token 已被 API 层清掉）；
/// - 主动退出 [signOut]。
class AuthSession extends ChangeNotifier {
  AuthSession(this.store) : _user = store.user;

  final AuthStore store;

  AuthStatus _status = AuthStatus.checking;
  User? _user;
  String? _message;

  AuthStatus get status => _status;

  User? get user => _user;

  /// 退出/过期时登录页顶部显示的原因；正常退出为 null。
  String? get message => _message;

  String get token => store.token;

  bool get isSignedIn => _status == AuthStatus.signedIn && _user != null;

  /// 启动校验：无 token 直接未登录；有 token 用 [fetchMe] 校验。
  ///
  /// 网络失败但有本地缓存用户时先进首页（离线可用），只有 401 才清登录态。
  Future<void> restore(Future<User> Function() fetchMe) async {
    if (!store.hasToken) {
      _user = null;
      _status = AuthStatus.signedOut;
      // 后台换过 api_base 时 refresh 已清 token，这里补上提示。
      _message = ServerConfig.takeNotice();
      notifyListeners();
      return;
    }

    _status = AuthStatus.checking;
    notifyListeners();
    try {
      final me = await fetchMe();
      // 等 user_me 期间后台可能换了 api_base 并清了 token；成功响应也不能复活旧登录。
      if (!store.hasToken) {
        _user = null;
        _status = AuthStatus.signedOut;
        final notice = ServerConfig.takeNotice();
        _message ??= notice ?? '登录已失效，请重新登录';
        notifyListeners();
        return;
      }
      await _persistUser(me);
      _user = me;
      _status = AuthStatus.signedIn;
      _message = null;
    } on UnauthorizedException {
      await store.clear();
      _user = null;
      _status = AuthStatus.signedOut;
      _message = '登录已过期，请重新登录';
    } catch (error) {
      // 没有 token 说明登录态已被并发的换 base/401 清掉，不能再用内存用户回登录。
      if (!store.hasToken) {
        _user = null;
        _status = AuthStatus.signedOut;
        final notice = ServerConfig.takeNotice();
        _message ??=
            notice ?? (error is ApiException ? error.message : '无法连接服务器，请稍后重试');
        notifyListeners();
        return;
      }
      final cached = store.user ?? _user;
      if (cached != null) {
        _user = cached;
        _status = AuthStatus.signedIn;
        _message = null;
      } else {
        _user = null;
        _status = AuthStatus.signedOut;
        _message = error is ApiException ? error.message : '无法连接服务器，请稍后重试';
      }
    }
    notifyListeners();
  }

  Future<void> save(AuthResult result) async {
    await store.saveToken(result.token);
    await _persistUser(result.user);
    _user = result.user;
    _status = AuthStatus.signedIn;
    _message = null;
    notifyListeners();
  }

  Future<void> updateUser(User user) async {
    _user = user;
    await _persistUser(user);
    notifyListeners();
  }

  Future<void> signOut() async {
    await store.clear();
    _user = null;
    _status = AuthStatus.signedOut;
    _message = null;
    notifyListeners();
  }

  /// 401：API 层已清 token，这里只同步内存状态并让 UI 回登录页。
  void handleUnauthorized() {
    unawaited(store.clear());
    _user = null;
    _status = AuthStatus.signedOut;
    _message = '登录已过期，请重新登录';
    notifyListeners();
  }

  /// 远端把 api_base 换了：旧 token 属于旧服务器，必须清掉重登。
  void handleServerChanged() {
    unawaited(store.clear());
    _user = null;
    _status = AuthStatus.signedOut;
    _message = '服务器地址已更新，请重新登录';
    notifyListeners();
  }

  Future<void> _persistUser(User user) =>
      store.saveUserJson(jsonEncode(user.toJson()));
}
