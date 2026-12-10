import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/social/lottery_controller.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

Map<String, Object?> _info({
  int enabled = 1,
  int quota = 1,
  int perUserLimit = 5,
  int dailyLimit = 0,
  int todayLeft = 5,
  int weekLimit = 0,
  int weekLeft = 5,
  int cooldownLeft = 0,
}) => {
  'enabled': enabled,
  'title': '免费抽卡密',
  'content': '活动说明',
  'per_user_limit': perUserLimit,
  'my_quota': quota,
  'my_drawn': 0,
  'daily_limit': dailyLimit,
  'my_today_left': todayLeft,
  'week_limit': weekLimit,
  'my_week_left': weekLeft,
  'cooldown_seconds': 0,
  'cooldown_left': cooldownLeft,
  'success_text': '',
  'empty_text': '奖品已抽完, 请稍后再来',
  'prizes': const [],
  'window': {
    'open': true,
    'reason': 'open',
    'reason_text': '',
    'text': '',
    'my_allowed': true,
  },
};

Map<String, Object?> _result({String code = 'GY-1234'}) => {
  'draw_id': 11,
  'prize_id': 3,
  'prize_name': '天卡',
  'card_type': '天卡',
  'code': code,
  'left': 9,
  'my_today_left': 4,
  'my_week_left': 4,
  'cooldown_seconds': 0,
  'cooldown_left': 0,
};

Map<String, Object?> _records(int n) => {
  'list': [
    for (var i = 1; i <= n; i++)
      {
        'id': i,
        'prize_id': 3,
        'prize_name': '天卡',
        'card_type': '天卡',
        'code': 'GY-$i',
        'created_at': '2026-12-06 10:00:00',
      },
  ],
  'total': n,
  'page': 1,
  'page_size': 20,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;

  Future<FenglingApi> apiWith(
    Map<String, Object?> info, {
    Map<String, Object?>? drawData,
    int drawCode = 0,
    String drawMessage = '',
    bool drawNetworkError = false,
  }) async {
    requests = [];
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      final action = request.url.queryParameters['action'];
      if (action == 'lottery_draw' && drawNetworkError) {
        throw http.ClientException('boom');
      }
      if (action == 'lottery_draw') {
        return http.Response(
          jsonEncode({'code': drawCode, 'msg': drawMessage, 'data': drawData}),
          drawCode == 0 ? 200 : 400,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      final data = switch (action) {
        'lottery_info' => info,
        'lottery_records' => _records(0),
        _ => null,
      };
      return http.Response(
        jsonEncode({'code': 0, 'msg': '', 'data': data}),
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

  test('次数不足：不发 requests，按钮状态给明确获取方式', () async {
    final api = await apiWith(_info(quota: 0, perUserLimit: 1));
    final controller = LotteryController(api);
    await controller.load();

    expect(controller.canDraw, isFalse);
    expect(controller.blockReason(), contains('抽奖次数已用完'));
    expect(await controller.draw(), isFalse);
    expect(controller.phase, LotteryPhase.idle);
    expect(controller.notice, contains('抽奖次数已用完'));
    expect(
      requests.any((r) => r.url.queryParameters['action'] == 'lottery_draw'),
      isFalse,
    );
  });

  test('成功：请求后进入 spinning，动画结束前不暴露结果', () async {
    final api = await apiWith(_info(), drawData: _result());
    final controller = LotteryController(api);
    await controller.load();

    expect(await controller.draw(), isTrue);
    expect(controller.phase, LotteryPhase.spinning);
    expect(controller.result, isNull, reason: '动画没结束不能显示结果');
    expect(controller.notice, isNull);

    controller.reveal();
    expect(controller.phase, LotteryPhase.revealed);
    expect(controller.result?.code, 'GY-1234');
    expect(controller.result?.prizeName, '天卡');

    // 重复 reveal 不覆盖已揭晓结果。
    controller.reveal();
    expect(controller.result?.drawId, 11);
  });

  test('揭晓后还能再抽一次，按钮不因结果卡死', () async {
    final api = await apiWith(_info(), drawData: _result());
    final controller = LotteryController(api);
    await controller.load();

    expect(await controller.draw(), isTrue);
    controller.reveal();
    expect(controller.phase, LotteryPhase.revealed);
    expect(controller.canDraw, isTrue);
  });

  test('服务端失败（次数用完/奖品发完）进入 idle 并保留文案', () async {
    final api = await apiWith(_info(), drawCode: 1, drawMessage: '你的抽奖次数已用完');
    final controller = LotteryController(api);
    await controller.load();

    expect(await controller.draw(), isFalse);
    expect(controller.phase, LotteryPhase.idle);
    expect(controller.result, isNull);
    expect(controller.notice, '你的抽奖次数已用完');
  });

  test('网络错误进入 idle，文案是用户可读的提示', () async {
    final api = await apiWith(_info(), drawNetworkError: true);
    final controller = LotteryController(api);
    await controller.load();

    expect(await controller.draw(), isFalse);
    expect(controller.phase, LotteryPhase.idle);
    expect(controller.result, isNull);
    expect(controller.notice, contains('网络异常'));
  });

  test('抽奖请求必须 POST，不能走 GET', () async {
    final api = await apiWith(_info(), drawData: _result());
    final controller = LotteryController(api);
    await controller.load();
    await controller.draw();

    final draw = requests.last;
    expect(draw.method, 'POST');
    expect(draw.url.queryParameters['action'], 'lottery_draw');
    expect(draw.body, '{}');
  });
}
