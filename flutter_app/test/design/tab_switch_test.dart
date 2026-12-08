import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/components/tab_switch.dart';
import 'package:fengling_share/src/theme/theme_state.dart';

Widget _host(TabAnimation animation, {required int index}) => Directionality(
  textDirection: TextDirection.ltr,
  child: TabSwitchScope(
    animation: animation,
    child: TabSwitch(
      index: index,
      children: const [
        Text('第一页'),
        Text('第二页'),
        Text('第三页'),
      ],
    ),
  ),
);

List<AnimatedSlide> _slides(WidgetTester tester) =>
    tester.widgetList<AnimatedSlide>(find.byType(AnimatedSlide)).toList();

void main() {
  testWidgets('淡入：页面不位移，非当前页透明', (tester) async {
    await tester.pumpWidget(_host(TabAnimation.fade, index: 1));
    await tester.pumpAndSettle();

    expect(_slides(tester).map((slide) => slide.offset), everyElement(Offset.zero));
    final opacities = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .map((opacity) => opacity.opacity)
        .toList();
    expect(opacities, [0.0, 1.0, 0.0]);
  });

  testWidgets('滑动：按格数横向平移，当前页停在 0', (tester) async {
    await tester.pumpWidget(_host(TabAnimation.slide, index: 1));
    await tester.pumpAndSettle();

    final offsets = _slides(tester).map((slide) => slide.offset.dx).toList();
    expect(offsets, [-1.0, 0.0, 1.0]);
    // 滑动档不靠透明度藏页：离开视野靠的是整屏平移。
    final opacities = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .map((opacity) => opacity.opacity)
        .toList();
    expect(opacities, [1.0, 1.0, 1.0]);
  });

  testWidgets('换档再换 tab：位移目标跟着走', (tester) async {
    await tester.pumpWidget(_host(TabAnimation.slide, index: 0));
    await tester.pumpAndSettle();
    expect(_slides(tester).map((slide) => slide.offset.dx), [0.0, 1.0, 2.0]);

    await tester.pumpWidget(_host(TabAnimation.fade, index: 2));
    await tester.pumpAndSettle();
    expect(
      _slides(tester).map((slide) => slide.offset),
      everyElement(Offset.zero),
    );
    expect(
      tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .map((opacity) => opacity.opacity),
      [0.0, 0.0, 1.0],
    );
  });
}
