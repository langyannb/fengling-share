import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/browse/browse_providers.dart';
import 'package:fengling_share/src/models/parsers.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/realtime/realtime_providers.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> requests;

  Future<ProviderContainer> containerWith(
    Map<String, Object?> dataByAction,
  ) async {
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
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => prefs),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: () => 'http://example.test/api.php',
            store: AuthStore(prefs),
            client: client,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Map<String, Object?> feedData() => {
        'banners': [
          {
            'id': 1,
            'image': '',
            'title': '轮播',
            'app_id': 7,
            'url': '',
            'sort_order': 0,
            'is_active': 1,
            'created_at': '',
            'app_name': '风铃',
          },
        ],
        'categories': [
          {
            'id': 3,
            'parent_id': 0,
            'name': '工具',
            'color': '',
            'icon': '',
            'sort_order': 1,
            'created_at': '',
          },
          {
            'id': 4,
            'parent_id': 3,
            'name': '系统',
            'color': '',
            'icon': '',
            'sort_order': 1,
            'created_at': '',
          },
        ],
        'apps': [
          {'id': 7, 'name': '风铃', 'screenshots': <Object?>[]},
        ],
      };

  test('homeFeedProvider 三态：loading → data', () async {
    final container = await containerWith(feedData());
    final sub = container.listen(homeFeedProvider, (_, _) {});

    expect(sub.read().isLoading, isTrue);
    expect(sub.read().hasValue, isFalse);

    final feed = await container.read(homeFeedProvider.future);

    expect(sub.read().isLoading, isFalse);
    expect(sub.read().hasValue, isTrue);
    expect(feed.banners.single.title, '轮播');
    expect(feed.categories, hasLength(2));
    expect(feed.apps.single.id, 7);
  });

  /// 错误态不靠 `provider.future`：那条 future 在错误分支的完成时机不适合当
  /// 断言依据（测试里出现过一直 pending 到超时）。直接等状态离开 loading。
  Future<AsyncValue<HomeFeed>> settle(ProviderContainer container) async {
    final sub = container.listen(homeFeedProvider, (_, _) {});
    for (var i = 0; i < 100 && sub.read().isLoading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return sub.read();
  }

  test('homeFeedProvider 三态：接口 data 为 null → error', () async {
    final container = await containerWith(<String, Object?>{});

    final state = await settle(container);

    expect(state.isLoading, isFalse, reason: 'provider 一直停在 loading：$state');
    expect(state.hasError, isTrue, reason: 'state=$state');
    expect(state.error, isA<ApiException>());
  });

  test('forceError 开关：接口正常也强制进错误态', () async {
    final container = await containerWith(feedData());
    container.read(forceErrorProvider.notifier).enabled = true;

    final state = await settle(container);

    expect(state.hasError, isTrue, reason: 'state=$state');
    expect(
      (state.error as ApiException).message,
      contains('DEBUG_FORCE_ERROR'),
    );
  });

  test('appsProvider：按 AppsQuery 转发参数，同值 query 命中同一个 provider', () async {
    final container = await containerWith({
      'apps': [
        {'id': 7, 'name': '风铃', 'screenshots': <Object?>[]},
      ],
    });

    final result = await container.read(
      appsProvider(const AppsQuery(categoryId: 3, keyword: ' 风铃 ')).future,
    );

    expect(result.single.name, '风铃');
    final body = requests.first.body;
    expect(body, contains('"category_id":3'));
    expect(body, contains('"keyword":"风铃"'));

    // 等值 → 同一个 key，不会重复请求。
    expect(
      const AppsQuery(categoryId: 3, keyword: ' 风铃 '),
      const AppsQuery(categoryId: 3, keyword: ' 风铃 '),
    );
    await container.read(
      appsProvider(const AppsQuery(categoryId: 3, keyword: ' 风铃 ')).future,
    );
    expect(requests, hasLength(1));
  });

  test('AppsQuery.toParams：0 分类与空关键词不下发', () {
    expect(const AppsQuery().toParams(), isEmpty);
    expect(const AppsQuery(keyword: '   ').toParams(), isEmpty);
    expect(const AppsQuery(categoryId: 5).toParams(), {'category_id': 5});
  });

  test('appDetailProvider：对象解析进 AsyncData，缺字段不抛异常', () async {
    final container = await containerWith({
      'app_detail': {
        'id': 9,
        'name': '整合包',
        'screenshots': <Object?>[],
        'pan_links': [
          {'id': 31, 'pan_type': 'uc', 'label': '', 'url': '', 'password': '1'},
        ],
        'pack_items': <Object?>[],
        'parent_pack': null,
      },
    });

    final detail = await container.read(appDetailProvider(9).future);

    expect(detail.app.name, '整合包');
    expect(detail.panLinks.single.id, 31);
    expect(detail.parentPack, isNull);
  });

  test('分类树：顶级与子分类按 parent_id 分开', () {
    final all = [
      parseCategory({'id': 1, 'parent_id': 0, 'name': '工具'}),
      parseCategory({'id': 2, 'parent_id': 1, 'name': '系统'}),
      parseCategory({'id': 3, 'parent_id': 0, 'name': '游戏'}),
    ];

    expect(topCategories(all).map((c) => c.id), [1, 3]);
    expect(childrenOf(all, 1).map((c) => c.id), [2]);
    expect(childrenOf(all, 3), isEmpty);
  });
}
