import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/config/legacy_migration.dart';
import 'package:fengling_share/src/theme/theme_settings.dart';

class _FakeThemeSource implements LegacyThemeSource {
  _FakeThemeSource(this.values, {this.throwError = false});

  final Map<String, Object?>? values;
  final bool throwError;
  int calls = 0;

  @override
  Future<Map<String, Object?>?> read() async {
    calls++;
    if (throwError) throw StateError('channel down');
    return values;
  }
}

class _FakeDownloadsSource implements LegacyDownloadsSource {
  _FakeDownloadsSource(this.raw);

  final String? raw;
  int calls = 0;

  @override
  Future<String?> read() async {
    calls++;
    return raw;
  }
}

Future<SharedPreferences> _prefs(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  return SharedPreferences.getInstance();
}

Map<String, Object?> _task({
  required int id,
  required String fileName,
  required String state,
  String filePath = '',
}) => {
  'id': id,
  'url': 'http://example.com/$fileName',
  'fileName': fileName,
  'mimeType': 'application/vnd.android.package-archive',
  'pageTitle': '某个页面',
  'totalBytes': 100,
  'downloadedBytes': 100,
  'state': state,
  'error': '',
  'filePath': filePath,
  'createdAt': 1700000000000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('m4_migration_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('主题与下载记录一起迁移一次，状态/文件丢失映射正确', () async {
    final existing = File('${temp.path}/ok.apk')..writeAsStringSync('apk');
    final raw = jsonEncode([
      _task(id: 1, fileName: 'ok.apk', state: 'DONE', filePath: existing.path),
      _task(id: 2, fileName: 'gone.apk', state: 'DONE', filePath: '${temp.path}/gone.apk'),
      _task(id: 3, fileName: 'half.apk', state: 'RUNNING'),
      _task(id: 4, fileName: 'stop.apk', state: 'PAUSED'),
    ]);

    final prefs = await _prefs(<String, Object>{});
    final store = ThemeSettingsStore(prefs);
    final themeSource = _FakeThemeSource({
      'theme_mode': 'dark',
      'theme_color': 'orange',
      'enable_blur': false,
      'custom_color': 0xFF112233,
    });
    final downloads = _FakeDownloadsSource(raw);

    final report = await LegacyMigration.run(
      prefs: prefs,
      themeStore: store,
      themeSource: themeSource,
      downloadsSource: downloads,
    );

    expect(report.completed, isTrue);
    expect(report.themeCount, 4);
    expect(report.downloadCount, 4);
    expect(report.missingCount, 1);
    expect(prefs.getInt(LegacyMigration.keyVersion), 1);
    expect(themeSource.calls, 1, reason: '主题只读一次通道');
    expect(downloads.calls, 1);

    final state = store.load();
    expect(state.mode.name, 'dark');
    expect(state.color.storageName, 'orange');
    expect(state.enableBlur, isFalse);

    final migrated =
        (jsonDecode(prefs.getString(LegacyMigration.keyLegacyDownloads)!) as List)
            .cast<Map<String, Object?>>();
    expect(migrated.map((task) => task['id']), [1, 2, 3, 4]);

    final ok = migrated[0];
    expect(ok['status'], 'done');
    expect(ok['filePath'], existing.path);
    expect(ok['legacy'], isTrue);

    final gone = migrated[1];
    expect(gone['status'], 'failed');
    expect(gone['error'], '文件已丢失');
    expect(gone['filePath'], '');

    expect(migrated[2]['status'], 'paused', reason: 'RUNNING 不能假装还在下载');
    expect(migrated[2]['filePath'], '');
    expect(migrated[3]['status'], 'paused');
    expect(prefs.getString(LegacyMigration.keySummary), contains('1 条文件已丢失'));
  });

  test('版本标记已写时完全跳过，不再读旧通道', () async {
    final prefs = await _prefs(<String, Object>{
      LegacyMigration.keyVersion: 1,
      LegacyMigration.keySummary: 'v1 完成：下载记录 0 条（0 条文件已丢失）；主题设置 0 项',
    });
    final themeSource = _FakeThemeSource({'theme_mode': 'dark'});
    final downloads = _FakeDownloadsSource('[]');

    final report = await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      themeSource: themeSource,
      downloadsSource: downloads,
    );

    expect(report.completed, isTrue);
    expect(themeSource.calls, 0);
    expect(downloads.calls, 0);
    expect(prefs.getInt(LegacyMigration.keyVersion), 1);
  });

  test('旧文件没有数据：不报错、不写下载 key、仍写版本标记', () async {
    final prefs = await _prefs(<String, Object>{});
    final report = await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      // 空 map = 通道可用但没有旧 key；null = 通道不可用。
      themeSource: _FakeThemeSource(const {}),
      downloadsSource: _FakeDownloadsSource(null),
    );

    expect(report.completed, isTrue);
    expect(prefs.getInt(LegacyMigration.keyVersion), 1);
    expect(prefs.getString(LegacyMigration.keyLegacyDownloads), isNull);
  });

  test('旧通道完全读不到时不算完成，下次启动重试', () async {
    final prefs = await _prefs(<String, Object>{});
    final first = await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      themeSource: _FakeThemeSource(null),
      downloadsSource: _FakeDownloadsSource(null),
    );

    expect(first.completed, isFalse);
    expect(prefs.getInt(LegacyMigration.keyVersion), isNull);
    expect(
      prefs.getString(LegacyMigration.keySummary),
      contains('下次启动重试'),
    );
  });

  test('坏 JSON / 类型不匹配：跳过坏条目，不抛异常', () async {
    final tasks = jsonEncode([
      'not-a-task',
      {'id': '5', 'fileName': 'str-id.apk', 'state': 123, 'totalBytes': '100'},
      {'id': 6, 'fileName': '', 'state': 'DONE'},
      {'id': 7, 'state': 'DONE'},
    ]);

    final migrated = await LegacyMigration.normalizeLegacyDownloads(tasks);
    expect(migrated, hasLength(1));
    expect(migrated.single['id'], 5);
    expect(migrated.single['status'], 'failed', reason: '未知状态按失败处理');
    expect(migrated.single['totalBytes'], 100);

    expect(await LegacyMigration.normalizeLegacyDownloads('{oops'), isEmpty);
    expect(await LegacyMigration.normalizeLegacyDownloads('{"a":1}'), isEmpty);
    expect(await LegacyMigration.normalizeLegacyDownloads(''), isEmpty);
  });

  test('迁移失败不写版本标记，下次启动重试并能成功', () async {
    final prefs = await _prefs(<String, Object>{});
    final broken = await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      themeSource: _FakeThemeSource(null, throwError: true),
      downloadsSource: _FakeDownloadsSource('[]'),
    );

    expect(broken.completed, isFalse);
    expect(prefs.getInt(LegacyMigration.keyVersion), isNull);
    expect(
      prefs.getString(LegacyMigration.keySummary),
      contains('下次启动重试'),
    );

    final retried = await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      themeSource: _FakeThemeSource({'theme_mode': 'light'}),
      downloadsSource: _FakeDownloadsSource('[]'),
    );
    expect(retried.completed, isTrue);
    expect(prefs.getInt(LegacyMigration.keyVersion), 1);
    expect(ThemeSettingsStore(prefs).load().mode.name, 'light');
  });

  test('重跑不会覆盖用户已经改过的主题值', () async {
    final prefs = await _prefs(<String, Object>{
      ThemeSettingsStore.keyMode: 'light',
      ThemeSettingsStore.keyColor: 'green',
    });
    await LegacyMigration.run(
      prefs: prefs,
      themeStore: ThemeSettingsStore(prefs),
      themeSource: _FakeThemeSource({
        'theme_mode': 'dark',
        'theme_color': 'red',
        'enable_blur': false,
      }),
      downloadsSource: _FakeDownloadsSource(null),
    );

    final state = ThemeSettingsStore(prefs).load();
    expect(state.mode.name, 'light');
    expect(state.color.storageName, 'green');
    expect(state.enableBlur, isFalse, reason: '空 key 仍补旧值');
  });
}
