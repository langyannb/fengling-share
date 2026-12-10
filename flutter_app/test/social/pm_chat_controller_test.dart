import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/models/pm.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/realtime/ws_connection.dart';
import 'package:fengling_share/src/realtime/ws_errors.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';
import 'package:fengling_share/src/social/chat_store.dart';
import 'package:fengling_share/src/social/pm_chat_controller.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

const _peerId = 9;
const _myId = 7;

Map<String, Object?> _messageJson(
  int id, {
  int convId = 42,
  int userId = _peerId,
  int mine = 0,
  String content = 'x',
  int recalled = 0,
}) => {
  'id': id,
  'conv_id': convId,
  'user_id': userId,
  'to_user': _myId,
  'content': content,
  'image': '',
  'image_w': 0,
  'image_h': 0,
  'video': '',
  'video_w': 0,
  'video_h': 0,
  'video_duration': 0,
  'msg_type': '',
  'is_recalled': recalled,
  'mine': mine,
  'created_at': '2026-12-06 22:56:26',
};

Map<String, Object?> _page({
  required List<Object?> list,
  int convId = 42,
  int hasMoreBefore = 0,
  int unread = 0,
}) => {
  'conv_id': convId,
  'other': {
    'id': _peerId,
    'username': 'qiu',
    'nickname': '球球',
    'avatar': 'https://cdn/a.jpg',
  },
  'list': list,
  'has_more_before': hasMoreBefore,
  'unread': unread,
  'first_unread_id': unread > 0 ? 4 : 0,
  'my_id': _myId,
};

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

  void ack(int id, {int convId = 42}) {
    final last = calls.last;
    _completers.last.complete(
      SendAck(
        clientMsgId: last.clientMsgId,
        id: id,
        convId: convId,
        createdAt: '2026-12-06 23:00:00',
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;
  late List<Map<String, Object?>> readBodies;
  late StreamController<RealtimeEvent> events;
  late StreamController<RealtimeState> states;
  late _Sender sender;

  Future<PmChatController> build({
    int convId = 42,
    int pageConvId = 42,
    bool empty = false,
  }) async {
    requests = [];
    readBodies = [];
    events = StreamController<RealtimeEvent>.broadcast();
    states = StreamController<RealtimeState>.broadcast();
    sender = _Sender();

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      final action = request.url.queryParameters['action'] ?? '';
      final body = request.body.isEmpty
          ? const <String, Object?>{}
          : jsonDecode(request.body) as Map<String, Object?>;
      Object? data;
      switch (action) {
        case 'pm_messages':
          if (empty) {
            data = _page(list: const [], convId: pageConvId);
          } else if (body['before_id'] == 4) {
            data = _page(
              list: [
                _messageJson(1, content: '一'),
                _messageJson(2, content: '二'),
                _messageJson(3, content: '三'),
              ],
            );
          } else {
            data = _page(
              list: [
                _messageJson(4, content: '四'),
                _messageJson(5, mine: 1, userId: _myId, content: '五'),
                _messageJson(6, content: '六'),
              ],
              convId: pageConvId,
              hasMoreBefore: 1,
              unread: 2,
            );
          }
          break;
        case 'pm_read':
          readBodies.add(body);
          data = {'ok': true};
          break;
        case 'pm_recall':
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
    final controller = PmChatController(
      api: api,
      convId: convId,
      peer: const PmPeer(id: _peerId, username: 'qiu', nickname: '球球'),
      myId: _myId,
      myNickname: '我',
      send: sender.send,
      events: events.stream,
      states: states.stream,
      onRead: (_) async {},
    );
    addTearDown(() async {
      controller.dispose();
      await events.close();
      await states.close();
    });
    return controller;
  }

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  test('首次加载：合并最新一页、回填 conv_id、pm_read 上报最大 id', () async {
    final controller = await build(convId: 0);
    await controller.load();

    expect(controller.loading, isFalse);
    expect(controller.convId, 42);
    expect(controller.peer.nickname, '球球');
    expect(controller.store.entries.map((e) => e.id), [4, 5, 6]);
    expect(controller.hasMoreBefore, isTrue);
    expect(controller.unread, 0);
    expect(readBodies.single['conv_id'], 42);
    expect(readBodies.single['last_id'], 6);
  });

  test('加载更早：before_id 取最早一条，合并后升序不重复', () async {
    final controller = await build();
    await controller.load();
    await controller.loadOlder();

    final body = jsonDecode(requests.last.body) as Map<String, Object?>;
    expect(body['before_id'], 4);
    expect(controller.store.entries.map((e) => e.id), [1, 2, 3, 4, 5, 6]);
    expect(controller.hasMoreBefore, isFalse);
  });

  test('首次发送走 to_user，回执带回 conv_id 后后续发送改走 conv_id', () async {
    final controller = await build(convId: 0, pageConvId: 0);
    await controller.load();
    // 服务端没会话时首屏 conv_id=0。
    expect(controller.convId, 0);

    final first = controller.sendText('  你好  ');
    expect(controller.store.pendingCount, 1);
    expect(controller.store.entries.last.status, SendStatus.pending);
    expect(controller.store.entries.last.pending?.content, '你好');
    expect(sender.calls.single.toUser, _peerId);
    expect(sender.calls.single.convId, 0);

    sender.ack(9, convId: 42);
    await first;
    expect(controller.convId, 42);
    expect(controller.store.pendingCount, 0);
    expect(controller.store.entries.last.id, 9);
    expect(controller.store.entries.last.status, SendStatus.sent);

    final second = controller.sendText('第二条');
    expect(sender.calls.last.toUser, 0);
    expect(sender.calls.last.convId, 42);
    sender.ack(10);
    await second;
    expect(controller.store.messages.last.id, 10);
  });

  test('失败 → 红气泡 → 重试（同一 client_msg_id）', () async {
    final controller = await build();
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

    sender.ack(11);
    await retryFuture;
    expect(controller.store.entries.last.id, 11);
    expect(controller.store.pendingCount, 0);
  });

  test('WS 私聊消息：按 conv_id 去重插入，自己的与别的会话忽略', () async {
    final controller = await build();
    await controller.load();

    events.add(
      const PmMessageEvent(
        id: 8,
        convId: 42,
        fromUser: _peerId,
        nickname: '球球',
        content: '实时',
        createdAt: '2026-12-06 23:00:00',
      ),
    );
    await flush();
    expect(controller.store.entries.map((e) => e.id), [4, 5, 6, 8]);

    events.add(
      const PmMessageEvent(
        id: 8,
        convId: 42,
        fromUser: _peerId,
        nickname: '球球',
        createdAt: '2026-12-06 23:00:00',
      ),
    );
    await flush();
    expect(controller.store.entries.where((e) => e.id == 8), hasLength(1));

    events.add(
      const PmMessageEvent(
        id: 9,
        convId: 43,
        fromUser: _peerId,
        nickname: '球球',
      ),
    );
    events.add(
      const PmMessageEvent(id: 10, convId: 42, fromUser: _myId, nickname: '我'),
    );
    await flush();
    expect(controller.store.containsId(9), isFalse);
    expect(controller.store.containsId(10), isFalse);
  });

  test('WS 私聊撤回：conv_id 命中从列表移除，未知 id 与别的会话不崩', () async {
    final controller = await build();
    await controller.load();
    final before = controller.store.entries.length;

    events.add(const RecallEvent(messageId: 4, convId: 42, userId: _peerId));
    await flush();
    expect(
      controller.store.messages.firstWhere((m) => m.id == 4).isRecalled,
      isTrue,
    );
    expect(controller.store.entries, hasLength(before - 1));

    events.add(const RecallEvent(messageId: 999, convId: 42));
    events.add(const RecallEvent(messageId: 5, convId: 43));
    events.add(const RecallEvent(messageId: 5, groupId: 8));
    await flush();
    expect(controller.store.messages.where((m) => m.isRecalled), hasLength(1));
    expect(controller.store.entries, hasLength(before - 1));
  });

  test('撤回：这条从列表消失，不留「已撤回」占位', () async {
    final controller = await build();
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

  test('空会话：没有消息不算加载失败，pm_read 仍标记到最新', () async {
    final controller = await build(empty: true);
    await controller.load();
    expect(controller.loadError, isNull);
    expect(controller.hasMessages, isFalse);
    expect(controller.store.entries, isEmpty);
    expect(readBodies.single['conv_id'], 42);
    expect(readBodies.single.containsKey('last_id'), isFalse);
  });
}
