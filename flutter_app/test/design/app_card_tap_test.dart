import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/browse/widgets/app_card.dart';
import 'package:fengling_share/src/design/components/app_card.dart';
import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/models/app_item.dart';
import 'package:fengling_share/src/theme/glass.dart';

/// 内容卡永远是同一块实心面：滚动、惯性、回弹都不得把它换成玻璃或另一条路径。
///
/// 行尾按钮是 Consumer，整棵树要一个 ProviderScope。
Widget _app(Widget home, {GlassMode mode = GlassMode.shader}) => ProviderScope(
  child: prism.PrismApp(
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
      mode: mode,
      capability: const GlassCapability(
        shaderSupported: true,
        shaderLoaded: true,
        reason: 'test',
      ),
      forced: false,
      child: home,
    ),
  ),
);

AppItem _item(int id) => AppItem(
  id: id,
  categoryId: 1,
  name: '测试软件 $id',
  icon: '',
  version: '1.0.0',
  description: '',
  screenshots: const [],
  contributorQq: null,
  packageName: 'com.test.app$id',
  apkUrl: null,
  downloadCount: 0,
  rating: 0,
  sortOrder: 0,
  isActive: 1,
  createdAt: '',
  updatedAt: '',
  packId: null,
  isTop: 0,
  isFeatured: 0,
  releaseDate: '',
  isNew: 0,
  newUntil: null,
  categoryName: null,
  categoryColor: null,
);

class _NextPage extends StatelessWidget {
  const _NextPage();

  @override
  Widget build(BuildContext context) => const Center(child: Text('详情页'));
}

Finder _glassInFirstCard() => find.descendant(
  of: find.byType(AppCard).first,
  matching: find.byType(prism.LiquidGlass),
);

Finder _flatInFirstCard() => find.descendant(
  of: find.byType(AppCard).first,
  matching: find.byType(prism.Card),
);

/// 长列表：够长才滚得动，回弹也需要可滚动范围。
Widget _list({VoidCallback? onPressed}) => CustomScrollView(
  physics: const AlwaysScrollableScrollPhysics(
    parent: BouncingScrollPhysics(),
  ),
  slivers: [
    SliverList.list(
      children: [
        for (var i = 0; i < 14; i++)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Builder(
              builder: (context) => StoreAppRow(
                item: _item(i),
                onPressed: onPressed ?? () {},
              ),
            ),
          ),
      ],
    ),
  ],
);

void main() {
  testWidgets('滚动中卡片保持同一块实心面，不会闪成玻璃', (tester) async {
    await tester.pumpWidget(_app(_list()));
    await tester.pumpAndSettle();
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);

    final gesture = await tester.startGesture(const Offset(195, 700));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // 滚动进行中（手指还没抬起）
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);

    await gesture.up();
    // 惯性滑动中
    await tester.pump(const Duration(milliseconds: 120));
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);

    // 停下之后
    await tester.pumpAndSettle();
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);
  });

  testWidgets('滑到顶回弹（overscroll）不改变外观', (tester) async {
    await tester.pumpWidget(_app(_list()));
    await tester.pumpAndSettle();

    // 已经在顶部，继续往下拉制造 overscroll。
    final gesture = await tester.startGesture(const Offset(195, 400));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);

    // 松手回弹中
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 80));
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);

    await tester.pumpAndSettle();
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);
  });

  testWidgets('画质「无」时是稳定的平面，不随滚动变化', (tester) async {
    await tester.pumpWidget(_app(_list(), mode: GlassMode.off));
    await tester.pumpAndSettle();
    expect(_flatInFirstCard(), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -160));
    await tester.pump(const Duration(milliseconds: 80));
    expect(_flatInFirstCard(), findsOneWidget);
    expect(_glassInFirstCard(), findsNothing);
  });

  testWidgets('列表里一次轻点就进入下一页', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => _list(
            onPressed: () =>
                prism.BaseNavigator.push(context, const _NextPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('测试软件 0'));
    await tester.pumpAndSettle();

    expect(find.text('详情页'), findsOneWidget);
  });
}
