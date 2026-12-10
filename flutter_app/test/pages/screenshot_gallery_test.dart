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
  // 路由给的是 tight 390x844；不套 Align 的话 _strip 的 240 高度会被撑满，
  // 截图条在测试里就变成整屏高，量不到真实的 16:9。
  home: Align(alignment: Alignment.topLeft, child: home),
);

Widget _strip({int count = 3}) => SizedBox(
  width: 390,
  height: 240,
  // Align 给截图条 loose 约束，否则 240 的高度会一路 tight 下去，
  // 里面按宽度算出的 16:9 高度被撑满，量不到真实比例。
  child: Align(
    alignment: Alignment.topLeft,
    child: ScreenshotStrip(
      urls: List.filled(count, ''),
      scope: 'test',
      appName: '测试软件',
    ),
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

    // 框是 16:9，图在框里 cover 裁切；不能再按高度硬缩解码，
    // 否则 2.2:1 的横向截图会被纵向拉长约 25%。
    final box = tester.getSize(first);
    expect(box.width / box.height, closeTo(16 / 9, 0.01));
    final image = tester.widget<FadeInImageBox>(first);
    expect(image.fit, BoxFit.cover);
    expect(image.cacheHeight, isFalse);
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

  testWidgets('一次大位移横滑也能翻页（真机 adb 手势就是这样）', (tester) async {
    await _pumpPhone(tester, _strip());

    await tester.tap(find.byType(FadeInImageBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 单个 move 事件走完 250px：真机滑动就是这样成批下发，PageView 自己的
    // 拖动识别器抢不过 InteractiveViewer 的缩放手势，只能靠 Listener 驱动。
    final center = tester.getCenter(find.byType(InteractiveViewer).first);
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(-250, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('放大后返回先复位缩放，再按一次才退出', (tester) async {
    await _pumpPhone(tester, _strip());

    await tester.tap(find.byType(FadeInImageBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ScreenshotGallery), findsOneWidget);

    // 双击放大（触点保持不动，缩到 2.5 倍）
    final center = tester.getCenter(find.byType(InteractiveViewer).first);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pumpAndSettle();

    // 放大状态下按返回：只复位缩放，页面还在
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScreenshotGallery), findsOneWidget);

    // 复位之后再按返回才退出
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScreenshotGallery), findsNothing);
  });

  testWidgets('没有截图时是占位而不是空白', (tester) async {
    await _pumpPhone(tester, const Center(child: ScreenshotEmpty()));
    expect(find.byType(ScreenshotEmpty), findsOneWidget);
  });
}
