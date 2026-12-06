import 'dart:io';

import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/auth.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/contributor.dart';
import '../models/link_target.dart';
import '../models/parsers.dart';
import '../models/user.dart';
import '../models/version_info.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';

/// 本批（M1/M3）用到的接口。后续 action 按同样三行式加，不预先写 135 个。
class FenglingApi {
  const FenglingApi(this._client);

  final ApiClient _client;

  Future<List<Category>> categories() =>
      _client.list('categories', parseCategory);

  Future<List<AppItem>> apps({Map<String, Object?>? params}) =>
      _client.list('apps', parseAppItem, params: params);

  Future<List<Banner>> banners() => _client.list('banners', parseBanner);

  Future<List<Contributor>> contributors() =>
      _client.list('contributors', parseContributor);

  Future<VersionInfo> version() => _client.object('version', parseVersionInfo);

  Future<User> me() => _client.object('user_me', parseUser);

  /// 详情：`data` 是对象（不是数组），见 openapi paths/base.yaml app_detail。
  Future<AppDetail> appDetail(int id) =>
      _client.object('app_detail', parseAppDetail, params: {'id': id});

  /// 记录点击并换回真实地址 + 提取码；`data` 是 `{url,password}`。
  Future<LinkTarget> linkClick(int id) =>
      _client.object('link_click', parseLinkTarget, params: {'id': id});

  /// “反馈和谐”匿名提交，成功 `data = null`。
  Future<void> harmReport({
    required String content,
    int appId = 0,
    String appName = '',
    String contact = '',
  }) => _client.none(
    'harm_report',
    params: {
      'content': content,
      'app_id': appId,
      if (appName.isNotEmpty) 'app_name': appName,
      if (contact.isNotEmpty) 'contact': contact,
    },
  );

  // ---------------- 认证账号（M3b） ----------------

  /// 账号/邮箱 + 密码登录。
  Future<AuthResult> login({
    required String username,
    required String password,
  }) async {
    final result = await _client.object(
      'login',
      parseAuthResult,
      params: {'username': username, 'password': password},
    );
    if (result.token.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '登录响应缺少 token',
      );
    }
    return result;
  }

  /// 图形验证码；image 为 `data:image/png;base64,...`。
  Future<Captcha> captcha() => _client.object('captcha', parseCaptcha);

  /// 发送邮箱验证码（注册 / 找回密码），必须带图形验证码。
  Future<void> sendCode({
    required String email,
    required String captchaToken,
    required String captchaCode,
    String purpose = 'register',
  }) => _client.none(
    'send_code',
    params: {
      'email': email,
      'purpose': purpose,
      'captcha_token': captchaToken,
      'captcha_code': captchaCode,
    },
  );

  /// 邮箱验证码注册（注册即登录）。
  Future<AuthResult> register({
    required String username,
    required String password,
    required String email,
    required String code,
    String nickname = '',
  }) async {
    final result = await _client.object(
      'register',
      parseAuthResult,
      params: {
        'username': username,
        'password': password,
        'email': email,
        'code': code,
        if (nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
      },
    );
    if (result.token.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '注册响应缺少 token',
      );
    }
    return result;
  }

  /// 给当前账号发送邮箱验证码（登录态）。
  Future<void> emailVerifySend({
    required String captchaToken,
    required String captchaCode,
    String email = '',
  }) => _client.none(
    'email_verify_send',
    params: {
      if (email.trim().isNotEmpty) 'email': email.trim(),
      'captcha_token': captchaToken,
      'captcha_code': captchaCode,
    },
  );

  /// 提交邮箱验证码，绑定/验证邮箱。
  Future<User> emailVerify({required String email, required String code}) =>
      _client.object(
        'email_verify',
        parseWrappedUser,
        params: {'email': email, 'code': code},
      );

  /// 只更新显式提交的字段；返回更新后的 User。
  Future<User> updateUser({String? nickname, String? bio, String? avatar}) =>
      _client.object(
        'user_update',
        parseUser,
        params: _updateParams(nickname: nickname, bio: bio, avatar: avatar),
      );

  /// 上传头像（multipart，字段名 `file`）；返回新头像 URL。
  Future<String> uploadAvatar(File file) async {
    final data = await _client.upload('user_avatar', file: file);
    final map = data is Map ? data : const <String, Object?>{};
    final url = map['url']?.toString() ?? '';
    if (url.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformed,
        message: '头像上传响应缺少 url',
      );
    }
    return url;
  }

  /// 修改密码（校验原密码）；成功 data 为 null。
  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) => _client.none(
    'user_password',
    params: {'old_password': oldPassword, 'new_password': newPassword},
  );

  /// 退出登录。契约要求 token 放 body/query，Authorization 头对这个接口无效。
  Future<void> logout(String token) =>
      _client.none('logout', params: {'token': token});
  Future<NoticeConfig> notice() =>
      _client.object('notice_get', parseNoticeConfig);

  Future<AboutConfig> aboutConfig() =>
      _client.object('about_config_get', parseAboutConfig);
  Map<String, Object?> _updateParams({
    String? nickname,
    String? bio,
    String? avatar,
  }) {
    final params = <String, Object?>{};
    if (nickname != null) params['nickname'] = nickname;
    if (bio != null) params['bio'] = bio;
    if (avatar != null) params['avatar'] = avatar;
    return params;
  }
}
