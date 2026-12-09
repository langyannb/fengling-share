import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/format_count.dart';

void main() {
  test('formatCount 千分位与符号', () {
    expect(formatCount(0), '0');
    expect(formatCount(7), '7');
    expect(formatCount(999), '999');
    expect(formatCount(1000), '1,000');
    expect(formatCount(1234), '1,234');
    expect(formatCount(1234567), '1,234,567');
    expect(formatCount(-1234), '-1,234');
  });
}
