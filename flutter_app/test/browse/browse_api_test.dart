import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/api/fengling_api.dart';
import 'package:fengling_share/src/network/api_client.dart';
import 'package:fengling_share/src/network/api_exception.dart';
import 'package:fengling_share/src/storage/auth_store.dart';

/// M3 浏览链路用到的接口：顶层数组（banners/categories/apps）与对象（app_detail/
/// link_click），以及 data 为 null 的成功响应（harm_report）。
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

  test('banners / categories 的 data 是顶层数组', () async {
    final api = await apiWith({
      'banners': [
        {
          'id': 1,
          'image': 'https://cdn/banner.png',
          'title': '新版本',
          'app_id': null,
          'url': '',
          'sort_order': '2',
          'is_active': '1',
          'created_at': '2026-01-01 00:00:00',
          'app_name': null,
        },
      ],
      'categories': [
        {
          'id': '3',
          'parent_id': '0',
          'name': '工具',
          'color': '#4C6FFF',
          'icon': '',
          'sort_order': '1',
          'created_at': '2026-01-01 00:00:00',
        },
      ],
    });

    final banners = await api.banners();
    final categories = await api.categories();

    expect(banners, hasLength(1));
    expect(banners.single.title, '新版本');
    expect(banners.single.sortOrder, 2);
    expect(categories.single.id, 3);
    expect(categories.single.name, '工具');
  });

  test('apps：keyword 进请求，列表按数组解析', () async {
    final api = await apiWith({
      'apps': [
        {'id': 7, 'name': '风铃', 'screenshots': <Object?>[]},
      ],
    });

    final apps = await api.apps(
      params: const {'keyword': '风铃', 'category_id': 3},
    );

    expect(apps, hasLength(1));
    expect(apps.single.id, 7);
    expect(requests.single.method, 'POST');
    expect(requests.single.body, contains('keyword'));
    expect(requests.single.body, contains('风铃'));
  });

  test('apps：data 为 null 时不是空列表，而是 malformed', () async {
    final api = await apiWith({'apps': null});
    await expectLater(
      api.apps(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.malformed,
        ),
      ),
    );
  });

  test('app_detail：对象里嵌 pan_links / pack_items / parent_pack', () async {
    final api = await apiWith({
      'app_detail': {
        'id': '9',
        'category_id': 3,
        'name': '整合包',
        'icon': 'https://cdn/icon.png',
        'version': '2.0',
        'screenshots': ['https://cdn/1.png', 'https://cdn/2.png'],
        'download_count': '12',
        'rating': '4.5',
        'category_name': '工具',
        'pan_links': [
          {
            'id': '31',
            'pan_type': 'uc',
            'label': '',
            'url': 'https://fast.uc.cn/s/abc',
            'password': '9527',
          },
          {'id': 32, 'pan_type': 'baidu', 'label': '备份', 'url': '', 'password': ''},
        ],
        'pack_items': [
          {
            'id': 10,
            'name': '子项',
            'icon': '',
            'version': '1.1',
            'download_count': 5,
          },
        ],
        'parent_pack': {'id': '8', 'name': '父包', 'icon': ''},
      },
    });

    final detail = await api.appDetail(9);

    expect(detail.app.id, 9);
    expect(detail.app.version, '2.0');
    expect(detail.app.screenshots, hasLength(2));
    expect(detail.app.downloadCount, 12);
    expect(detail.panLinks, hasLength(2));
    expect(detail.panLinks.first.id, 31);
    expect(detail.panLinks.first.password, '9527');
    expect(detail.packItems.single.name, '子项');
    expect(detail.packItems.single.downloadCount, 5);
    expect(detail.parentPack?.id, 8);
    expect(requests.single.body, contains('"id":9'));
  });

  test('app_detail：缺省/空 parent_pack 与空数组都能解析', () async {
    final api = await apiWith({
      'app_detail': {
        'id': 11,
        'name': '独立软件',
        'screenshots': <Object?>[],
        'pan_links': <Object?>[],
        'pack_items': <Object?>[],
        'parent_pack': null,
      },
    });

    final detail = await api.appDetail(11);

    expect(detail.panLinks, isEmpty);
    expect(detail.packItems, isEmpty);
    expect(detail.parentPack, isNull);
  });

  test('link_click：url/password 都是字符串，password 是数字也转过来', () async {
    final api = await apiWith({
      'link_click': {'url': 'https://pan.example/s/1', 'password': 6677},
    });

    final target = await api.linkClick(31);

    expect(target.url, 'https://pan.example/s/1');
    expect(target.password, '6677');
    expect(requests.single.body, contains('"id":31'));
  });

  test('harm_report：data 为 null 的铁律走 none() 不报错', () async {
    final api = await apiWith({'harm_report': null});

    await api.harmReport(content: '链接失效', appId: 9, appName: '整合包');

    expect(requests.single.body, contains('链接失效'));
  });
}
