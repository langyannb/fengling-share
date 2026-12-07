import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/pages/keepalive_guide.dart';

void main() {
  test('电池优化未开且没关过才显示提示条', () {
    expect(
      shouldShowKeepAliveBanner(dismissed: false, battery: false),
      isTrue,
    );
  });

  test('电池优化已开或用户关过都不显示', () {
    expect(
      shouldShowKeepAliveBanner(dismissed: false, battery: true),
      isFalse,
    );
    expect(
      shouldShowKeepAliveBanner(dismissed: true, battery: false),
      isFalse,
    );
    expect(
      shouldShowKeepAliveBanner(dismissed: true, battery: true),
      isFalse,
    );
  });
}
