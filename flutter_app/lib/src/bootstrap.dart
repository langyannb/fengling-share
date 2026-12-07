import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'config/legacy_migration.dart';
import 'config/migration_bridge.dart';
import 'config/server_config.dart';
import 'realtime/native_bridge.dart';
import 'realtime/ws_cursor_store.dart';
import 'storage/auth_store.dart';
import 'theme/glass.dart';
import 'theme/system_color.dart';
import 'theme/theme_settings.dart';
import 'theme/theme_state.dart';

/// 启动期一次拿到的主题相关结果，`main.dart` 直接交给 ThemeController。
class BootstrapResult {
  const BootstrapResult({
    required this.prefs,
    required this.theme,
    required this.glassCapability,
    this.systemColors,
    this.nativeTransport = false,
  });

  final SharedPreferences prefs;
  final ThemeState theme;
  final GlassCapability glassCapability;
  final SystemColors? systemColors;

  /// 原生实时层（M4-1）是否可用；决定 `realtimeConnectionProvider` 走桥还是 Dart 直连。
  final bool nativeTransport;
}

/// 启动期初始化：配置（缓存/内置默认）-> 旧登录态迁移 -> 实时游标迁移 ->
/// 旧主题设置迁移 -> 系统取色 / 玻璃能力探测。不 await 远程刷新，离线不卡首帧。
Future<BootstrapResult> bootstrap() async {
  final prefs = await SharedPreferences.getInstance();
  await ServerConfig.init(prefs: prefs);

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

  final themeStore = ThemeSettingsStore(prefs);
  // M4-3：主题（M2 原本每次启动都读旧文件）与旧下载记录一起，按版本只迁一次。
  // 失败只写摘要、不写版本标记，下次启动重试；绝不阻塞首帧。
  await LegacyMigration.run(
    prefs: prefs,
    themeStore: themeStore,
    themeSource: MethodChannelThemeSource(),
    downloadsSource: MethodChannelLegacyDownloadsSource(),
  );

  // 两者都失败即降级，不会阻塞首帧超过超时。
  final systemColors = await MethodChannelSystemColorSource().read();
  final glassCapability = await probeGlassCapability();
  // 原生层不在（桌面 / 单测 / 未编译桥）会立刻抛 MissingPluginException，最多等 1 秒。
  final nativeTransport = await PlatformNativeBridge.probe();

  // 缓存新鲜（24h 内）就不拉远端；否则后台拉，失败保留缓存/默认，不卡首帧。
  if (!ServerConfig.isFresh) {
    unawaited(ServerConfig.refresh(store: store));
  }
  return BootstrapResult(
    prefs: prefs,
    theme: themeStore.load(),
    glassCapability: glassCapability,
    systemColors: systemColors,
    nativeTransport: nativeTransport,
  );
}
