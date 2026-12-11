import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/browse/browse_providers.dart';
import 'package:fengling_share/src/browse/catalog.dart';
import 'package:fengling_share/src/models/app_item.dart';
import 'package:fengling_share/src/models/category.dart';

AppItem _app(
  int id, {
  int? categoryId,
  String name = '应用',
  int isFeatured = 0,
  int isNew = 0,
  String version = '1.0.0',
  int downloads = 0,
}) => AppItem(
  id: id,
  categoryId: categoryId,
  name: name,
  icon: '',
  version: version,
  description: null,
  screenshots: const [],
  contributorQq: null,
  packageName: 'pkg$id',
  apkUrl: null,
  downloadCount: downloads,
  rating: 0,
  sortOrder: 0,
  isActive: 1,
  createdAt: '',
  updatedAt: '',
  packId: null,
  isTop: 0,
  isFeatured: isFeatured,
  releaseDate: '',
  isNew: isNew,
  newUntil: null,
  categoryName: null,
  categoryColor: null,
);

Category _category(int id, {int parentId = 0, String name = '分类'}) => Category(
  id: id,
  parentId: parentId,
  name: name,
  color: '#4C6FFF',
  icon: '',
  sortOrder: 0,
  createdAt: '',
);

void main() {
  group('featuredApps', () {
    test('只取 is_featured，保持服务端顺序', () {
      final apps = [
        _app(1, isFeatured: 1),
        _app(2),
        _app(3, isFeatured: 1),
        _app(4),
      ];
      expect(
        featuredApps(apps).map((app) => app.id),
        [1, 3],
      );
    });

    test('受 limit 限制，limit<=0 时为空', () {
      final apps = [for (var i = 0; i < 12; i++) _app(i, isFeatured: 1)];
      expect(featuredApps(apps, limit: 8), hasLength(8));
      expect(featuredApps(apps, limit: 0), isEmpty);
    });

    test('精选不会从「全部」里拿走条目', () {
      final apps = [for (var i = 0; i < 5; i++) _app(i, isFeatured: i.isEven ? 1 : 0)];
      final featured = featuredApps(apps).map((app) => app.id).toSet();
      expect(apps.length, 5);
      expect(apps.where((app) => featured.contains(app.id)), hasLength(3));
    });
  });

  group('categoryAppCounts', () {
    test('子分类计入父分类，空分类与 null 分类不计数', () {
      final categories = [
        _category(1, name: '影视'),
        _category(11, parentId: 1),
        _category(12, parentId: 1),
        _category(2, name: '工具'),
      ];
      final apps = [
        _app(1, categoryId: 11),
        _app(2, categoryId: 12),
        _app(3, categoryId: 2),
        _app(4),
      ];
      expect(categoryAppCounts(apps, categories), {1: 2, 2: 1});
    });

    test('分类 id 不在树里时按自己计，不会崩', () {
      final apps = [_app(1, categoryId: 99)];
      expect(categoryAppCounts(apps, [_category(1)]), {99: 1});
    });
  });

  group('分类树切换', () {
    final all = [
      _category(1),
      _category(11, parentId: 1),
      _category(12, parentId: 1),
      _category(2),
    ];

    test('只有一层树：顶级取 parent_id==0，子级取 parent_id 匹配', () {
      expect(topCategories(all).map((c) => c.id), [1, 2]);
      expect(childrenOf(all, 1).map((c) => c.id), [11, 12]);
      expect(childrenOf(all, 2), isEmpty);
    });

    test('查询分类：子分类优先，否则用顶级；0 是全部', () {
      expect(categoryQueryId(1, 12), 12);
      expect(categoryQueryId(1, 0), 1);
      expect(categoryQueryId(0, 0), 0);
    });
  });

  test('searchSuggestions：跳过与关键词同名的分类，最多取 max 个', () {
    final all = [
      _category(1, name: '影视'),
      _category(2, name: '工具'),
      _category(3, name: '游戏'),
    ];
    expect(searchSuggestions(all, '工具'), ['影视', '游戏']);
    expect(searchSuggestions(all, '不存在的词', max: 2), ['影视', '工具']);
    expect(searchSuggestions(all, '影视', max: 0), isEmpty);
  });

  test('空结果态：没有分类时没有建议词', () {
    expect(searchSuggestions(const [], '随便'), isEmpty);
  });

  test('downloadCountLabel：万位缩写，去掉多余的 .0', () {
    expect(downloadCountLabel(0), '0');
    expect(downloadCountLabel(9999), '9999');
    expect(downloadCountLabel(10000), '1万');
    expect(downloadCountLabel(10400), '1万');
    expect(downloadCountLabel(12345), '1.2万');
    expect(downloadCountLabel(120000), '12万');
  });

  test('appMetaLine：缺字段不占位，用 · 连接', () {
    expect(appMetaLine(_app(1, version: '', downloads: 0)), '');
    expect(appMetaLine(_app(1)), 'v1.0.0');
    expect(appMetaLine(_app(1, downloads: 12345)), 'v1.0.0 · 1.2万次下载');
  });

  test('categoryColor：解析 #RRGGBB / #AARRGGBB，失败回退', () {
    const fallback = Color(0xFF123456);
    expect(categoryColor('#4C6FFF', fallback), const Color(0xFF4C6FFF));
    expect(categoryColor('4C6FFF', fallback), const Color(0xFF4C6FFF));
    expect(categoryColor('#804C6FFF', fallback), const Color(0x804C6FFF));
    expect(categoryColor('', fallback), fallback);
    expect(categoryColor('#GGGGGG', fallback), fallback);
    expect(categoryColor('#12345', fallback), fallback);
  });
}
