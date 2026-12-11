import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/realtime/catchup.dart';
import 'package:fengling_share/src/realtime/native_bridge.dart';
import 'package:fengling_share/src/realtime/native_realtime_gateway.dart';
import 'package:fengling_share/src/realtime/outbox.dart';
import 'package:fengling_share/src/realtime/realtime_providers.dart';
import 'package:fengling_share/src/realtime/ws_connection.dart';
import 'package:fengling_share/src/realtime/ws_errors.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';

import 'test_utils.dart';

/// 原生桥的假实现：记录调用，帧由测试自己 push。
class FakeNativeBridge implements NativeBridge {
  final _frames = StreamController<dynamic>.broadcast();
  final calls = <String>[];
  final payloads = <Map<String, dynamic>>[];
  final cursorWrites = <({int pmId, int groupId})>[];
  final startArgs = <({String token, int userId, String endpoint})>[];

  ({int pmId, int groupId}) cursorValue = (pmId: 0, groupId: 0);
  bool sendFails = false;

  void push(Object frame) => _frames.add(frame);

  @override
  Stream<dynamic> get frames => _frames.stream;

  @override
  Future<Map<Object?, Object?>?> status() async {
    calls.add('status');
    return {'running': true, 'connected': false};
  }

  @override
  Future<bool> start({
    required String token,
    required int userId,
    required String endpoint,
  }) async {
    calls.add('start');
    startArgs.add((token: token, userId: userId, endpoint: endpoint));
    return true;
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> send(Map<String, dynamic> payload) async {
    calls.add('send');
    if (sendFails) {
      throw PlatformException(
        code: 'not_connected',
        message: '实时通道未连接，消息已排入待发队列',
      );
    }
    payloads.add(payload);
  }

  @override
  Future<void> read({
    int convId = 0,
    int groupId = 0,
    required int lastReadId,
  }) async {
    calls.add('read');
  }

  @override
  Future<void> typing({int convId = 0, int groupId = 0}) async {
    calls.add('typing');
  }

  @override
  Future<({int pmId, int groupId})> cursor() async {
    calls.add('cursor');
    return cursorValue;
  }

  @override
  Future<void> setCursor({required int pmId, required int groupId}) async {
    calls.add('setCursor');
    cursorWrites.add((pmId: pmId, groupId: groupId));
  }

  @override
  Future<void> requestReconnect(String reason) async {
    calls.add('requestReconnect');
  }

  @override
  Future<Map<Object?, Object?>?> permissions() async => {
        'notifications': false,
        'battery': false,
        'canRequestNotifications': true,
      };

  @override
  Future<bool> openSettings(String target) async {
    calls.add('openSettings:$target');
    return true;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    calls.add('requestNotificationPermission');
    return true;
  }

  ({int pmConvId, int groupId})? launchTarget;

  @override
  Future<({int pmConvId, int groupId})?> consumeLaunchIntent() async {
    calls.add('consumeLaunchIntent');
    final target = launchTarget;
    launchTarget = null;
    return target;
  }

  @override
  Future<void> playAlert() async => calls.add('playAlert');
}

class FakeCatchUp implements CatchUpSource {
  int calls = 0;
  int? lastPmId;
  int? lastGroupId;
  CatchUpResult result = const CatchUpResult();

  @override
  Future<CatchUpResult> missing({required int pmId, required int groupId}) async {
    calls++;
    lastPmId = pmId;
    lastGroupId = groupId;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<NativeRealtimeGateway> build({
    FakeNativeBridge? bridge,
    FakeCatchUp? catchUp,
    Outbox? outbox,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return NativeRealtimeGateway(
      bridge: bridge ?? FakeNativeBridge(),
      token: () => 'test-token',
      userId: () => 7,
      endpoint: () => Uri.parse('wss://example.test/ws'),
      outbox: outbox ?? Outbox(prefs),
      catchUp: catchUp,
    );
  }

  test('start 把 token / userId / endpoint 推给原生', () async {
    final bridge = FakeNativeBridge();
    final gateway = await build(bridge: bridge);

    gateway.start();
    await waitUntil(() => bridge.calls.contains('start'));

    expect(bridge.startArgs.single.token, 'test-token');
    expect(bridge.startArgs.single.userId, 7);
    expect(bridge.startArgs.single.endpoint, 'wss://example.test/ws');
    await gateway.dispose();
  });

  test('帧透传：pm / group / ack 走现有解析器', () async {
    final bridge = FakeNativeBridge();
    final gateway = await build(bridge: bridge);
    final events = <RealtimeEvent>[];
    final sub = gateway.events.listen(events.add);

    bridge.push({
      'type': 'pm',
      'data': {
        'id': 11,
        'conv_id': 3,
        'from_user': 9,
        'nickname': '小风',
        'content': 'hi',
        'image': '',
      },
    });
    bridge.push({
      'type': 'group',
      'data': {'id': 21, 'group_id': 5, 'user_id': 9, 'content': 'yo'},
    });

    await waitUntil(() => events.length >= 2);
    expect(events[0], isA<PmMessageEvent>());
    expect((events[0] as PmMessageEvent).id, 11);
    expect((events[0] as PmMessageEvent).convId, 3);
    expect(events[1], isA<GroupMessageEvent>());
    expect((events[1] as GroupMessageEvent).groupId, 5);

    await sub.cancel();
    await gateway.dispose();
  });

  test('点通知的 notify_tap 帧变成 NotifyTapEvent', () async {
    final bridge = FakeNativeBridge()
      ..launchTarget = (pmConvId: 12, groupId: 0);
    final gateway = await build(bridge: bridge);
    final events = <RealtimeEvent>[];
    final sub = gateway.events.listen(events.add);

    bridge.push({
      'type': 'notify_tap',
      'data': {'pmConvId': 12, 'groupId': 0},
    });

    await waitUntil(() => events.isNotEmpty);
    expect(events.single, isA<NotifyTapEvent>());
    expect((events.single as NotifyTapEvent).pmConvId, 12);
    expect(await bridge.consumeLaunchIntent(), (pmConvId: 12, groupId: 0));
    expect(await bridge.consumeLaunchIntent(), isNull);

    await sub.cancel();
    await gateway.dispose();
  });

  test('连接状态映射：connecting / reconnecting / unauthorized / 超时降级', () async {
    final bridge = FakeNativeBridge();
    final gateway = await build(bridge: bridge);
    final states = <RealtimeState>[];
    final sub = gateway.states.listen(states.add);

    bridge.push({'type': 'state', 'data': {'status': 'connecting', 'attempt': 0}});
    bridge.push({
      'type': 'state',
      'data': {'status': 'reconnecting', 'attempt': 2, 'next_retry_ms': 4000},
    });
    bridge.push({'type': 'state', 'data': {'status': 'unauthorized'}});
    bridge.push({
      'type': 'state',
      'data': {'status': 'offline', 'reason': 'fgs_timeout'},
    });

    await waitUntil(() => states.length >= 4);
    expect(states.map((s) => s.status).toList(), [
      RealtimeStatus.connecting,
      RealtimeStatus.reconnecting,
      RealtimeStatus.unauthorized,
      RealtimeStatus.offline,
    ]);
    expect(states[1].attempt, 2);
    expect(states[1].nextRetry, const Duration(milliseconds: 4000));
    expect(states[2].lastError, isA<RealtimeUnauthorizedException>());
    expect(states[3].lastError?.kind, RealtimeErrorKind.keepalive);

    await sub.cancel();
    await gateway.dispose();
  });

  test('send：写原生 socket，ack 从事件流回来，成功后出队', () async {
    final bridge = FakeNativeBridge();
    final prefs = await SharedPreferences.getInstance();
    final outbox = Outbox(prefs);
    final gateway = await build(bridge: bridge, outbox: outbox);

    gateway.start();
    bridge.push({'type': 'state', 'data': {'status': 'connected', 'attempt': 0}});
    await waitUntil(() => gateway.state.isOnline);

    const message = OutgoingSend(
      clientMsgId: 'c-1',
      convId: 3,
      content: '你好',
    );
    final pending = gateway.send(message);
    await waitUntil(() => bridge.payloads.isNotEmpty);
    expect(bridge.payloads.single['client_msg_id'], 'c-1');
    expect(bridge.payloads.single['content'], '你好');
    expect((await outbox.all()).length, 1);

    bridge.push({
      'type': 'ack',
      'data': {'client_msg_id': 'c-1', 'id': 42, 'conv_id': 3},
    });
    final ack = await pending;
    expect(ack.id, 42);
    expect(await outbox.all(), isEmpty);

    await gateway.dispose();
  });

  test('send：连不上时留在 outbox，并按 notConnected 抛出', () async {
    final bridge = FakeNativeBridge()..sendFails = true;
    final prefs = await SharedPreferences.getInstance();
    final outbox = Outbox(prefs);
    final gateway = await build(bridge: bridge, outbox: outbox);

    gateway.start();
    bridge.push({'type': 'state', 'data': {'status': 'connected'}});
    await waitUntil(() => gateway.state.isOnline);

    await expectLater(
      gateway.send(const OutgoingSend(
        clientMsgId: 'c-2',
        convId: 3,
        content: '发不出去',
      )),
      throwsA(
        isA<RealtimeSendException>()
            .having((e) => e.kind, 'kind', RealtimeErrorKind.notConnected),
      ),
    );
    expect((await outbox.all()).single.clientMsgId, 'c-2');

    await gateway.dispose();
  });

  test('连上后按原生游标补拉，再把最大 id 回写原生', () async {
    final bridge = FakeNativeBridge()..cursorValue = (pmId: 5, groupId: 6);
    final catchUp = FakeCatchUp()
      ..result = const CatchUpResult(
        events: [
          PmMessageEvent(id: 6, convId: 3, fromUser: 9, nickname: '小风'),
        ],
        pmMaxId: 6,
        groupMaxId: 9,
      );
    final gateway = await build(bridge: bridge, catchUp: catchUp);
    final events = <RealtimeEvent>[];
    final sub = gateway.events.listen(events.add);

    gateway.start();
    bridge.push({'type': 'state', 'data': {'status': 'connected'}});
    await waitUntil(() => bridge.cursorWrites.isNotEmpty);

    expect(catchUp.lastPmId, 5);
    expect(catchUp.lastGroupId, 6);
    expect(events.single, isA<PmMessageEvent>());
    expect(bridge.cursorWrites.single.pmId, 6);
    expect(bridge.cursorWrites.single.groupId, 9);

    await sub.cancel();
    await gateway.dispose();
  });

  test('stop 让状态回到 offline 并通知原生', () async {
    final bridge = FakeNativeBridge();
    final gateway = await build(bridge: bridge);
    gateway.start();
    bridge.push({'type': 'state', 'data': {'status': 'connected'}});
    await waitUntil(() => gateway.state.isOnline);

    await gateway.stop();
    expect(gateway.state.status, RealtimeStatus.offline);
    expect(bridge.calls, contains('stop'));

    await gateway.dispose();
  });

  test('工厂：桥不可用退回 Dart 直连，可用时走原生桥', () async {
    final prefs = await SharedPreferences.getInstance();

    final withoutBridge = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => prefs),
        nativeTransportAvailableProvider.overrideWith((ref) => false),
      ],
    );
    expect(withoutBridge.read(realtimeConnectionProvider), isA<WsConnection>());
    withoutBridge.dispose();

    final withBridge = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => prefs),
        nativeTransportAvailableProvider.overrideWith((ref) => true),
      ],
    );
    expect(
      withBridge.read(realtimeConnectionProvider),
      isA<NativeRealtimeGateway>(),
    );
    withBridge.dispose();
  });

  test('probe：没有原生层时返回 false（桌面 / 单测）', () async {
    expect(await PlatformNativeBridge.probe(), isFalse);
  });
}
