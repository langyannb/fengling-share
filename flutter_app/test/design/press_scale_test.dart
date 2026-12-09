import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/press_scale.dart';

double _scaleOf(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find
        .ancestor(
          of: find.byKey(const Key('press-target')),
          matching: find.byType(Transform),
        )
        .first,
  );
  final all = find.byType(Transform).evaluate().toList();
  debugPrint(
    'PS transforms ${all.map((e) => (e.widget as Transform).transform.getMaxScaleOnAxis()).toList()}',
  );
  return transform.transform.getMaxScaleOnAxis();
}

void main() {
  testWidgets('长按缩到 0.97、松手弹回，并吞掉这一次 tap', (tester) async {
    var taps = 0;
    var downs = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: PressScale(
            onTap: () => taps++,
            onPressDown: () => downs++,
            child: const SizedBox(
              key: Key('press-target'),
              width: 100,
              height: 100,
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('press-target'))),
    );
    await tester.pump();
    expect(downs, 1, reason: '按下要进 PressScale');
    await tester.pumpAndSettle();
    expect(_scaleOf(tester), closeTo(0.98, 0.01), reason: '按下先缩一档');

    await tester.pump(const Duration(milliseconds: 520));
    await tester.pumpAndSettle();
    expect(_scaleOf(tester), closeTo(0.97, 0.01), reason: '长按再缩一档');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_scaleOf(tester), closeTo(1, 0.01), reason: '松手弹回');
    expect(taps, 0, reason: '长按后的松手不能当成点击');

    await tester.tap(find.byKey(const Key('press-target')));
    await tester.pump();
    expect(taps, 1, reason: '下一次短按仍然有效');
  });
}
