import 'package:flutter/services.dart';

import '../storage/auth_store.dart';

/// 一次性迁移桥的接入点。
///
/// 旧 Kotlin 客户端的登录态在 `fengling_user` 这个 SharedPreferences 文件里；
/// Flutter 的 shared_preferences 用的是另一个文件并自动加 `flutter.` 前缀，读不到。
/// 原生侧（MainActivity）实现了 `native.legacyPrefs` 的 `readLegacyPrefs` 方法。
abstract class MigrationBridge {
  Future<Map<String, String>?> readLegacyUserPrefs();
}

class MethodChannelMigrationBridge implements MigrationBridge {
  MethodChannelMigrationBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'native.legacyPrefs';
  static const methodName = 'readLegacyPrefs';
  static const legacyPrefsName = 'fengling_user';

  final MethodChannel _channel;

  @override
  Future<Map<String, String>?> readLegacyUserPrefs() async {
    try {
      return await _channel.invokeMapMethod<String, String>(methodName, {
        'prefs': legacyPrefsName,
        'keys': AuthStore.legacyKeys,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// 启动时调用：Flutter 侧没有 token 且从未迁移过，才从旧版 prefs 搬。
class LegacyPrefsMigration {
  LegacyPrefsMigration._();

  static Future<bool> migrateIfNeeded({
    required AuthStore store,
    required MigrationBridge bridge,
  }) async {
    if (store.hasToken || store.legacyMigrated) return false;

    Map<String, String>? legacy;
    try {
      legacy = await bridge.readLegacyUserPrefs();
    } catch (_) {
      return false;
    }
    if (legacy == null) return false;

    // 旧版没留 token 也记一笔：不再每次启动都去读旧文件。
    if ((legacy[AuthStore.keyToken] ?? '').isEmpty) {
      await store.markLegacyMigrated();
      return false;
    }
    await store.importLegacy(legacy);
    await store.markLegacyMigrated();
    return true;
  }
}
