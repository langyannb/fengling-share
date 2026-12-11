import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/design/components/comment_composer.dart';
import 'package:fengling_share/src/design/components/glass_input.dart';

void main() {
  testWidgets('评论输入固定 1.3 行高，1~5 行，22 圆角', (tester) async {
    final controller = TextEditingController(text: '1');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      prism.PrismApp(
        theme: prism.ThemeData(),
        home: Center(
          child: SizedBox(
            width: 340,
            child: CommentComposer(
              controller: controller,
              focusNode: focus,
              onSubmit: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final field = tester.widget<prism.TextField>(
      find.byType(prism.TextField),
    );
    expect(field.minLines, 1);
    expect(field.maxLines, 5);
    expect(field.strutStyle?.height, 1.3);
    expect(field.strutStyle?.forceStrutHeight, isTrue);
    expect(
      tester.widget<GlassInputShell>(find.byType(GlassInputShell)).radius,
      22,
    );
    final sendIcon = tester
        .widget<prism.IconButton>(find.byType(prism.IconButton))
        .icon;
    expect(sendIcon, isNotNull);
    expect(
      (sendIcon as dynamic).color,
      isNotNull,
      reason: '卡片会给图标套 primary 色，发送键必须显式给 onPrimary',
    );

    final oneLine = tester.getSize(find.byType(prism.TextField)).height;
    controller.text = '1\n4\n4';
    await tester.pump();
    final threeLines = tester.getSize(find.byType(prism.TextField)).height;
    expect(threeLines, greaterThan(oneLine), reason: '随内容长高');
    expect(
      threeLines,
      lessThan(oneLine + 3 * 30),
      reason: '每行不超过 1.3 行高，不能把行距撑到 70px',
    );
  });
}
