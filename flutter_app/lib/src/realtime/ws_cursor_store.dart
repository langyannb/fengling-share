import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/migration_bridge.dart';
import '../network/json_convert.dart';

/// 断线补漏用的游标：`pm_id`/`group_id` = 已经处理（收到或补拉）过的最大消息 id。
///
/// 语义照搬旧版 `StreamCursor`：游标只增不减；0 = 「从现在开始」，绝不重放历史；
/// 换账号整体归零（否则会把别人账号的消息 id 当基线）。key 加了 `ws_` 前缀。
class RealtimeCursorStore {
  RealtimeCursorStore(this._prefs);

  static const keyPmId = 'ws_pm_id';
  static const keyGroupId = 'ws_group_id';
  static const keyOwner = 'ws_cursor_owner';
  static const keyLegacyMigrated = 'ws_cursor_legacy_migrated';

  /// 旧 Kotlin 版 `StreamCursor` 的 key（在 `fls_stream_cursor` 这个别的文件里）。
  static const legacyPmId = 'sse_last_pm_id';
  static const legacyGroupId = 'sse_last_group_id';
  static const legacyOwner = 'sse_owner_uid';

  final SharedPreferences _prefs;

  int get pmId => _prefs.getInt(keyPmId) ?? 0;
  int get groupId => _prefs.getInt(keyGroupId) ?? 0;
  int get owner => _prefs.getInt(keyOwner) ?? 0;

  /// 换账号时归零；首次调用只记下 owner。
  Future<void> ensureOwner(int userId) async {
    if (owner == userId) return;
    await _prefs.setInt(keyOwner, userId);
    await _zero();
  }

  Future<void> markPm(int id) async {
    if (id <= 0 || id <= pmId) return;
    await _prefs.setInt(keyPmId, id);
  }

  Future<void> markGroup(int id) async {
    if (id <= 0 || id <= groupId) return;
    await _prefs.setInt(keyGroupId, id);
  }

  /// 采用服务端 hello 的基线：只填还是 0 的那一维。
  /// （传 `pm_id=0` 时服务端 hello 给的是 `MAX(id)`，语义正是「从现在开始」。）
  Future<void> adoptBaseline({required int pmId, required int groupId}) async {
    if (this.pmId <= 0 && pmId > 0) await _prefs.setInt(keyPmId, pmId);
    if (this.groupId <= 0 && groupId > 0) {
      await _prefs.setInt(keyGroupId, groupId);
    }
  }

  Future<void> reset() => _zero();

  Future<void> _zero() async {
    await _prefs.setInt(keyPmId, 0);
    await _prefs.setInt(keyGroupId, 0);
  }

  /// 一次性从旧 Kotlin 版迁移游标。Flutter 的 shared_preferences 与旧文件不是同一个，
  /// 只能经 `native.legacyPrefs` 通道读（原生实现留到 M4，缺失时返回 false 下次再试）。
  ///
  /// 已经有新游标、或已经迁移过、或旧游标属于另一个账号，都不迁移。
  Future<bool> migrateLegacy(
    LegacyCursorSource source, {
    required int userId,
  }) async {
    if (_prefs.getBool(keyLegacyMigrated) ?? false) return false;
    if (pmId > 0 || groupId > 0) {
      await _prefs.setBool(keyLegacyMigrated, true);
      return false;
    }
    final legacy = await source.read();
    if (legacy == null) return false;

    final legacyOwnerId = JsonConvert.intOr(legacy[legacyOwner]);
    if (legacyOwnerId > 0 && userId > 0 && legacyOwnerId != userId) {
      await _prefs.setBool(keyLegacyMigrated, true);
      return false;
    }
    final pm = JsonConvert.intOr(legacy[legacyPmId]);
    final group = JsonConvert.intOr(legacy[legacyGroupId]);
    if (pm > 0) await _prefs.setInt(keyPmId, pm);
    if (group > 0) await _prefs.setInt(keyGroupId, group);
    await _prefs.setBool(keyLegacyMigrated, true);
    return pm > 0 || group > 0;
  }
}

/// 旧客户端的偏好文件读取口；原生侧实现同 `MigrationBridge` 的 `native.legacyPrefs`。
abstract class LegacyCursorSource {
  Future<Map<String, Object?>?> read();
}

class MethodChannelLegacyCursorSource implements LegacyCursorSource {
  MethodChannelLegacyCursorSource({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel(MethodChannelMigrationBridge.channelName);

  /// 旧 Kotlin 版 `StreamCursor` 的 preferences 文件名。
  static const prefsName = 'fls_stream_cursor';

  final MethodChannel _channel;

  @override
  Future<Map<String, Object?>?> read() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        MethodChannelMigrationBridge.methodName,
        {
          'prefs': prefsName,
          'keys': const [
            RealtimeCursorStore.legacyPmId,
            RealtimeCursorStore.legacyGroupId,
            RealtimeCursorStore.legacyOwner,
          ],
        },
      );
      if (raw == null) return null;
      return {
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      };
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
