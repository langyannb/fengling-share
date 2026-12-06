import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/realtime/outbox.dart';
import 'package:fengling_share/src/realtime/ws_cursor_store.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';

class _FakeLegacy implements LegacyCursorSource {
  _FakeLegacy(this.values);

  final Map<String, Object?>? values;
  int calls = 0;

  @override
  Future<Map<String, Object?>?> read() async {
    calls++;
    return values;
  }
}

Future<SharedPreferences> mockPrefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('游标', () {
    test('只增不减', () async {
      final store = RealtimeCursorStore(await mockPrefs());
      await store.markPm(10);
      await store.markPm(7);
      expect(store.pmId, 10);
      await store.markGroup(3);
      await store.markGroup(3);
      expect(store.groupId, 3);
      await store.markPm(0);
      expect(store.pmId, 10);
    });

    test('adoptBaseline 只填还是 0 的那一维', () async {
      final store = RealtimeCursorStore(
        await mockPrefs({RealtimeCursorStore.keyPmId: 9}),
      );
      await store.adoptBaseline(pmId: 500, groupId: 8);
      expect(store.pmId, 9);
      expect(store.groupId, 8);
    });

    test('换账号归零，同账号不动', () async {
      final store = RealtimeCursorStore(await mockPrefs());
      await store.ensureOwner(1); // 首次登记
      await store.markPm(10);
      await store.markGroup(4);

      await store.ensureOwner(1);
      expect(store.pmId, 10);
      expect(store.groupId, 4);

      await store.ensureOwner(2);
      expect(store.owner, 2);
      expect(store.pmId, 0);
      expect(store.groupId, 0);
    });

    test('一次性从旧 sse_last_* 迁移', () async {
      final store = RealtimeCursorStore(await mockPrefs());
      final legacy = _FakeLegacy({
        RealtimeCursorStore.legacyPmId: 12,
        RealtimeCursorStore.legacyGroupId: '3', // 旧值是 Int，字符串也认
        RealtimeCursorStore.legacyOwner: 1,
      });

      expect(await store.migrateLegacy(legacy, userId: 1), isTrue);
      expect(store.pmId, 12);
      expect(store.groupId, 3);

      // 第二次不再读通道
      expect(await store.migrateLegacy(legacy, userId: 1), isFalse);
      expect(legacy.calls, 1);
    });

    test('旧游标属于别的账号就不迁移', () async {
      final store = RealtimeCursorStore(await mockPrefs());
      final legacy = _FakeLegacy({
        RealtimeCursorStore.legacyPmId: 12,
        RealtimeCursorStore.legacyOwner: 2,
      });
      expect(await store.migrateLegacy(legacy, userId: 1), isFalse);
      expect(store.pmId, 0);
    });

    test('原生实现缺失（返回 null）不算迁移过，下次还能再试', () async {
      final store = RealtimeCursorStore(await mockPrefs());
      final missing = _FakeLegacy(null);
      expect(await store.migrateLegacy(missing, userId: 1), isFalse);
      expect(await store.migrateLegacy(missing, userId: 1), isFalse);
      expect(missing.calls, 2);
    });
  });

  group('outbox', () {
    test('先落盘、ack 后删除；同 client_msg_id 只有一条', () async {
      final prefs = await mockPrefs();
      final outbox = Outbox(prefs);

      await outbox.add(const OutgoingSend(
        clientMsgId: 'c1',
        toUser: 2,
        content: 'hi',
      ));
      await outbox.add(const OutgoingSend(
        clientMsgId: 'c2',
        groupId: 7,
        content: '群',
        atAll: true,
      ));
      // 同 id 覆盖，不叠加
      await outbox.add(const OutgoingSend(
        clientMsgId: 'c1',
        toUser: 2,
        content: 'hi again',
      ));

      final all = await outbox.all();
      expect(all, hasLength(2));
      expect(all.first.content, 'hi again');
      expect(all.last.atAll, isTrue);

      await outbox.remove('c1');
      expect((await outbox.all()).single.clientMsgId, 'c2');

      await outbox.clear();
      expect(await outbox.all(), isEmpty);
    });

    test('损坏的 JSON 当空队列，不影响发送', () async {
      final prefs = await mockPrefs({
        Outbox.key: 'not json',
      });
      expect(await Outbox(prefs).all(), isEmpty);
    });

    test('落盘后新实例读得到（进程被杀也不丢）', () async {
      final prefs = await mockPrefs();
      await Outbox(prefs).add(const OutgoingSend(
        clientMsgId: 'c9',
        groupId: 7,
        content: 'x',
        at: [3],
      ));
      final restored = (await Outbox(prefs).all()).single;
      expect(restored.clientMsgId, 'c9');
      expect(restored.groupId, 7);
      expect(restored.at, [3]);
      // 序列化后就是 SendData 的形状
      expect(jsonDecode(jsonEncode(restored.toData()))['client_msg_id'], 'c9');
    });
  });
}
