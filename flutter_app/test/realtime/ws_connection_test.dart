import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/realtime/catchup.dart';
import 'package:fengling_share/src/realtime/outbox.dart';
import 'package:fengling_share/src/realtime/reconnect_policy.dart';
import 'package:fengling_share/src/realtime/ws_connection.dart';
import 'package:fengling_share/src/realtime/ws_cursor_store.dart';
import 'package:fengling_share/src/realtime/ws_errors.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';

import 'fake_ws_server.dart';
import 'test_utils.dart';

void main() {
  // flutter_test 的 binding 会把 HttpClient 换成只回 400 的假实现，WebSocket 连不出去。
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  Future<SharedPreferences> mockPrefs([
    Map<String, Object> values = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  WsConnection buildConnection({
    required Uri Function() endpoint,
    required SharedPreferences prefs,
    RealtimeCursorStore? cursors,
    Outbox? outbox,
    CatchUpSource catchUp = const NoopCatchUpSource(),
    ReconnectPolicy? reconnect,
    Future<void> Function()? verifyToken,
    Duration ackTimeout = const Duration(seconds: 2),
    Duration? heartbeatPeriod,
  }) =>
      WsConnection(
        endpoint: endpoint,
        token: () => 'test-token',
        cursors: cursors ?? RealtimeCursorStore(prefs),
        outbox: outbox ?? Outbox(prefs),
        dial: (uri, token) => WebSocket.connect(
          uri.toString(),
          headers: {'Authorization': 'Bearer $token'},
        ),
        catchUp: catchUp,
        reconnect: reconnect,
        verifyToken: verifyToken,
        ackTimeout: ackTimeout,
        connectTimeout: const Duration(seconds: 5),
        heartbeatPeriodOverride: heartbeatPeriod,
      );

  Future<void> connectAndHandshake(
    WsConnection connection,
    FakeWsServer server, {
    int heartbeatSec = 30,
    int pmCursor = 0,
    int groupCursor = 0,
    List<String> features = const ['send_ack', 'read', 'typing'],
  }) async {
    connection.start();
    final session = await server.next();
    session.sendHello(
      heartbeatSec: heartbeatSec,
      pmCursor: pmCursor,
      groupCursor: groupCursor,
      features: features,
    );
    await connection.states
        .firstWhere((state) => state.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));
    return;
  }

  test('握手带 Bearer 与游标，hello 后进入 connected', () async {
    final prefs = await mockPrefs({
      RealtimeCursorStore.keyPmId: 12,
      RealtimeCursorStore.keyGroupId: 4,
    });
    final server = await FakeWsServer.start();
    final connection = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });

    final statuses = <RealtimeStatus>[];
    final sub = connection.states.listen((s) => statuses.add(s.status));
    addTearDown(sub.cancel);

    connection.start();
    final session = await server.next();
    expect(session.queryParameters['pm_id'], '12');
    expect(session.queryParameters['group_id'], '4');
    expect(session.authorization, 'Bearer test-token');

    session.sendHello();
    await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));

    expect(connection.state.isOnline, isTrue);
    expect(statuses, [
      RealtimeStatus.connecting,
      RealtimeStatus.connected,
    ]);
    // 游标非 0：hello 的 cursor 只是回显，不能覆盖本地值。
    expect(RealtimeCursorStore(prefs).pmId, 12);
  });

  test('游标为 0 时采用 hello 基线（从现在开始，不重放历史）', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final cursors = RealtimeCursorStore(prefs);
    final connection = buildConnection(
      endpoint: () => server.uri,
      prefs: prefs,
      cursors: cursors,
    );
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });

    connection.start();
    final session = await server.next();
    session.sendHello(pmCursor: 400, groupCursor: 90);
    await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));

    await waitUntil(() => cursors.pmId == 400 && cursors.groupId == 90);
  });

  test('断开后按退避重连，URL 带上推进后的游标', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final cursors = RealtimeCursorStore(prefs);
    final connection = buildConnection(
      endpoint: () => server.uri,
      prefs: prefs,
      cursors: cursors,
      reconnect: ReconnectPolicy(
        base: const Duration(milliseconds: 200),
        max: const Duration(milliseconds: 500),
        jitterWindow: Duration.zero,
      ),
    );
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });

    await connectAndHandshake(connection, server, pmCursor: 100, groupCursor: 200);
    final session = server.sessions.single;
    // hello 基线是异步写入的（补拉不挡收帧），等它落盘再断言。
    await waitUntil(() => cursors.pmId == 100 && cursors.groupId == 200);

    final pm = connection.events.firstWhere((e) => e is PmMessageEvent);
    session.send({
      'type': 'pm',
      'data': {
        'id': 101,
        'conv_id': 3,
        'from_user': 9,
        'nickname': '阿三',
        'content': '在吗',
        'created_at': '2026-12-06 10:00:00',
      },
    });
    expect((await pm as PmMessageEvent).content, '在吗');
    await waitUntil(() => cursors.pmId == 101);

    final reconnectState =
        connection.states.firstWhere((s) => s.status == RealtimeStatus.reconnecting);
    await session.close();

    final state = await reconnectState.timeout(const Duration(seconds: 5));
    expect(state.attempt, 1);
    expect(state.nextRetry, const Duration(milliseconds: 200));

    final second = await server.next();
    expect(second.queryParameters['pm_id'], '101');
    expect(second.queryParameters['group_id'], '200');
  });

  test('重连后按游标补拉，结果进事件流并推进游标', () async {
    final prefs = await mockPrefs({RealtimeCursorStore.keyPmId: 5});
    final server = await FakeWsServer.start();
    final cursors = RealtimeCursorStore(prefs);
    final catchUp = _FakeCatchUp(const CatchUpResult(
      events: [
        PmMessageEvent(
          id: 6,
          convId: 3,
          fromUser: 9,
          nickname: '阿三',
          content: '漏掉的一条',
        ),
      ],
      pmMaxId: 6,
      groupMaxId: 0,
    ));
    final connection = buildConnection(
      endpoint: () => server.uri,
      prefs: prefs,
      cursors: cursors,
      catchUp: catchUp,
    );
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });

    final missed = connection.events.firstWhere(
      (e) => e is PmMessageEvent && e.id == 6,
    );
    connection.start();
    final session = await server.next();
    session.sendHello(pmCursor: 5, groupCursor: 9);
    await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));

    expect((await missed as PmMessageEvent).content, '漏掉的一条');
    expect(catchUp.calls, 1);
    expect(catchUp.seenPmId, 5);
    expect(catchUp.seenGroupId, 9); // group 维为 0，已被 hello 基线填成 9
    await waitUntil(() => cursors.pmId == 6 && cursors.groupId == 9);
  });

  test('send 先落 outbox，收到 ack 才清', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final outbox = Outbox(prefs);
    final connection =
        buildConnection(endpoint: () => server.uri, prefs: prefs, outbox: outbox);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);
    final session = server.sessions.single;

    final pending = connection.send(const OutgoingSend(
      clientMsgId: 'c1',
      toUser: 2,
      content: 'hi',
    ));
    final frame = await session.nextFrame('send');
    expect(frame['data']['client_msg_id'], 'c1');
    expect(frame['data']['to_user'], 2);
    expect(frame['data']['at'], isEmpty);
    expect((await outbox.all()).single.clientMsgId, 'c1');

    session.sendAck('c1', id: 42);
    final ack = await pending;
    expect(ack.id, 42);
    expect(ack.clientMsgId, 'c1');
    expect(await outbox.all(), isEmpty);
  });

  test('ack 超时留在 outbox，重连后用同一个 client_msg_id 补发', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final outbox = Outbox(prefs);
    final connection = buildConnection(
      endpoint: () => server.uri,
      prefs: prefs,
      outbox: outbox,
      ackTimeout: const Duration(milliseconds: 150),
      reconnect: ReconnectPolicy(
        base: const Duration(milliseconds: 50),
        max: const Duration(milliseconds: 50),
        jitterWindow: Duration.zero,
      ),
    );
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);
    final session = server.sessions.single;

    final failed = connection.send(const OutgoingSend(
      clientMsgId: 'c1',
      toUser: 2,
      content: 'hi',
    ));
    await session.nextFrame('send');
    await expectLater(
      failed,
      throwsA(isA<RealtimeSendException>()
          .having((e) => e.kind, 'kind', RealtimeErrorKind.ackTimeout)),
    );
    expect(await outbox.all(), hasLength(1));

    await session.close();
    final second = await server.next();
    // 补发在 hello 之后才跑（_afterConnect），所以新连接必须先把 hello 发出去。
    second.sendHello();
    final resent = await second.nextFrame('send');
    expect(resent['data']['client_msg_id'], 'c1');
    // 队列里只有一份（不会每次补发都叠一条）。
    expect(await outbox.all(), hasLength(1));

    second.sendAck('c1', id: 7);
    await waitUntil(() async => (await outbox.all()).isEmpty);
  });

  test('服务端 error 帧让在途发送以 server 错误失败', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final connection = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);
    final session = server.sessions.single;

    final failed = connection.send(const OutgoingSend(
      clientMsgId: 'c1',
      toUser: 2,
      content: 'hi',
    ));
    await session.nextFrame('send');
    session.send({'type': 'error', 'code': 403, 'msg': '你已被禁言'});

    await expectLater(
      failed,
      throwsA(isA<RealtimeSendException>()
          .having((e) => e.kind, 'kind', RealtimeErrorKind.server)
          .having((e) => e.code, 'code', 403)
          .having((e) => e.message, 'message', '你已被禁言')),
    );
  });

  test('3 个心跳周期没有 pong 就判定死连接并重连', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final connection = buildConnection(
      endpoint: () => server.uri,
      prefs: prefs,
      heartbeatPeriod: const Duration(milliseconds: 40),
      reconnect: ReconnectPolicy(
        base: const Duration(milliseconds: 50),
        max: const Duration(milliseconds: 50),
        jitterWindow: Duration.zero,
      ),
    );
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });

    final heartbeatError = connection.errors.firstWhere(
      (e) => e.kind == RealtimeErrorKind.heartbeatTimeout,
    );
    connection.start();
    final session = await server.next();
    session.respondToPing = false;
    session.sendHello(heartbeatSec: 15);
    await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));

    await heartbeatError.timeout(const Duration(seconds: 5));
    final second = await server.next();
    expect(second.queryParameters['pm_id'], isNotNull);
    expect(server.sessions, hasLength(2));
  });

  test('握手失败且确认 token 失效：unauthorized，不再自动重连', () async {
    final prefs = await mockPrefs();
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();

    var probes = 0;
    final statuses = <RealtimeStatus>[];
    final connection = buildConnection(
      endpoint: () => Uri.parse('ws://127.0.0.1:$port/ws'),
      prefs: prefs,
      reconnect: ReconnectPolicy(
        base: const Duration(milliseconds: 50),
        max: const Duration(milliseconds: 50),
        jitterWindow: Duration.zero,
      ),
      verifyToken: () async {
        probes++;
        throw const UnauthorizedException(message: '登录已失效');
      },
    );
    addTearDown(connection.dispose);
    final sub = connection.states.listen((s) => statuses.add(s.status));
    addTearDown(sub.cancel);

    connection.start();
    final state = await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.unauthorized)
        .timeout(const Duration(seconds: 5));
    expect(state.lastError, isA<RealtimeUnauthorizedException>());

    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(probes, 1);
    expect(statuses.last, RealtimeStatus.unauthorized);
    expect(
      statuses.where((s) =>
          s == RealtimeStatus.connecting || s == RealtimeStatus.reconnecting),
      hasLength(1),
    );
  });

  test('setAppActive(false) 断开且不重连，回前台重新连上', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final connection = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);

    await connection.setAppActive(false);
    expect(connection.state.status, RealtimeStatus.offline);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.sessions, hasLength(1));

    await connection.setAppActive(true);
    final second = await server.next();
    second.sendHello();
    await connection.states
        .firstWhere((s) => s.status == RealtimeStatus.connected)
        .timeout(const Duration(seconds: 5));
    expect(server.sessions, hasLength(2));
  });

  test('stop 后不再重连', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final connection = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);

    await connection.stop();
    expect(connection.state.status, RealtimeStatus.offline);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.sessions, hasLength(1));
  });

  test('read/typing 帧字段对齐 ReadData/TypingData', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final connection = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await connection.dispose();
      await server.close();
    });
    await connectAndHandshake(connection, server);
    final session = server.sessions.single;

    expect(connection.sendRead(convId: 3, lastReadId: 55), isTrue);
    final read = await session.nextFrame('read');
    expect(read['data'], {
      'conv_id': 3,
      'group_id': 0,
      'last_read_id': 55,
    });

    expect(connection.sendTyping(groupId: 9), isTrue);
    final typing = await session.nextFrame('typing');
    expect(typing['data'], {'conv_id': 0, 'group_id': 9});
  });

  test('recall 帧：features 含 recall 才发事件，不含则静默忽略', () async {
    final prefs = await mockPrefs();
    final server = await FakeWsServer.start();
    final enabled = buildConnection(endpoint: () => server.uri, prefs: prefs);
    addTearDown(() async {
      await enabled.dispose();
      await server.close();
    });
    await connectAndHandshake(
      enabled,
      server,
      features: ['send_ack', 'read', 'typing', 'recall'],
    );
    final received = enabled.events.firstWhere((e) => e is RecallEvent);
    server.sessions.single.send({
      'type': 'recall',
      'data': {'message_id': 6, 'group_id': 1, 'user_id': 2},
    });
    final event = await received.timeout(const Duration(seconds: 2));
    expect((event as RecallEvent).messageId, 6);
    expect(event.groupId, 1);
    expect(event.userId, 2);

    final server2 = await FakeWsServer.start();
    final disabled = buildConnection(
      endpoint: () => server2.uri,
      prefs: await mockPrefs(),
    );
    addTearDown(() async {
      await disabled.dispose();
      await server2.close();
    });
    await connectAndHandshake(disabled, server2);
    final seen = <RealtimeEvent>[];
    final sub = disabled.events.listen(seen.add);
    addTearDown(sub.cancel);
    server2.sessions.single.send({
      'type': 'recall',
      'data': {'message_id': 7, 'group_id': 1, 'user_id': 2},
    });
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(seen.whereType<RecallEvent>(), isEmpty);
  });
}

class _FakeCatchUp implements CatchUpSource {
  _FakeCatchUp(this.result);

  final CatchUpResult result;
  int calls = 0;
  int? seenPmId;
  int? seenGroupId;

  @override
  Future<CatchUpResult> missing({required int pmId, required int groupId}) async {
    calls++;
    seenPmId = pmId;
    seenGroupId = groupId;
    return result;
  }
}
