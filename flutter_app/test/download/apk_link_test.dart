import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/apk_link.dart';

void main() {
  test('只认 .apk 后缀，忽略 query 与大小写', () {
    expect(isApkLink('https://example.test/a.apk'), isTrue);
    expect(isApkLink('https://example.test/a.APK?sign=1&t=2'), isTrue);
    expect(isApkLink('https://example.test/a.apk#frag'), isTrue);
  });

  test('其它下载格式与网盘页面不算 APK 直链', () {
    expect(isApkLink('https://example.test/a.apks'), isFalse);
    expect(isApkLink('https://example.test/a.xapk'), isFalse);
    expect(isApkLink('https://example.test/a.zip'), isFalse);
    expect(isApkLink('https://pan.example.test/s/abc'), isFalse);
    expect(isApkLink('not a url'), isFalse);
    expect(isApkLink(''), isFalse);
  });

  test('文件名取最后一段并去掉非法字符', () {
    expect(
      apkFileNameFromUrl('https://example.test/dl/风铃%20分享.apk?x=1'),
      '风铃 分享.apk',
    );
    expect(
      apkFileNameFromUrl(
        'https://example.test/download?id=7',
        fallback: 'app.apk',
      ),
      'app.apk',
    );
    expect(apkFileNameFromUrl(''), 'download.apk');
  });
}
