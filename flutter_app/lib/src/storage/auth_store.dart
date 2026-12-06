import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../network/json_convert.dart';

/// 登录态 + 旧客户端偏好存储。
///
/// key 与旧 Kotlin 版 `UserStore` 完全一致（`fengling_user` 里的
/// `token`/`user`/`recent_accounts`/`account_vault`），但 Flutter 的
/// shared_preferences 会自动加 `flutter.` 前缀并落在另一个文件，所以启动时还要
/// [LegacyPrefsMigration] 把旧文件里的值搬过来。
class AuthStore {
  AuthStore(this._prefs);

  static const keyToken = 'token';
  static const keyUser = 'user';
  static const keyRecentAccounts = 'recent_accounts';
  static const keyAccountVault = 'account_vault';

  /// 与旧版同名，迁移桥按这组 key 拉值。
  static const legacyKeys = [
    keyToken,
    keyUser,
    keyRecentAccounts,
    keyAccountVault,
  ];

  final SharedPreferences _prefs;

  String get token => _prefs.getString(keyToken) ?? '';

  String get userJson => _prefs.getString(keyUser) ?? '';

  bool get hasToken => token.isNotEmpty;

  /// 当前登录用户 id（`user` JSON 里的 `id`）；未登录 / 解析失败为 0。
  /// 实时通道用它判断游标是否属于同一个账号。
  int get userId {
    final raw = userJson;
    if (raw.isEmpty) return 0;
    try {
      return JsonConvert.intOr(JsonConvert.asMap(jsonDecode(raw))?['id']);
    } on FormatException {
      return 0;
    }
  }

  Future<void> saveToken(String token) => _prefs.setString(keyToken, token);

  Future<void> saveUserJson(String json) => _prefs.setString(keyUser, json);

  Future<void> clear() async {
    await _prefs.remove(keyToken);
    await _prefs.remove(keyUser);
  }

  /// 写入旧版值，不覆盖 Flutter 侧已有的 key。
  Future<void> importLegacy(Map<String, String> values) async {
    for (final key in legacyKeys) {
      final value = values[key];
      if (value == null || value.isEmpty) continue;
      if ((_prefs.getString(key) ?? '').isNotEmpty) continue;
      await _prefs.setString(key, value);
    }
  }
}
