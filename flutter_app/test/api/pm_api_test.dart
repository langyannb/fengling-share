import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

/// M3d-1 私聊接口：pm_conversations / pm_messages / pm_read / pm_recall。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;

  Future<FenglingApi> apiWith(Map<String, Object?> dataByAction) async {
    requests = [];
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      final action = request.url.queryParameters['action'] ?? '';
      return http.Response(
        jsonEncode({'code': 0, 'msg': '', 'data': dataByAction[action]}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    return FenglingApi(
      ApiClient(
        baseUrl: () => 'http://example.test/api.php',
        store: AuthStore(prefs),
        client: client,
      ),
    );
  }

  Map<String, Object?> lastBody() =>
      jsonDecode(requests.last.body) as Map<String, Object?>;

  Map<String, Object?> messageJson({
    Object? id = 1,
    Object? convId = 42,
    Object? userId = 9,
    Object? content = '你好',
    Object? mine = 0,
    Object? recalled = 0,
  }) => {
    'id': id,
    'conv_id': convId,
    'user_id': userId,
    'to_user': 7,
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

  Map<String, Object?> conversationJson({
    Object? convId = 42,
    Object? unread = 2,
    Object? content = '在吗',
  }) => {
    'conv_id': convId,
    'user': {
      'id': 9,
      'username': 'qiu',
      'nickname': '球球',
      'avatar': 'https://cdn/a.jpg',
      'tags': ['管理员'],
    },
    'last': messageJson(content: content),
    'last_time': '2026-12-06 22:56:26',
    'unread': unread,
    'first_unread_id': 5,
  };

  test('pm_conversations：第一页 GET，解析对方/最后一条/总未读', () async {
    final api = await apiWith({
      'pm_conversations': {
        'list': [
          conversationJson(),
          conversationJson(convId: 43, unread: 0, content: '拜拜'),
        ],
        'total_unread': 2,
      },
    });

    final page = await api.pmConversations();
    expect(page.totalUnread, 2);
    expect(page.list, hasLength(2));
    final first = page.list.first;
    expect(first.convId, 42);
    expect(first.peer.id, 9);
    expect(first.peer.displayName, '球球');
    expect(first.peer.tags, ['管理员']);
    expect(first.unread, 2);
    expect(first.last?.summary, '在吗');
    expect(requests.single.method, 'GET');
  });

  test('pm_conversations：第 2 页带 page/page_size', () async {
    final api = await apiWith({
      'pm_conversations': {'list': <Object?>[], 'total_unread': 0},
    });

    await api.pmConversations(page: 2, pageSize: 20);
    expect(requests.single.method, 'POST');
    expect(lastBody()['page'], 2);
    expect(lastBody()['page_size'], 20);
  });

  test('pm_messages：conv_id/before_id 进请求，other 与分页字段解析', () async {
    final api = await apiWith({
      'pm_messages': {
        'conv_id': 42,
        'other': {'id': 9, 'username': 'qiu', 'nickname': '球球', 'avatar': ''},
        'list': [
          messageJson(id: 4, mine: 1, userId: 7),
          messageJson(id: 5, recalled: 1, content: ''),
        ],
        'has_more_before': true,
        'unread': 1,
        'first_unread_id': 5,
        'my_id': 7,
      },
    });

    final page = await api.pmMessages(convId: 42, beforeId: 4);
    expect(lastBody()['conv_id'], 42);
    expect(lastBody()['before_id'], 4);
    expect(lastBody().containsKey('user_id'), isFalse);
    expect(page.convId, 42);
    expect(page.other?.displayName, '球球');
    expect(page.list.map((m) => m.id), [4, 5]);
    expect(page.list.first.mine, isTrue);
    expect(page.list.last.isRecalled, isTrue);
    expect(page.hasMoreBefore, isTrue);
    expect(page.unread, 1);
    expect(page.myId, 7);
  });

  test('pm_messages：还没会话时用 user_id 而不是 conv_id=0', () async {
    final api = await apiWith({
      'pm_messages': {
        'conv_id': 42,
        'list': <Object?>[],
        'has_more_before': false,
      },
    });

    final page = await api.pmMessages(userId: 9);
    expect(lastBody()['user_id'], 9);
    expect(lastBody().containsKey('conv_id'), isFalse);
    expect(page.convId, 42);
  });

  test('pm_read / pm_recall 参数', () async {
    final api = await apiWith({'pm_read': null, 'pm_recall': null});

    await api.pmRead(convId: 42, lastId: 5);
    expect(lastBody(), {'conv_id': 42, 'last_id': 5});

    await api.pmRead(convId: 42);
    expect(lastBody(), {'conv_id': 42});

    await api.pmRecall(77);
    expect(requests.last.url.queryParameters['action'], 'pm_recall');
    expect(lastBody(), {'id': 77});
  });
}
