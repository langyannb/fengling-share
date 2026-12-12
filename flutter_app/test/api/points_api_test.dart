import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;

  Future<FenglingApi> apiWith(
    http.Response Function(http.Request request) handler,
  ) async {
    requests = [];
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      requests.add(request);
      return handler(request);
    });
    return FenglingApi(
      ApiClient(
        baseUrl: () => 'http://example.test/api.php',
        store: AuthStore(prefs),
        client: client,
      ),
    );
  }

  http.Response ok(Object? data) => http.Response(
    jsonEncode({'code': 0, 'msg': '', 'data': data}),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  test('GET /api/points：去掉 api.php 后拼 REST 路径，解析概览', () async {
    final api = await apiWith(
      (_) => ok({
        'balance': 120,
        'today_points': 5,
        'checked': true,
        'streak': 3,
        'rules': ['每日签到 +5', {'text': '连续 7 天额外 +20'}],
      }),
    );

    final summary = await api.pointsSummary();
    expect(summary.balance, 120);
    expect(summary.todayPoints, 5);
    expect(summary.checked, isTrue);
    expect(summary.streak, 3);
    expect(summary.rules, ['每日签到 +5', '连续 7 天额外 +20']);
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/api/points');
  });

  test('POST /api/points/checkin：空 body 也发 {}，解析奖励', () async {
    final api = await apiWith(
      (_) => ok({'earned': 5, 'balance': 125, 'streak': 4}),
    );

    final result = await api.pointsCheckin();
    expect(result.earned, 5);
    expect(result.balance, 125);
    expect(result.streak, 4);
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/points/checkin');
    expect(jsonDecode(requests.single.body), isEmpty);
  });

  test('GET /api/points/logs：page/pageSize 用驼峰查询参数', () async {
    final api = await apiWith(
      (_) => ok({
        'list': [
          {
            'type': 'checkin',
            'amount': 5,
            'balance_after': 125,
            'note': '每日签到',
            'created_at': '2026-12-11 20:00:00',
          },
        ],
        'total': 1,
        'page': 2,
        'pageSize': 20,
        'has_more': false,
      }),
    );

    final page = await api.pointsLogs(page: 2, pageSize: 20);
    expect(page.list.single.title, '每日签到');
    expect(page.list.single.amount, 5);
    expect(page.hasMore, isFalse);
    expect(requests.single.url.queryParameters['page'], '2');
    expect(requests.single.url.queryParameters['pageSize'], '20');
  });

  test('重复签到：code=1 抛业务错误，文案交给页面显示', () async {
    final api = await apiWith(
      (_) => http.Response(
        jsonEncode({'code': 1, 'msg': '今天已经签到过了', 'data': null}),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );

    await expectLater(
      api.pointsCheckin(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          '今天已经签到过了',
        ),
      ),
    );
  });

  test('GET /api/products：解析兑换与充值商品', () async {
    final api = await apiWith(
      (_) => ok({
        'items': [
          {
            'id': 1,
            'name': '10 次抽奖',
            'kind': 'exchange_quota',
            'points': 100,
            'quota': 10,
            'price_cents': 0,
            'price': '',
            'description': '兑换 10 次',
          },
          {
            'id': 2,
            'name': '500 积分',
            'kind': 'points_pack',
            'points': 500,
            'quota': 0,
            'price_cents': 500,
            'price': '5.00',
            'description': '',
          },
        ],
      }),
    );

    final products = await api.pointsProducts();
    expect(products, hasLength(2));
    expect(products.first.isExchange, isTrue);
    expect(products.first.quota, 10);
    expect(products.last.isPack, isTrue);
    expect(products.last.priceLabel, '¥5.00');
    expect(requests.single.url.path, '/api/products');
  });

  test('POST /api/exchange：product_id 走 JSON body', () async {
    final api = await apiWith((_) => ok(null));

    await api.pointsExchange(7);
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/exchange');
    expect(jsonDecode(requests.single.body)['product_id'], 7);
  });

  test('POST /api/orders 与订单状态/列表', () async {
    final api = await apiWith((request) {
      if (request.method == 'POST') {
        return ok({
          'order_no': 'A1',
          'money': 5,
          'points': 500,
          'mode': 'api',
          'qr': 'https://qr.example/a1',
          'pay_url': 'https://pay.example/x',
          'method': 'POST',
          'params': {'a': 'b'},
        });
      }
      if (request.url.path == '/api/orders/A1') {
        return ok({
          'order_no': 'A1',
          'status': 'paid',
          'money': 5,
          'points': 500,
          'created_at': '2026-12-11 21:00:00',
        });
      }
      return ok({
        'items': [
          {
            'order_no': 'A1',
            'status': 'paid',
            'money': 5,
            'points': 500,
            'created_at': '2026-12-11 21:00:00',
          },
        ],
        'total': 1,
        'page': 1,
        'pageSize': 20,
      });
    });

    final order = await api.pointsCreateOrder(
      productId: 2,
      payType: 'alipay',
    );
    expect(order.orderNo, 'A1');
    expect(order.mode, 'api');
    expect(order.qr, 'https://qr.example/a1');
    expect(order.payUrl, 'https://pay.example/x');
    expect(order.params['a'], 'b');
    expect(jsonDecode(requests.first.body)['pay_type'], 'alipay');

    final status = await api.pointsOrder('A1');
    expect(status.status, 'paid');

    final page = await api.pointsOrders();
    expect(page.list.single.statusLabel, '已支付');
    expect(page.list.single.money, 5);
  });

  test('POST /api/orders 自定义金额只带 amount_cents', () async {
    final api = await apiWith(
      (_) => ok({
        'order_no': 'A2',
        'money': 12.34,
        'points': 0,
        'pay_url': 'https://pay.example/y',
        'method': 'POST',
        'params': <String, Object?>{},
      }),
    );

    final order = await api.pointsCreateOrder(
      amountCents: 1234,
      payType: 'alipay',
    );
    expect(order.orderNo, 'A2');
    final body = jsonDecode(requests.single.body) as Map<String, Object?>;
    expect(body['amount_cents'], 1234);
    expect(body['pay_type'], 'alipay');
    expect(body.containsKey('product_id'), isFalse);
  });
}
