import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/models/parsers.dart';

void main() {
  test('Category：id/parent_id/sort_order 数字和字符串都能解析', () {
    final fromInt = parseCategory(<String, dynamic>{
      'id': 12,
      'parent_id': 0,
      'name': '工具',
      'color': '#fff',
      'icon': '',
      'sort_order': 3,
      'created_at': '2026-01-01 00:00:00',
    });
    final fromString = parseCategory(<String, dynamic>{
      'id': '12',
      'parent_id': '0',
      'name': '工具',
      'color': '#fff',
      'icon': '',
      'sort_order': '3',
      'created_at': '2026-01-01 00:00:00',
    });

    expect(fromInt, fromString);
    expect(fromString.id, 12);
    expect(fromString.parentId, 0);
    expect(fromString.sortOrder, 3);
  });

  test('AppItem：category_id 可为 null/字符串，is_active 兼容 bool', () {
    final app = parseAppItem(<String, dynamic>{
      'id': 7,
      'category_id': '3',
      'name': '风铃',
      'icon': '',
      'version': '1.0',
      'description': null,
      'screenshots': 'a.png,b.png',
      'is_active': true,
      'sort_order': '9',
      'rating': '4.5',
      'new_until': null,
      'category_name': null,
      'category_color': null,
      'pack_id': null,
    });

    expect(app.categoryId, 3);
    expect(app.screenshots, ['a.png', 'b.png']);
    expect(app.isActive, 1);
    expect(app.sortOrder, 9);
    expect(app.rating, 4.5);
    expect(app.description, isNull);
    expect(app.categoryName, isNull);
    expect(app.packId, isNull);
    expect(app.apkUrl, isNull);

    // 后端补上 apk_url 后，列表行会自动拿到直链、按钮从「获取」变回「安装」。
    final withApk = parseAppItem(<String, dynamic>{
      'id': 9,
      'apk_url': 'https://cdn.example.test/app.apk',
    });
    expect(withApk.apkUrl, 'https://cdn.example.test/app.apk');

    final uncategorized = parseAppItem(<String, dynamic>{
      'id': '8',
      'category_id': null,
      'screenshots': <Object?>[],
    });
    expect(uncategorized.id, 8);
    expect(uncategorized.categoryId, isNull);
  });

  test('Banner/PanLink：未确定字段按字符串或数字都能解析', () {
    final banner = parseBanner(<String, dynamic>{
      'id': 1,
      'app_id': null,
      'sort_order': '2',
      'is_active': '1',
      'app_name': null,
    });
    expect(banner.id, 1);
    expect(banner.appId, isNull);
    expect(banner.sortOrder, 2);
    expect(banner.isActive, 1);

    final link = parsePanLink(<String, dynamic>{
      'id': '9',
      'pan_type': 'uc',
      'label': 'UC',
      'url': 'https://example.com',
      'password': 'abcd',
    });
    expect(link.id, 9);
    expect(link.password, 'abcd');
  });

  test('User：tags 数组和逗号字符串都认，email_verified 兼容 bool', () {
    final user = parseUser(<String, dynamic>{
      'id': 1,
      'email_verified': true,
      'tags': '防骗, 官方',
      'role': '',
    });

    expect(user.emailVerified, 1);
    expect(user.tags, ['防骗', '官方']);
    expect(user.role, 'user');
  });

  test('Contributor：app_names 缺失时为空列表', () {
    final contributor = parseContributor(<String, dynamic>{'id': 2});
    expect(contributor.id, 2);
    expect(contributor.appNames, isEmpty);
  });

  test('VersionInfo：没有 apks 时是 null，有 apks 时逐项解析', () {
    final without = parseVersionInfo(<String, dynamic>{
      'version': '1.1.29',
      'url': 'https://example.test/app.apk',
    });
    expect(without.apks, isNull);

    final withApks = parseVersionInfo(<String, dynamic>{
      'version': '1.1.30',
      'url': 'https://example.test/arm64.apk',
      'apks': [
        {
          'abi': 'arm64-v8a',
          'url': 'https://example.test/arm64.apk',
          'size': 21533495,
          'sha256': 'ABC',
        },
        {
          'abi': 'armeabi-v7a',
          'url': 'https://example.test/armv7.apk',
          'size': '19415603',
        },
      ],
    });
    expect(withApks.apks, hasLength(2));
    expect(withApks.apks![0].abi, 'arm64-v8a');
    expect(withApks.apks![0].size, 21533495);
    expect(withApks.apks![0].sha256, 'ABC');
    expect(withApks.apks![1].size, 19415603);
    expect(withApks.apks![1].sha256, isNull);
  });

  test('VersionInfo：空 apks 保留为空列表，不是 null', () {
    final info = parseVersionInfo(<String, dynamic>{
      'version': '1.1.30',
      'url': 'https://example.test/app.apk',
      'apks': <dynamic>[],
    });
    expect(info.apks, isEmpty);
    expect(info.apks, isNotNull);
  });
}
