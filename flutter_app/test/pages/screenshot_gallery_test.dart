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

// 测试 surface 默认 800x600，而 ViewScope 不改 MediaQuery；按真机宽度跑。
Future<void> _pumpPhone(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(home));
  await tester.pump();
}

void main() {
  test('下滑关闭判定：拉得够远才关', () {
    expect(shouldDismissOnDrag(distance: 100), isFalse);
    expect(shouldDismissOnDrag(distance: 130), isTrue);
  });

  testWidgets('每张约占 78% 宽，且下一张露出边缘可滑', (tester) async {
    await _pumpPhone(tester, _strip());

    expect(find.byType(FadeInImageBox), findsAtLeastNWidgets(2));
    final first = find.byType(FadeInImageBox).first;
    final second = find.byType(FadeInImageBox).at(1);
    final firstRight = tester.getTopRight(first).dx;
    final secondLeft = tester.getTopLeft(second).dx;

    expect(firstRight, closeTo(390 * 0.78, 1));
    // 下一张只露一条边，能看出可以滑。
    expect(secondLeft, greaterThan(firstRight));
    expect(secondLeft, lessThan(390));
  });

  testWidgets('点截图打开全屏大图，可以左右翻、下滑关闭', (tester) async {
    await _pumpPhone(tester, _strip());

    await tester.tap(find.byType(FadeInImageBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ScreenshotGallery), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsWidgets);
    expect(find.text('1 / 3'), findsOneWidget);

    // 左滑翻到第二张（横向手势由 Listener 手动驱动 PageController）
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(-320, 0),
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

  testWidgets('全屏大图双指可以放大', (tester) async {
    await _pumpPhone(tester, _strip());

    await tester.tap(find.byType(FadeInImageBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final viewer = find.byType(InteractiveViewer).first;
    final center = tester.getCenter(viewer);
    final a = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 2,
    );
    await tester.pump();
    await a.moveBy(const Offset(-80, 0));
    await b.moveBy(const Offset(80, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    final controller = tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.2));
  });

  testWidgets('没有截图时是占位而不是空白', (tester) async {
    await _pumpPhone(tester, const Center(child: ScreenshotEmpty()));
    expect(find.byType(ScreenshotEmpty), findsOneWidget);
  });
}
