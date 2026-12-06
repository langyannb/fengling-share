import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/parsers.dart';
import '../models/user.dart';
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

  /// 迁移只做一次：用户退出登录后，旧版 fengling_user 里的 token 还在，
  /// 没有这个标记的话下次启动会再迁进来，退出登录等于失效。
  static const keyLegacyMigrated = 'legacy_auth_migrated';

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

  bool get legacyMigrated => _prefs.getBool(keyLegacyMigrated) ?? false;

  /// 本地缓存的用户；JSON 损坏或缺失时为 null（不抛异常，下次 user_me 会补）。
  User? get user {
    final raw = userJson;
    if (raw.isEmpty) return null;
    try {
      final map = JsonConvert.asMap(jsonDecode(raw));
      return map == null ? null : parseUser(map);
    } catch (_) {
      return null;
    }
  }

  /// 当前登录用户 id（`user` JSON 里的 `id`）；未登录 / 解析失败为 0。
  /// 实时通道用它判断游标是否属于同一个账号。
  int get userId => user?.id ?? 0;

  Future<void> saveToken(String token) => _prefs.setString(keyToken, token);

  Future<void> saveUserJson(String json) => _prefs.setString(keyUser, json);

  Future<void> clear() async {
    await _prefs.remove(keyToken);
    await _prefs.remove(keyUser);
  }

  Future<void> markLegacyMigrated() => _prefs.setBool(keyLegacyMigrated, true);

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
