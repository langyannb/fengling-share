import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/stagger_list.dart';
import 'package:fengling_share/src/design/tokens.dart';

Widget _wrap(Widget child) => MediaQuery(
  data: const MediaQueryData(),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  test('staggerDelay 只给首屏项计时', () {
    expect(staggerDelay(0), Duration.zero);
    expect(staggerDelay(1), const Duration(milliseconds: 40));
    expect(staggerDelay(2), const Duration(milliseconds: 80));
    expect(staggerDelay(9), const Duration(milliseconds: 360));
    expect(staggerDelay(10), Duration.zero, reason: '超出 animateCount 不再动画');
    expect(staggerDelay(-1), Duration.zero);
  });

  test('staggerDelay 支持自定义间隔与数量', () {
    expect(
      staggerDelay(
        2,
        animateCount: 3,
        interval: const Duration(milliseconds: 60),
      ),
      const Duration(milliseconds: 120),
    );
    expect(staggerDelay(3, animateCount: 3), Duration.zero);
  });

  test('staggerDuration 覆盖最后一个间隔加进场', () {
    expect(
      staggerDuration(animateCount: 3),
      const Duration(milliseconds: 80) + AppMotion.enter,
    );
    expect(staggerDuration(animateCount: 0), Duration.zero);
  });

  testWidgets('首帧是透明，进场完成后完全显示', (tester) async {
    await tester.pumpWidget(
      _wrap(const StaggerList(children: [Text('第一项'), Text('第二项')])),
    );

    double opacityOf(String text) => tester
        .widget<Opacity>(
          find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
        )
        .opacity;

    expect(opacityOf('第一项'), 0);
    expect(opacityOf('第二项'), 0);

    await tester.pump(AppMotion.enter);
    await tester.pump(AppMotion.stagger);
    expect(opacityOf('第一项'), 1);
    expect(opacityOf('第二项'), 1);
  });
}
