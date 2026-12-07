import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/comments/comment_controller.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

Map<String, Object?> _commentJson(int id, {int? rating = 5}) => {
  'id': id,
  'user_id': 7,
  'nickname': '浪颜',
  'avatar': '',
  'rating': rating,
  'content': '评论$id',
  'created_at': '2026-12-08 10:00:00',
};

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

  CommentsController controllerFor(FenglingApi api, {required bool signedIn}) =>
      CommentsController(
        api,
        appId: 1,
        signedIn: signedIn,
        myId: signedIn ? 7 : 0,
        myNickname: signedIn ? '浪颜' : '',
        myAvatar: '',
      );

  test('游客发表/删除直接返回提示，一个请求都不发', () async {
    final api = await apiWith({});
    final controller = controllerFor(api, signedIn: false);

    expect(await controller.submit(content: '好看', rating: 5), '登录后才能发表评论');
    expect(await controller.delete(1), '登录后才能删除评论');
    expect(requests, isEmpty);
    expect(controller.myComment, isNull);
  });

  test('游客刷新照常走公开的 comments 接口', () async {
    final api = await apiWith({
      'comments': {
        'list': [_commentJson(2)],
        'total': 1,
        'avg_rating': 5.0,
        'my_comment': null,
      },
    });
    final controller = controllerFor(api, signedIn: false);

    await controller.refresh();

    expect(requests.single.url.queryParameters['action'], 'comments');
    expect(controller.items.single.id, 2);
    expect(controller.avgRating, 5);
    expect(controller.myComment, isNull);
  });

  test('登录发表后本地插到最前，再用服务端分页校正', () async {
    final api = await apiWith({
      'comment_add': {'id': 3},
      'comments': {
        'list': [_commentJson(3), _commentJson(2)],
        'total': 2,
        'avg_rating': 4.5,
        'my_comment': _commentJson(3),
      },
    });
    final controller = controllerFor(api, signedIn: true);

    final error = await controller.submit(content: '  好看  ', rating: 5);

    expect(error, isNull);
    expect(requests.first.url.queryParameters['action'], 'comment_add');
    expect(Map<String, Object?>.from(jsonDecode(requests.first.body) as Map), {
      'app_id': 1,
      'content': '好看',
      'rating': 5,
    });
    expect(controller.items.map((c) => c.id), [3, 2]);
    expect(controller.items.first.content, '评论3', reason: '以服务端分页为准');
    expect(controller.myComment?.id, 3);
    expect(controller.avgRating, 4.5);
    expect(controller.submitting, isFalse);
  });

  test('不评分提交时不带 rating 字段', () async {
    final api = await apiWith({
      'comment_add': {'id': 9},
      'comments': {
        'list': [_commentJson(9, rating: null)],
        'total': 1,
        'avg_rating': 0,
        'my_comment': _commentJson(9, rating: null),
      },
    });
    final controller = controllerFor(api, signedIn: true);

    await controller.submit(content: '只评论不评分', rating: null);

    final body = Map<String, Object?>.from(
      jsonDecode(requests.first.body) as Map,
    );
    expect(body.containsKey('rating'), isFalse);
    expect(controller.avgRating, 0);
    expect(controller.items.single.rating, isNull);
  });

  test('空白内容不发请求', () async {
    final api = await apiWith({});
    final controller = controllerFor(api, signedIn: true);

    expect(await controller.submit(content: '   ', rating: 5), '先写点内容再发表');
    expect(requests, isEmpty);
  });
}
