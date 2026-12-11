import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/update/version_check.dart';

void main() {
  test('逐段比较：1.1.29 < 1.1.30 < 1.2.0', () {
    expect(compareVersions('1.1.29', '1.1.30'), -1);
    expect(compareVersions('1.1.30', '1.2.0'), -1);
    expect(compareVersions('1.2.0', '1.1.30'), 1);
    expect(compareVersions('1.1.29', '1.1.29'), 0);
  });

  test('段数不同时缺的段按 0', () {
    expect(compareVersions('1.1', '1.1.0'), 0);
    expect(compareVersions('1.1.1', '1.1'), 1);
    expect(compareVersions('2', '1.99.99'), 1);
  });

  test('数字按数值比，不按字符串比', () {
    expect(compareVersions('1.1.9', '1.1.10'), -1);
    expect(compareVersions('1.10.0', '1.9.0'), 1);
  });

  test('允许 v 前缀与段尾后缀', () {
    expect(compareVersions('v1.2.0', '1.1.29'), 1);
    expect(compareVersions('1.2.0-beta', '1.2.0'), 0);
  });

  test('isNewerVersion 只在服务端更新时提示', () {
    expect(isNewerVersion(latest: '1.1.30', current: '1.1.29'), isTrue);
    expect(isNewerVersion(latest: '1.2.0', current: '1.1.29'), isTrue);
    expect(isNewerVersion(latest: '1.1.29', current: '1.1.29'), isFalse);
    expect(isNewerVersion(latest: '1.1.28', current: '1.1.29'), isFalse);
    expect(isNewerVersion(latest: '', current: '1.1.29'), isFalse);
    expect(isNewerVersion(latest: '   ', current: '1.1.29'), isFalse);
  });
}
