import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/app_download_action.dart';
import 'package:fengling_share/src/models/app_item.dart';

AppItem _app({String? apkUrl}) => AppItem(
  id: 7,
  categoryId: 3,
  name: '应用',
  icon: '',
  version: '1.0.0',
  description: null,
  screenshots: const [],
  contributorQq: null,
  packageName: 'com.test.app',
  apkUrl: apkUrl,
  downloadCount: 0,
  rating: 0,
  sortOrder: 0,
  isActive: 1,
  createdAt: '',
  updatedAt: '',
  packId: null,
  isTop: 0,
  isFeatured: 0,
  releaseDate: '',
  isNew: 0,
  newUntil: null,
  categoryName: null,
  categoryColor: null,
);

void main() {
  group('directApkUrl', () {
    test('列表项带 .apk 直链时原样返回', () {
      expect(
        directApkUrl(_app(apkUrl: 'https://cdn.example.test/app.apk')),
        'https://cdn.example.test/app.apk',
      );
    });

    test('没有 apk_url 就没有直链（站点现在的全部情况）', () {
      expect(directApkUrl(_app()), isNull);
      expect(directApkUrl(_app(apkUrl: '')), isNull);
      expect(directApkUrl(_app(apkUrl: '   ')), isNull);
    });

    test('不是 .apk 的地址不当直链，按钮仍走「获取」', () {
      expect(
        directApkUrl(_app(apkUrl: 'https://pan.example.test/s/abc')),
        isNull,
      );
      expect(
        directApkUrl(_app(apkUrl: 'https://cdn.example.test/app.apks')),
        isNull,
      );
    });
  });
}
