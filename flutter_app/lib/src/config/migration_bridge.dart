import 'package:flutter/services.dart';

import '../storage/auth_store.dart';

/// 一次性迁移桥的接入点。
///
/// 旧 Kotlin 客户端的登录态在 `fengling_user` 这个 SharedPreferences 文件里；
/// Flutter 的 shared_preferences 用的是另一个文件并自动加 `flutter.` 前缀，读不到。
/// 原生侧需要在 M4 实现 `native.legacyPrefs` 通道的 `readLegacyPrefs` 方法：
///
/// ```kotlin
/// MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "native.legacyPrefs")
///     .setMethodCallHandler { call, result ->
///         // call.argument<String>("prefs") == "fengling_user"
///         // call.argument<List<String>>("keys") == AuthStore.legacyKeys
///         // 读 getSharedPreferences(prefs).all，只回传 keys 里非空的值
///     }
/// ```
///
/// 现在只落地接口和调用点，原生方法缺失时 [readLegacyUserPrefs] 返回 null。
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
      return await _channel.invokeMapMethod<String, String>(
        methodName,
        {
          'prefs': legacyPrefsName,
          'keys': AuthStore.legacyKeys,
        },
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// 启动时调用：Flutter 侧没有 token 才迁移，已有登录态绝不覆盖。
class LegacyPrefsMigration {
  LegacyPrefsMigration._();

  static Future<bool> migrateIfNeeded({
    required AuthStore store,
    required MigrationBridge bridge,
  }) async {
    if (store.hasToken) return false;

    Map<String, String>? legacy;
    try {
      legacy = await bridge.readLegacyUserPrefs();
    } catch (_) {
      return false;
    }
    if (legacy == null || (legacy[AuthStore.keyToken] ?? '').isEmpty) {
      return false;
    }
    await store.importLegacy(legacy);
    return true;
  }
}
