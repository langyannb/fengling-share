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
  });

  test('已有 token 时不迁移、不覆盖', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, String>{'token': 'legacy-token'};
    });
    SharedPreferences.setMockInitialValues(
      {AuthStore.keyToken: 'flutter-token'},
    );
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
}
