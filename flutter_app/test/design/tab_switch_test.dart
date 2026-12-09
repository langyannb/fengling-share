import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/components/tab_switch.dart';

Widget _host({required int index}) => Directionality(
  textDirection: TextDirection.ltr,
  child: TabSwitch(
    index: index,
    children: const [Text('第一页'), Text('第二页'), Text('第三页')],
  ),
);

List<AnimatedSlide> _slides(WidgetTester tester) =>
    tester.widgetList<AnimatedSlide>(find.byType(AnimatedSlide)).toList();

void main() {
  testWidgets('按格数横向平移，当前页停在 0', (tester) async {
    await tester.pumpWidget(_host(index: 1));
    await tester.pumpAndSettle();

    final offsets = _slides(tester).map((slide) => slide.offset.dx).toList();
    expect(offsets, [-1.0, 0.0, 1.0]);
  });

  testWidgets('换 tab 后位移目标跟着走', (tester) async {
    await tester.pumpWidget(_host(index: 0));
    await tester.pumpAndSettle();
    expect(_slides(tester).map((slide) => slide.offset.dx), [0.0, 1.0, 2.0]);

    await tester.pumpWidget(_host(index: 2));
    await tester.pumpAndSettle();
    expect(_slides(tester).map((slide) => slide.offset.dx), [-2.0, -1.0, 0.0]);
  });
}
