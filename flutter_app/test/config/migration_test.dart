import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/config/migration_bridge.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MethodChannelMigrationBridge.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => messenger.setMockMethodCallHandler(channel, null));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<AuthStore> emptyStore() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    return AuthStore(await SharedPreferences.getInstance());
  }

  test('Flutter 侧无 token 时，从旧 fengling_user 迁移四个 key', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, MethodChannelMigrationBridge.methodName);
      expect(call.arguments['prefs'], 'fengling_user');
      expect(call.arguments['keys'], AuthStore.legacyKeys);
      return <String, String>{
        'token': 'legacy-token',
        'user': '{"id":1}',
        'recent_accounts': 'alice\nbob',
        'account_vault': '{}',
      };
    });

    final store = await emptyStore();
    final migrated = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: MethodChannelMigrationBridge(),
    );

    expect(migrated, isTrue);
    expect(store.token, 'legacy-token');
    expect(store.userJson, '{"id":1}');
    expect(store.legacyMigrated, isTrue);
  });

  test('已有 token 时不迁移、不覆盖', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, String>{'token': 'legacy-token'};
    });
    SharedPreferences.setMockInitialValues({
      AuthStore.keyToken: 'flutter-token',
    });
    final store = AuthStore(await SharedPreferences.getInstance());

    final migrated = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: MethodChannelMigrationBridge(),
    );

    expect(migrated, isFalse);
    expect(store.token, 'flutter-token');
  });

  test('原生通道未实现（MissingPluginException）时安静跳过', () async {
    final store = await emptyStore();

    final migrated = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: MethodChannelMigrationBridge(),
    );

    expect(migrated, isFalse);
    expect(store.token, isEmpty);
  });

  test('旧文件没有 token（缺 key）时记已迁移，不反复读', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return <String, String>{'user': '{"id":1}'};
    });

    final store = await emptyStore();
    final bridge = MethodChannelMigrationBridge();
    final first = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: bridge,
    );
    final second = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: bridge,
    );

    expect(first, isFalse);
    expect(second, isFalse);
    expect(store.legacyMigrated, isTrue);
    expect(store.token, isEmpty);
    expect(calls, 1, reason: '第二次启动不该再调原生通道');
  });

  test('旧 user JSON 损坏：token 照迁，解析返回 null 不崩溃', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, String>{'token': 'legacy-token', 'user': '{not-json'};
    });

    final store = await emptyStore();
    final migrated = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: MethodChannelMigrationBridge(),
    );

    expect(migrated, isTrue);
    expect(store.token, 'legacy-token');
    expect(store.user, isNull);
    expect(store.userId, 0);
  });

  test('迁移后退出登录，下次启动不会再把旧 token 迁回来', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, String>{'token': 'legacy-token', 'user': '{"id":1}'};
    });

    final store = await emptyStore();
    final bridge = MethodChannelMigrationBridge();
    expect(
      await LegacyPrefsMigration.migrateIfNeeded(store: store, bridge: bridge),
      isTrue,
    );

    await store.clear();
    final again = await LegacyPrefsMigration.migrateIfNeeded(
      store: store,
      bridge: bridge,
    );

    expect(again, isFalse);
    expect(store.token, isEmpty);
  });
}
