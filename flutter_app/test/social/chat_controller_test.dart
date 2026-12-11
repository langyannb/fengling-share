import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/models/social.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/realtime/ws_connection.dart';
import 'package:fengling_share/src/realtime/ws_errors.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';
import 'package:fengling_share/src/social/chat_controller.dart';
import 'package:fengling_share/src/social/chat_store.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

const _groupId = 8;

SocialGroup _group() => const SocialGroup(
  id: _groupId,
  name: 'Fury',
  icon: '',
  description: '',
  notice: '',
  memberCount: 3,
  isMember: 1,
  messageCount: 10,
  sortOrder: 0,
  allMuted: 0,
  muted: 0,
  unread: 2,
  firstUnreadId: 0,
  lastMessage: null,
  lastTime: '',
  atMe: 0,
  atAll: 0,
);

Map<String, Object?> _messageJson(int id, {String content = 'x'}) => {
  'id': id,
  'group_id': _groupId,
  'user_id': id == 6 ? 27 : 30,
  'nickname': '用户',
  'content': content,
  'at': <int>[],
  'is_recalled': 0,
  'created_at': '2026-12-06 22:56:26',
  'time_text': '22:56',
};

/// 发送替身：记录每次调用，测试决定回 ack 还是抛错。
class _Sender {
  final calls = <OutgoingSend>[];
  final _completers = <Completer<SendAck>>[];
  RealtimeException? failure;

  Future<SendAck> send(OutgoingSend message) {
    calls.add(message);
    if (failure != null) return Future.error(failure!);
    final completer = Completer<SendAck>();
    _completers.add(completer);
    return completer.future;
  }

  void ack(int id) {
    final last = calls.last;
    _completers.last.complete(
      SendAck(
        clientMsgId: last.clientMsgId,
        id: id,
        groupId: _groupId,
        createdAt: '2026-12-06 23:00:00',
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;
  late List<int> readIds;
  late StreamController<RealtimeEvent> events;
  late StreamController<RealtimeState> states;
  late _Sender sender;
  late ChatController controller;

  Future<ChatController> build() async {
    requests = [];
    readIds = [];
    events = StreamController<RealtimeEvent>.broadcast();
    states = StreamController<RealtimeState>.broadcast();
    sender = _Sender();

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      final action = request.url.queryParameters['action'] ?? '';
      Object? data;
      switch (action) {
        case 'social_messages':
          final body = request.body.isEmpty
              ? const <String, Object?>{}
              : jsonDecode(request.body) as Map<String, Object?>;
          if (body['before_id'] == 4) {
            data = {
              'list': [
                _messageJson(1, content: '一'),
                _messageJson(2, content: '二'),
                _messageJson(3, content: '三'),
              ],
              'has_more': false,
              'has_more_before': false,
              'unread': 0,
              'first_unread_id': 0,
              'my_id': 7,
            };
          } else {
            data = {
              'list': [
                _messageJson(4, content: '四'),
                _messageJson(5, content: '五'),
                _messageJson(6, content: '六'),
              ],
              'has_more': false,
              'has_more_before': true,
              'unread': 2,
              'first_unread_id': 4,
              'my_id': 7,
            };
          }
          break;
        case 'social_read':
          final body = jsonDecode(request.body) as Map<String, Object?>;
          readIds.add(body['last_id'] as int);
          data = {'ok': true, 'last_read_id': body['last_id']};
          break;
        case 'social_recall':
          data = {'ok': true};
          break;
      }
      return http.Response(
        jsonEncode({'code': 0, 'msg': '', 'data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = FenglingApi(
      ApiClient(
        baseUrl: () => 'http://example.test/api.php',
        store: AuthStore(prefs),
        client: client,
      ),
    );
    final value = ChatController(
      api: api,
      group: _group(),
      myId: 7,
      myNickname: '我',
      send: sender.send,
      events: events.stream,
      states: states.stream,
      onRead: () async {},
    );
    addTearDown(() async {
      value.dispose();
      await events.close();
      await states.close();
    });
    return value;
  }

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  test('首次加载：拉最新一页、合并、social_read 上报最大 id', () async {
    controller = await build();
    await controller.load();

    expect(controller.loading, isFalse);
    expect(controller.store.entries.map((e) => e.id), [4, 5, 6]);
    expect(controller.hasMoreBefore, isTrue);
    expect(controller.unread, 0);
    expect(readIds, [6]);
    final read = jsonDecode(requests.last.body) as Map<String, Object?>;
    expect(read['last_id'], 6);
  });

  test('加载更早：按 before_id 请求并合并，不重复不覆盖', () async {
    controller = await build();
    await controller.load();
    await controller.loadOlder();

    expect(controller.store.entries.map((e) => e.id), [1, 2, 3, 4, 5, 6]);
    expect(controller.hasMoreBefore, isFalse);
    final body = jsonDecode(requests.last.body) as Map<String, Object?>;
    expect(body['before_id'], 4);
    expect(controller.store.entries, hasLength(6));
  });

  test('乐观发送：立即 pending，回执后替换成真实消息', () async {
    controller = await build();
    await controller.load();
    final future = controller.sendText('  你好  ');

    expect(controller.store.pendingCount, 1);
    expect(controller.store.entries.last.status, SendStatus.pending);
    expect(controller.store.entries.last.pending?.content, '你好');
    expect(sender.calls.single.groupId, _groupId);
    expect(sender.calls.single.content, '你好');

    sender.ack(9);
    await future;
    expect(controller.store.pendingCount, 0);
    expect(controller.store.entries.last.id, 9);
    expect(controller.store.entries.last.status, SendStatus.sent);
    expect(controller.store.messages.last.content, '你好');
  });

  test('失败 → 气泡标红 → 重试成功（同一 client_msg_id）', () async {
    controller = await build();
    await controller.load();
    sender.failure = const RealtimeSendException(
      RealtimeErrorKind.notConnected,
      '实时通道未连接',
    );
    await controller.sendText('会失败');
    final failed = controller.store.entries.last;
    expect(failed.status, SendStatus.failed);
    expect(failed.pending?.error, '实时通道未连接');

    sender.failure = null;
    final retryFuture = controller.retry(failed.clientMsgId);
    expect(controller.store.entries.last.status, SendStatus.pending);
    expect(sender.calls.last.clientMsgId, failed.clientMsgId);

    sender.ack(10);
    await retryFuture;
    expect(controller.store.entries.last.id, 10);
    expect(controller.store.pendingCount, 0);
  });

  test('WS 群消息：去重、乱序插入，其它群/自己的消息忽略', () async {
    controller = await build();
    await controller.load();

    events.add(
      GroupMessageEvent(
        id: 8,
        groupId: _groupId,
        groupName: 'Fury',
        userId: 30,
        nickname: '别人',
        content: '实时',
        createdAt: '2026-12-06 23:00:00',
      ),
    );
    await flush();
    expect(controller.store.entries.map((e) => e.id), [4, 5, 6, 8]);

    // 重复推送同一条（HTTP 补拉与 WS 重叠）
    events.add(
      GroupMessageEvent(
        id: 8,
        groupId: _groupId,
        groupName: 'Fury',
        userId: 30,
        nickname: '别人',
        createdAt: '2026-12-06 23:00:00',
      ),
    );
    await flush();
    expect(controller.store.entries.where((e) => e.id == 8), hasLength(1));

    // 更早的补拉事件（乱序）按 id 插到中间
    events.add(
      GroupMessageEvent(
        id: 2,
        groupId: _groupId,
        groupName: 'Fury',
        userId: 31,
        nickname: '更早',
        createdAt: '2026-12-06 21:00:00',
      ),
    );
    await flush();
    expect(controller.store.entries.map((e) => e.id), [2, 4, 5, 6, 8]);

    // 别的群 / 自己发的（服务端不回推给自己）
    events.add(
      GroupMessageEvent(
        id: 9,
        groupId: 99,
        groupName: '其他群',
        userId: 30,
        nickname: '别人',
      ),
    );
    events.add(
      GroupMessageEvent(
        id: 10,
        groupId: _groupId,
        groupName: 'Fury',
        userId: 7,
        nickname: '我',
      ),
    );
    await flush();
    expect(controller.store.containsId(9), isFalse);
    expect(controller.store.containsId(10), isFalse);
  });

  test('WS 撤回：当前群从列表移除，未知 id 与别的群忽略', () async {
    controller = await build();
    await controller.load();
    final before = controller.store.entries.length;

    events.add(
      const RecallEvent(messageId: 4, groupId: _groupId, userId: 30),
    );
    await flush();
    expect(
      controller.store.messages.firstWhere((m) => m.id == 4).isRecalled,
      isTrue,
    );
    expect(controller.store.entries, hasLength(before - 1));

    events.add(const RecallEvent(messageId: 999, groupId: _groupId));
    events.add(const RecallEvent(messageId: 5, groupId: 99));
    await flush();
    expect(controller.store.messages.where((m) => m.isRecalled), hasLength(1));
    expect(controller.store.entries, hasLength(before - 1));
  });

  test('连线状态：重连时显示提示条，恢复后消失', () async {
    controller = await build();
    await controller.load();
    expect(controller.showOfflineBanner, isFalse);

    states.add(const RealtimeState(
      status: RealtimeStatus.reconnecting,
      attempt: 2,
    ));
    await flush();
    expect(controller.showOfflineBanner, isTrue);

    states.add(const RealtimeState(status: RealtimeStatus.connected));
    await flush();
    expect(controller.showOfflineBanner, isFalse);
  });

  test('撤回：这条从列表消失，不留「已撤回」占位', () async {
    controller = await build();
    await controller.load();
    final error = await controller.recall(5);
    expect(error, isNull);
    expect(controller.store.entries, hasLength(2));
    expect(controller.store.entries.where((entry) => entry.id == 5), isEmpty);
    expect(
      controller.store.messages.firstWhere((m) => m.id == 5).isRecalled,
      isTrue,
    );
  });
}
