import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/motion/press_scale.dart';

void main() {
  testWidgets('按下进 PressScale；长按后的松手不算点击，下一次短按仍有效', (tester) async {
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

    // 按住超过长按阈值再松手：这一次不能当成点击。
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 0, reason: '长按后的松手不能当成点击');

    // 下一次短按仍然有效。
    await tester.tap(find.byKey(const Key('press-target')));
    await tester.pump();
    expect(taps, 1, reason: '下一次短按仍然有效');
  });
}
