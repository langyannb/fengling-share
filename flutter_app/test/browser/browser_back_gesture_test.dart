import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 内置浏览器返回策略的机制钉子：这一页常拦返回（`PopScope(canPop: false)`），
/// 于是
///   * 任何拖动都不能退页——尤其纵向、斜向滚动时手指画弧带出的横向位移；
///   * 只有系统返回（键 / 手势）会进到页面自己的处理里。
///
/// 上一版 `canPop` 按缓存的 `canGoBack` 算，网页没有历史时它是 true，prism 的
/// 拖拽返回就还活着：WebView 是平台视图，不参加 Flutter 的手势竞技场，那个横向
/// 识别器成了场上唯一选手，上下滑动带点横向漂移就能把页面拖出去。
void main() {
  testWidgets('叠加的拖动（纵向、斜向、横向）都不退页，系统返回才退', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    final pageKey = GlobalKey();
    var backs = 0;

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        navigatorKey: navKey,
        // WidgetsApp 要求三者之一；给了 home 也得给这条，否则构造时就断言失败。
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (context, _, _) => builder(context)),
        home: const SizedBox.expand(),
      ),
    );

    navKey.currentState!.push(
      PageRouteBuilder<void>(
        pageBuilder: (context, _, _) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) backs++;
          },
          child: ColoredBox(
            key: pageKey,
            color: const Color(0xFFFFEEEE),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 竖向滚动：纯纵向。
    await tester.drag(find.byKey(pageKey), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(backs, 0, reason: '纵向滑动不能退页');
    expect(find.byKey(pageKey), findsOneWidget, reason: '页面不能被拖走');

    // 斜向滚动：横向漂移 300（不到屏宽一半），是上下滑最常见的样子。
    await tester.drag(find.byKey(pageKey), const Offset(300, -700));
    await tester.pumpAndSettle();
    expect(backs, 0, reason: '斜向滑动不能退页');
    expect(find.byKey(pageKey), findsOneWidget, reason: '页面不能被拖走');

    // 从屏幕边缘起手的横向拖动也不行：这一页没有拖拽返回，只有系统返回。
    final edge = await tester.startGesture(const Offset(2, 300));
    await edge.moveTo(const Offset(900, 300));
    await edge.up();
    await tester.pumpAndSettle();
    expect(backs, 0, reason: '横向拖动也不能退页');
    expect(find.byKey(pageKey), findsOneWidget, reason: '页面不能被拖走');

    // 系统返回才进页面自己的处理。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(backs, 1, reason: '系统返回仍要交给页面：有历史退网页，没有才关');
    expect(find.byKey(pageKey), findsOneWidget, reason: '页面自己决定关不关，路由不直接 pop');
  });
}
