import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'config/migration_bridge.dart';
import 'config/server_config.dart';
import 'realtime/ws_cursor_store.dart';
import 'storage/auth_store.dart';

/// 启动期初始化：配置（缓存/内置默认）-> 旧登录态迁移 -> 实时游标迁移 -> 后台刷新配置。
/// 不 await 远程刷新，离线时不会卡首帧。
///
/// 返回 [SharedPreferences]，供 `main.dart` 覆盖 `sharedPreferencesProvider`。
Future<SharedPreferences> bootstrap() async {
  await ServerConfig.init();

  final prefs = await SharedPreferences.getInstance();
  final store = AuthStore(prefs);
  await LegacyPrefsMigration.migrateIfNeeded(
    store: store,
    bridge: MethodChannelMigrationBridge(),
  );

  // 游标跟着账号走：换账号归零；新 key 还没有值时一次性搬旧版的 sse_last_*。
  final cursors = RealtimeCursorStore(prefs);
  await cursors.ensureOwner(store.userId);
  await cursors.migrateLegacy(
    MethodChannelLegacyCursorSource(),
    userId: store.userId,
  );

  unawaited(ServerConfig.refresh());
  return prefs;
}
