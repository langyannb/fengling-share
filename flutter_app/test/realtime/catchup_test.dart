import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/realtime/catchup.dart';
import 'package:fengling_share/src/realtime/ws_protocol.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  http.Response envelope(Object? data) => http.Response(
        jsonEncode({'code': 0, 'msg': '', 'data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Future<ApiClient> apiWith(
    Future<http.Response> Function(http.Request request) handler,
  ) async {
    SharedPreferences.setMockInitialValues({AuthStore.keyToken: 'tok'});
    final prefs = await SharedPreferences.getInstance();
    return ApiClient(
      baseUrl: () => 'http://example.test/api.php',
      store: AuthStore(prefs),
      client: MockClient(handler),
    );
  }

  test('找出有新消息的会话和群，按 after_id 补拉', () async {
    final requests = <String, Map<String, dynamic>>{};
    final order = <String>[];
    final api = await apiWith((request) async {
      final action = request.url.queryParameters['action'] ?? '';
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      order.add(action);
      requests['$action:${body['conv_id'] ?? body['group_id'] ?? ''}'] = body;

      switch (action) {
        case 'pm_conversations':
          return envelope({
            'list': [
              {
                'conv_id': 3,
                'user': {'id': 9, 'nickname': '阿三', 'username': 'san'},
                'last': {'id': 12},
              },
              {
                // 没有比游标更新的消息：不该再发 pm_messages
                'conv_id': 4,
                'user': {'id': 8},
                'last': {'id': 5},
              },
            ],
          });
        case 'pm_messages':
          expect(body['conv_id'], 3);
          expect(body['after_id'], 10);
          expect(body['limit'], 50);
          return envelope({
            'list': [
              {
                'id': 11,
                'conv_id': 3,
                'user_id': 5,
                'mine': 1,
                'content': '我自己发的',
              },
              {
                'id': 12,
                'conv_id': 3,
                'user_id': 9,
                'mine': 0,
                'content': '漏掉的',
                'image': '',
                'msg_type': '',
                'created_at': '2026-12-06 10:00:00',
              },
            ],
          });
        case 'social_groups':
          return envelope({
            'list': [
              {
                'id': 7,
                'name': '风铃群',
                'is_member': 1,
                'muted': 1,
                'last_message': {'id': 20},
              },
              {
                'id': 8,
                'name': '没加入的群',
                'is_member': 0,
                'last_message': {'id': 30},
              },
            ],
          });
        case 'social_messages':
          expect(body['group_id'], 7);
          expect(body['after_id'], 9);
          return envelope({
            'my_id': 5,
            'list': [
              {
                'id': 19,
                'group_id': 7,
                'group_name': '风铃群',
                'user_id': 9,
                'nickname': '阿三',
                'content': '早',
                'at': <int>[],
              },
              {
                'id': 20,
                'group_id': 7,
                'group_name': '风铃群',
                'user_id': 9,
                'nickname': '阿三',
                'content': '@你',
                'at': [5],
              },
            ],
          });
      }
      throw StateError('未预期的 action: $action');
    });

    final result = await HttpCatchUpSource(api)
        .missing(pmId: 10, groupId: 9);

    expect(order, [
      'pm_conversations',
      'pm_messages',
      'social_groups',
      'social_messages',
    ]);
    expect(requests['pm_messages:3']!['limit'], 50);

    final pm = result.events.whereType<PmMessageEvent>().toList();
    expect(pm, hasLength(1), reason: '自己发的不补拉');
    expect(pm.single.id, 12);
    expect(pm.single.nickname, '阿三', reason: 'HTTP 行没有 nickname，用会话对方补上');

    final groups = result.events.whereType<GroupMessageEvent>().toList();
    expect(groups.map((e) => e.id), [19, 20]);
    expect(groups.last.atMe, isTrue);
    expect(groups.last.atAll, isFalse);
    expect(groups.last.muted, isTrue, reason: '免打扰状态来自群列表');
    expect(groups.last.groupName, '风铃群');

    expect(result.pmMaxId, 12, reason: '自己发的 11 也要推进游标');
    expect(result.groupMaxId, 20);
  });

  test('没有更新的会话/群时只发两个列表请求', () async {
    final order = <String>[];
    final api = await apiWith((request) async {
      final action = request.url.queryParameters['action'] ?? '';
      order.add(action);
      if (action == 'pm_conversations') {
        return envelope({
          'list': [
            {'conv_id': 3, 'last': {'id': 10}},
          ],
        });
      }
      if (action == 'social_groups') {
        return envelope({
          'list': [
            {
              'id': 7,
              'is_member': 1,
              'last_message': {'id': 9},
            },
          ],
        });
      }
      throw StateError('不该请求 $action');
    });

    final result = await HttpCatchUpSource(api).missing(pmId: 10, groupId: 9);
    expect(result.events, isEmpty);
    expect(result.pmMaxId, 0);
    expect(result.groupMaxId, 0);
    expect(order, ['pm_conversations', 'social_groups']);
  });

  test('积压超过一页时按 after_id 翻页', () async {
    final afterIds = <int>[];
    final api = await apiWith((request) async {
      final action = request.url.queryParameters['action'] ?? '';
      if (action == 'pm_conversations') {
        return envelope({
          'list': [
            {
              'conv_id': 3,
              'user': {'id': 9, 'nickname': '阿三'},
              'last': {'id': 13},
            },
          ],
        });
      }
      if (action == 'pm_messages') {
        final after = (jsonDecode(request.body) as Map)['after_id'] as int;
        afterIds.add(after);
        // 第一页满（2 条），第二页只剩 1 条 -> 停
        if (after == 10) {
          return envelope({
            'list': [
              {'id': 11, 'conv_id': 3, 'user_id': 9, 'mine': 0, 'content': 'a'},
              {'id': 12, 'conv_id': 3, 'user_id': 9, 'mine': 0, 'content': 'b'},
            ],
          });
        }
        return envelope({
          'list': [
            {'id': 13, 'conv_id': 3, 'user_id': 9, 'mine': 0, 'content': 'c'},
          ],
        });
      }
      if (action == 'social_groups') return envelope({'list': <Object>[]});
      throw StateError('未预期 $action');
    });

    final result = await HttpCatchUpSource(api, pageSize: 2)
        .missing(pmId: 10, groupId: 0);

    expect(afterIds, [10, 12]);
    expect(result.events.whereType<PmMessageEvent>().map((e) => e.id), [11, 12, 13]);
    expect(result.pmMaxId, 13);
  });

  test('已撤回/自己发的消息不产出事件，但游标照样推进', () async {
    final api = await apiWith((request) async {
      final action = request.url.queryParameters['action'] ?? '';
      if (action == 'pm_conversations') {
        return envelope({
          'list': [
            {'conv_id': 3, 'user': {'id': 9}, 'last': {'id': 12}},
          ],
        });
      }
      if (action == 'pm_messages') {
        return envelope({
          'list': [
            {'id': 11, 'conv_id': 3, 'user_id': 5, 'mine': 1, 'content': '我'},
            {'id': 12, 'conv_id': 3, 'user_id': 9, 'mine': 0, 'is_recalled': 1},
          ],
        });
      }
      if (action == 'social_groups') return envelope({'list': <Object>[]});
      throw StateError('未预期 $action');
    });

    final result = await HttpCatchUpSource(api).missing(pmId: 10, groupId: 0);
    expect(result.events, isEmpty);
    expect(result.pmMaxId, 12);
  });

  test('返回形状不对（data 不是 {list:[]}）时当空结果，不抛异常', () async {
    final api = await apiWith((request) async {
      final action = request.url.queryParameters['action'] ?? '';
      if (action == 'pm_conversations') return envelope(<Object?>[]);
      if (action == 'social_groups') return envelope({'list': 'bad'});
      throw StateError('不该请求 $action');
    });
    final result = await HttpCatchUpSource(api).missing(pmId: 10, groupId: 9);
    expect(result.events, isEmpty);
  });
}
