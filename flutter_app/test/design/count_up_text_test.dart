import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/count_up_text.dart';

Widget _wrap(Widget child) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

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

  testWidgets('数值变化时从 0 滚到目标值', (tester) async {
    await tester.pumpWidget(_wrap(const CountUpText(value: 1234)));
    expect(find.text('0'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('1,234'), findsOneWidget);
  });
}
