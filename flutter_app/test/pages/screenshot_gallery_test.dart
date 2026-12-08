import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/design/motion/fade_in_image_box.dart';
import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/pages/screenshot_gallery.dart';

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
  home: home,
);

Widget _strip({int count = 3}) => SizedBox(
  width: 390,
  height: 240,
  child: ScreenshotStrip(
    urls: List.filled(count, ''),
    scope: 'test',
    appName: '测试软件',
  ),
);

void main() {
  test('下滑关闭判定：拉得够远才关', () {
    expect(shouldDismissOnDrag(distance: 100), isFalse);
    expect(shouldDismissOnDrag(distance: 130), isTrue);
  });

  testWidgets('每张按 16:9、约 78% 宽，且露出下一张边缘', (tester) async {
    await tester.pumpWidget(_app(_strip()));
    await tester.pump();

    final first = find.byType(FadeInImageBox).first;
    final second = find.byType(FadeInImageBox).at(1);
    final firstSize = tester.getSize(first);
    final secondLeft = tester.getTopLeft(second).dx;
    final firstRight = tester.getTopRight(first).dx;

    expect(firstSize.width, closeTo(390 * 0.78, 0.01));
    expect(firstSize.height, closeTo(firstSize.width * 9 / 16, 0.01));
    // 下一张只露一条边，能看出可以滑。
    expect(secondLeft, greaterThan(firstRight));
    expect(secondLeft, lessThan(390));
  });

  testWidgets('点截图打开全屏大图，可以左右翻、下滑关闭', (tester) async {
    await tester.pumpWidget(_app(_strip()));
    await tester.pump();

    await tester.tap(find.byType(FadeInImageBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ScreenshotGallery), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsWidgets);
    expect(find.text('1 / 3'), findsOneWidget);

    // 左滑翻到第二张
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);

    // 下滑关闭
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(0, 220),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ScreenshotGallery), findsNothing);
  });

  testWidgets('没有截图时是占位而不是空白', (tester) async {
    await tester.pumpWidget(_app(const Center(child: ScreenshotEmpty())));
    expect(find.text('还没有截图'), findsOneWidget);
  });
}
