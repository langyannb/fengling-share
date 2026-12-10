import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

/// M3d-2 通知 / 抽奖接口与解析。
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

  final notificationJson = {
    'id': '7',
    'title': '恭喜抽中 天卡',
    'content': '你的卡密: GY-1234',
    'type': 'lottery',
    'link': '',
    'is_read': 0,
    'created_at': '2026-12-06 10:00:00',
  };

  test('notifications：分页、未读数、布尔 0/1 与字符串 id 都能解析', () async {
    final api = await apiWith({
      'notifications': {
        'list': [notificationJson],
        'total': '20',
        'unread': '3',
        'unread_by_type': {'lottery': 3},
        'page': '1',
        'page_size': '20',
      },
    });

    final page = await api.notifications(page: 1, pageSize: 20);

    expect(page.list.single.id, 7);
    expect(page.list.single.isRead, isFalse);
    expect(page.list.single.lotteryCode, 'GY-1234');
    expect(page.total, 20);
    expect(page.unread, 3);
    expect(page.unreadByType, {'lottery': 3});
    expect(requests.last.url.queryParameters['action'], 'notifications');
    expect(lastBody()['page'], 1);
    expect(lastBody()['page_size'], 20);
  });

  test('notification_read：全部已读走 all=1，返回剩余未读', () async {
    final api = await apiWith({
      'notification_read': {'ok': true, 'unread': '0'},
    });

    expect(await api.notificationRead(all: true), 0);
    expect(lastBody(), {'all': 1});

    await api.notificationRead(id: 9);
    expect(lastBody(), {'id': 9});
  });

  test('notification_delete：body 只带 id', () async {
    final api = await apiWith({
      'notification_delete': {'ok': true},
    });

    await api.notificationDelete(9);
    expect(requests.last.url.queryParameters['action'], 'notification_delete');
    expect(lastBody(), {'id': 9});
  });

  test('lottery_info：剩余次数、时段与奖项解析', () async {
    final api = await apiWith({
      'lottery_info': {
        'enabled': '1',
        'title': '免费抽卡密',
        'content': '活动说明',
        'per_user_limit': '5',
        'my_quota': '2',
        'my_drawn': '3',
        'daily_limit': 0,
        'my_today_left': '2',
        'week_limit': 0,
        'my_week_left': '2',
        'cooldown_left': 0,
        'success_text': '',
        'empty_text': '奖品已抽完',
        'prizes': [
          {'id': 3, 'name': '天卡', 'card_type': '天卡', 'left': 9, 'weight': 10},
        ],
        'window': {
          'open': 1,
          'reason': 'open',
          'reason_text': '',
          'text': '每天 19:30-20:00',
          'my_allowed': 1,
        },
      },
    });

    final info = await api.lotteryInfo();

    expect(info.enabled, 1);
    expect(info.myQuota, 2);
    expect(info.prizes.single.name, '天卡');
    expect(info.window?.open, isTrue);
    expect(info.window?.text, '每天 19:30-20:00');
  });

  test('lottery_draw：必须 POST，即使没有参数', () async {
    final api = await apiWith({
      'lottery_draw': {
        'draw_id': 11,
        'prize_id': 3,
        'prize_name': '天卡',
        'card_type': '天卡',
        'code': 'GY-1234',
        'left': 9,
        'my_today_left': 4,
        'my_week_left': 4,
        'cooldown_seconds': 0,
        'cooldown_left': 0,
      },
    });

    final result = await api.lotteryDraw();

    expect(result.code, 'GY-1234');
    expect(result.prizeName, '天卡');
    expect(requests.last.method, 'POST');
    expect(requests.last.body, '{}');
  });

  test('lottery_records：解析时间、奖项与可选状态', () async {
    final api = await apiWith({
      'lottery_records': {
        'list': [
          {
            'id': 1,
            'prize_id': 3,
            'prize_name': '天卡',
            'card_type': '天卡',
            'code': 'GY-1',
            'created_at': '2026-12-06 10:00:00',
            'status': 'unused',
          },
        ],
        'total': 1,
        'page': 1,
        'page_size': 20,
      },
    });

    final page = await api.lotteryRecords();

    expect(page.list.single.code, 'GY-1');
    expect(page.list.single.statusLabel, '未使用');
    expect(page.total, 1);
  });
}
