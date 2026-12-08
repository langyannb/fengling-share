import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/design/components/app_card.dart';
import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/theme/glass.dart';

/// 卡片按下时不得换掉子树结构：`PressInvariant` 以前在「未按下」直接返回 child、
/// 「按下」包一层 Transform，按下那一帧整棵子树重建 → 里面的 GestureDetector 被
/// 换成新元素，tap 取消（「点两次才响应」），输入框丢焦点、键盘秒收。
Widget _app(Widget home) => prism.PrismApp(
  locale: const Locale('zh', 'CN'),
  localizationsDelegates: const [AppUiLocalizations.delegate],
  supportedLocales: const [Locale('zh', 'CN')],
  theme: prism.ThemeData(),
  builder: (context, child) => prism.ViewScope(
    size: const Size(390, 844),
    isMobile: true,
    child: child!,
  ),
  home: GlassModeScope(
    mode: GlassMode.shader,
    capability: const GlassCapability(
      shaderSupported: true,
      shaderLoaded: true,
      reason: 'test',
    ),
    forced: false,
    child: home,
  ),
);

/// 真人按下的时长（约 90ms），不是 `tester.tap` 的同帧 down+up。
Future<void> _realPress(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(const Duration(milliseconds: 90));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('卡片里的按钮按一次就触发（按下不重建子树）', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: AppCard(
            onTap: () {},
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () => taps++,
                  child: const SizedBox(
                    width: 120,
                    height: 60,
                    child: Center(child: Text('按钮')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _realPress(tester, find.text('按钮'));
    expect(taps, 1, reason: '第一次按下就该触发，不能要第二次');
  });

  testWidgets('卡片里的输入框按一次就聚焦，键盘不会掉', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      _app(
        Center(
          child: AppCard(
            child: SizedBox(
              width: 300,
              child: prism.TextField(controller: text, minLines: 2, maxLines: 4),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _realPress(tester, find.byType(EditableText));
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue, reason: '一次点击就该聚焦');

    // 聚焦后继续跑动画：焦点必须还在（以前这一帧会把输入框整棵重建）。
    await tester.pump(const Duration(milliseconds: 600));
    expect(editable.focusNode.hasFocus, isTrue, reason: '键盘不能被秒收');
  });

  testWidgets('卡片里的星星按一次就点亮', (tester) async {
    var rating = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: AppCard(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var star = 1; star <= 5; star++)
                  GestureDetector(
                    onTap: () => rating = star,
                    child: Icon(
                      star <= rating
                          ? CupertinoIcons.star_fill
                          : CupertinoIcons.star,
                      size: 28,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _realPress(tester, find.byIcon(CupertinoIcons.star).at(3));
    expect(rating, 4, reason: '第一次按下就该评上分');
  });
}
