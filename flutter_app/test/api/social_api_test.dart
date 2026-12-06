import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

/// M3c-1 群聊接口：群列表/群详情、消息游标分页、已读、发送、撤回、图片上传。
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

  Map<String, Object?> groupJson({
    Object? id = 8,
    Object? lastMessage,
    Object? unread = 3,
  }) => {
    'id': id,
    'name': 'Fury',
    'icon': 'https://cdn/icon.jpg',
    'description': '测试群',
    'notice': '',
    'member_count': '13',
    'is_member': 1,
    'message_count': 5,
    'sort_order': 0,
    'is_active': 1,
    'all_muted': 0,
    'muted': 0,
    'unread': unread,
    'first_unread_id': 100,
    'last_message': lastMessage,
    'last_time': '2026-12-06 22:56:26',
    'at_me': 0,
    'at_all': 0,
  };

  Map<String, Object?> messageJson({
    Object? id = 1,
    Object? content = '你好',
    Object? image = '',
    Object? recalled = 0,
    Object? at = const <int>[],
  }) => {
    'id': id,
    'group_id': 8,
    'group_name': 'Fury',
    'user_id': 27,
    'nickname': '球球',
    'avatar': '',
    'role': 'user',
    'tags': <String>[],
    'msg_type': '',
    'content': content,
    'image': image,
    'image_w': 800,
    'image_h': 600,
    'video': '',
    'video_w': 0,
    'video_h': 0,
    'video_duration': 0,
    'video_size': 0,
    'at': at,
    'quote_id': 0,
    'quote_nickname': '',
    'quote_content': '',
    'is_recalled': recalled,
    'created_at': '2026-12-06 22:56:26',
    'time_text': '22:56',
  };

  test('social_groups：data.list 解析，last_message 可为 null', () async {
    final api = await apiWith({
      'social_groups': {
        'list': [
          groupJson(
            lastMessage: {
              'id': 811,
              'user_id': 27,
              'nickname': '球球',
              'content': '球球加入了群聊',
              'image': '',
              'msg_type': 'system',
              'video': '',
              'created_at': '2026-12-06 22:56:26',
            },
          ),
          groupJson(id: 9, lastMessage: null),
        ],
      },
    });

    final groups = await api.socialGroups();
    expect(groups, hasLength(2));
    expect(groups.first.id, 8);
    expect(groups.first.memberCount, 13);
    expect(groups.first.unread, 3);
    expect(groups.first.joined, isTrue);
    expect(groups.first.lastMessage?.summary, '球球加入了群聊');
    expect(groups.last.lastMessage, isNull);
    expect(requests.single.method, 'GET');
  });

  test('social_groups：data.list 缺失时报 malformed', () async {
    final api = await apiWith({'social_groups': <String, Object?>{}});
    await expectLater(
      api.socialGroups(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.kind,
          'kind',
          ApiErrorKind.malformed,
        ),
      ),
    );
  });

  test('social_group：data.group 解析', () async {
    final api = await apiWith({
      'social_group': {
        'group': groupJson(),
        'notice': '公告',
        'admins': <Object?>[],
      },
    });
    final group = await api.socialGroup(8);
    expect(group.name, 'Fury');
    expect(lastBody()['id'], 8);
  });

  test('social_messages：before_id 进请求，分页字段与 my_id 解析', () async {
    final api = await apiWith({
      'social_messages': {
        'list': [
          messageJson(id: 5, content: '早'),
          messageJson(id: 6, content: '晚', at: [7]),
        ],
        'has_more': true,
        'has_more_before': false,
        'unread': 2,
        'first_unread_id': 6,
        'my_id': 7,
      },
    });

    final page = await api.socialMessages(
      groupId: 8,
      beforeId: 5,
      limit: 30,
    );
    expect(lastBody(), {
      'group_id': 8,
      'before_id': 5,
      'limit': 30,
    });
    expect(page.list.map((m) => m.id), [5, 6]);
    expect(page.list.last.atMe(7), isTrue);
    expect(page.hasMore, isTrue);
    expect(page.hasMoreBefore, isFalse);
    expect(page.unread, 2);
    expect(page.myId, 7);
  });

  test('social_read：last_id 进请求，回读真实已读位置', () async {
    final api = await apiWith({
      'social_read': {'ok': true, 'last_read_id': 6},
    });
    final lastRead = await api.socialRead(groupId: 8, lastId: 6);
    expect(lastRead, 6);
    expect(lastBody(), {'group_id': 8, 'last_id': 6});
  });

  test('social_send：client_msg_id 与图片尺寸进请求，回执解析', () async {
    final api = await apiWith({
      'social_send': {
        'id': 900,
        'at_all': 0,
        'quote_id': 0,
        'created_at': '2026-12-06 23:00:00',
      },
    });
    final sent = await api.socialSend(
      groupId: 8,
      clientMsgId: 'c-1',
      image: 'https://cdn/chat/a.jpg',
      imageW: 800,
      imageH: 600,
    );
    expect(lastBody(), {
      'group_id': 8,
      'client_msg_id': 'c-1',
      'image': 'https://cdn/chat/a.jpg',
      'image_w': 800,
      'image_h': 600,
    });
    expect(sent.id, 900);
    expect(sent.createdAt, '2026-12-06 23:00:00');
  });

  test('social_recall：id 进请求，成功 data 为 null', () async {
    final api = await apiWith({'social_recall': null});
    await api.socialRecall(900);
    expect(lastBody(), {'id': 900});
  });

  test('social_image_upload：multipart 字段 file，返回地址与尺寸', () async {
    final dir = await Directory.systemTemp.createTemp('social_upload_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);

    final api = await apiWith({
      'social_image_upload': {
        'url': 'https://cdn/chat/a.jpg',
        'width': 1600,
        'height': 1200,
      },
    });
    final uploaded = await api.socialImageUpload(file);
    expect(requests.single.method, 'POST');
    expect(
      requests.single.headers['content-type'],
      startsWith('multipart/form-data'),
    );
    expect(uploaded.url, 'https://cdn/chat/a.jpg');
    expect(uploaded.width, 1600);
    expect(uploaded.height, 1200);
  });
}
