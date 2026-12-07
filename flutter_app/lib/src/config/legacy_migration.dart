import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/theme_settings.dart';
import 'migration_bridge.dart';

/// 旧 Kotlin 客户端 `fengling_downloads` 的一次性迁移（M4-3）。
///
/// 旧记录是 Kotlin 自己维护的 `tasks` JSON，M3e 只在原生列表里只读拼进去显示；
/// 这里把它规范化成新结构的 `legacy_download_tasks`（字段与原生返回的 map 一致），
/// 原生 `DownloadBridge` 优先读这份新数据，旧文件保留但不再依赖。
///
/// 主题（`fengling_settings`）M2 是「每次启动补空 key」，这里并进同一个版本标记：
/// 迁移一次后不再读旧文件。旧 token 属于 M3b 的 `legacy_auth_migrated`，本迁移
/// **不碰**（重复迁移会把已登出的会话复活）。
class LegacyMigration {
  /// 迁移版本，只增不减。0/缺失 = 还没迁。
  static const version = 1;

  static const keyVersion = 'legacy_migration_version';
  static const keySummary = 'legacy_migration_summary';

  /// 规范化后的旧下载记录。原生按这个名字读取（`flutter.` 前缀由
  /// shared_preferences 自动加），两边必须一致。
  static const keyLegacyDownloads = 'legacy_download_tasks';

  /// 旧版文件名与 key。
  static const downloadsPrefs = 'fengling_downloads';
  static const downloadsKey = 'tasks';

  static const _downloadStatuses = {
    'pending',
    'running',
    'paused',
    'done',
    'failed',
  };

  /// 记录还在、文件没了时的展示文案；原生 `DownloadBridge` 用同一句。
  static const missingFileError = '文件已丢失';

  LegacyMigration._();

  /// 只在 `version` 落后时跑；任何异常都吞掉、不写版本标记，下次启动重试。
  /// 迁移期间不 await 远程请求，最慢就是一次 SharedPreferences 读。
  static Future<LegacyMigrationReport> run({
    required SharedPreferences prefs,
    required ThemeSettingsStore themeStore,
    required LegacyThemeSource themeSource,
    required LegacyDownloadsSource downloadsSource,
  }) async {
    if ((prefs.getInt(keyVersion) ?? 0) >= version) {
      return const LegacyMigrationReport(
        completed: true,
        themeCount: 0,
        downloadCount: 0,
        missingCount: 0,
      );
    }

    try {
      // 两个都先读到再写：通道完全不可用（都为 null）时不留半套数据，下次重试。
      final themeValues = await themeSource.read();
      final rawTasks = await downloadsSource.read();
      if (themeValues == null && rawTasks == null) {
        await prefs.setString(
          keySummary,
          'v$version 未完成：旧版偏好读不到，下次启动重试',
        );
        return const LegacyMigrationReport(
          completed: false,
          themeCount: 0,
          downloadCount: 0,
          missingCount: 0,
        );
      }

      final themeCount = await themeStore.importLegacyValues(themeValues);

      final tasks = await normalizeLegacyDownloads(rawTasks);
      final missing = tasks.where(_isMissing).length;
      if (rawTasks != null && rawTasks.trim().isNotEmpty) {
        await prefs.setString(keyLegacyDownloads, jsonEncode(tasks));
      }

      final downloads = rawTasks == null || rawTasks.trim().isEmpty
          ? '未发现旧版下载记录'
          : '下载记录 ${tasks.length} 条（$missing 条文件已丢失）';
      await prefs.setString(
        keySummary,
        'v$version 完成：$downloads；主题设置 $themeCount 项',
      );
      await prefs.setInt(keyVersion, version);
      return LegacyMigrationReport(
        completed: true,
        themeCount: themeCount,
        downloadCount: tasks.length,
        missingCount: missing,
      );
    } catch (error) {
      await prefs.setString(
        keySummary,
        'v$version 未完成：${error.runtimeType}，下次启动重试',
      );
      return const LegacyMigrationReport(
        completed: false,
        themeCount: 0,
        downloadCount: 0,
        missingCount: 0,
      );
    }
  }

  static bool _isMissing(Map<String, Object?> task) =>
      task['status'] == 'failed' && task['error'] == missingFileError;

  /// 旧 `DownloadTask` JSON -> 新结构；坏条目跳过，整块坏返回空表。
  ///
  /// 旧版的 PENDING/RUNNING 进程早已不在，迁移成 paused（与旧
  /// `DownloadManager.init` 的「上次没下完一律暂停」一致），不能假装还在下载。
  static Future<List<Map<String, Object?>>> normalizeLegacyDownloads(
    String? raw,
  ) async {
    if (raw == null || raw.trim().isEmpty) return const [];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (decoded is! List) return const [];

    final tasks = <Map<String, Object?>>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final id = _asInt(item['id']);
      final fileName = _asString(item['fileName']);
      if (id == null || id == 0 || fileName == null || fileName.isEmpty) {
        continue;
      }

      final state = (_asString(item['state']) ?? '').toLowerCase();
      var status = _downloadStatuses.contains(state) ? state : 'failed';
      if (status == 'pending' || status == 'running') status = 'paused';

      var filePath = _asString(item['filePath']) ?? '';
      var error = _asString(item['error']) ?? '';
      if (status == 'done') {
        final exists = filePath.isNotEmpty && await File(filePath).exists();
        if (!exists) {
          status = 'failed';
          error = missingFileError;
          filePath = '';
        }
      } else {
        filePath = '';
      }

      tasks.add({
        'id': id,
        'url': _asString(item['url']) ?? '',
        'fileName': fileName,
        'mimeType': _asString(item['mimeType']) ?? '',
        'totalBytes': _asInt(item['totalBytes']) ?? 0,
        'downloadedBytes': _asInt(item['downloadedBytes']) ?? 0,
        'status': status,
        'error': error,
        'filePath': filePath,
        'createdAt': _asInt(item['createdAt']) ?? 0,
        'legacy': true,
      });
    }
    return tasks;
  }
}

class LegacyMigrationReport {
  const LegacyMigrationReport({
    required this.completed,
    required this.themeCount,
    required this.downloadCount,
    required this.missingCount,
  });

  final bool completed;
  final int themeCount;
  final int downloadCount;
  final int missingCount;
}

/// 旧下载记录读取口：返回 `fengling_downloads` 里 `tasks` 的 JSON 原文。
abstract class LegacyDownloadsSource {
  Future<String?> read();
}

class MethodChannelLegacyDownloadsSource implements LegacyDownloadsSource {
  MethodChannelLegacyDownloadsSource({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(MethodChannelMigrationBridge.channelName);

  static const Duration timeout = Duration(seconds: 2);

  final MethodChannel _channel;

  @override
  Future<String?> read() async {
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>(
            MethodChannelMigrationBridge.methodName,
            {
              'prefs': LegacyMigration.downloadsPrefs,
              'keys': [LegacyMigration.downloadsKey],
            },
          )
          .timeout(timeout);
      final value = raw?[LegacyMigration.downloadsKey];
      if (value is String) return value;
      if (value == null) return null;
      return value.toString();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String? _asString(Object? value) {
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}
