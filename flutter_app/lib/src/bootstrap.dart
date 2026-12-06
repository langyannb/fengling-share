import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'config/migration_bridge.dart';
import 'config/server_config.dart';
import 'storage/auth_store.dart';

/// 启动期初始化：配置（缓存/内置默认）-> 旧登录态迁移 -> 后台刷新远程配置。
/// 不 await 远程刷新，离线时不会卡首帧。
Future<void> bootstrap() async {
  await ServerConfig.init();

  final prefs = await SharedPreferences.getInstance();
  await LegacyPrefsMigration.migrateIfNeeded(
    store: AuthStore(prefs),
    bridge: MethodChannelMigrationBridge(),
  );

  unawaited(ServerConfig.refresh());
}
