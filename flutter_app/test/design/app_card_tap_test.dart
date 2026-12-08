import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/browse/widgets/app_card.dart';
import 'package:fengling_share/src/design/components/app_card.dart';
import 'package:fengling_share/src/design/components/scroll_glass.dart';
import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/models/app_item.dart';
import 'package:fengling_share/src/theme/glass.dart';

/// 轻点必须一次就提交：滚动降级（玻璃 → 纯色）可以随时发生在按下与抬起
/// 之间，卡的命中结构不能跟着换。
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

class _Flip extends StatefulWidget {
  const _Flip({super.key, required this.onTap, this.scrolling = false});

  final VoidCallback onTap;
  final bool scrolling;

  @override
  State<_Flip> createState() => FlipState();
}

class FlipState extends State<_Flip> {
  late bool scrolling = widget.scrolling;

  void toggle() => setState(() => scrolling = !scrolling);

  @override
  Widget build(BuildContext context) => GlassModeScope(
    mode: GlassMode.shader,
    capability: const GlassCapability(
      shaderSupported: true,
      shaderLoaded: true,
      reason: 'test',
    ),
    forced: false,
    child: ScrollGlassScope(
      scrolling: scrolling,
      child: Center(
        child: SizedBox(
          width: 320,
          height: 96,
          child: AppCard(
            onTap: widget.onTap,
            child: const Center(child: Text('卡片')),
          ),
        ),
      ),
    ),
  );
}

AppItem _item() => const AppItem(
  id: 4242,
  categoryId: 1,
  name: '测试软件',
  icon: '',
  version: '1.0.0',
  description: '',
  screenshots: [],
  contributorQq: null,
  packageName: 'com.test.app',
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
  Widget build(BuildContext context) =>
      const Center(child: Text('详情页'));
}

void main() {
  testWidgets('玻璃降级到纯色发生在按下与抬起之间，轻点仍要提交', (tester) async {
    final key = GlobalKey<FlipState>();
    var taps = 0;
    await tester.pumpWidget(_app(_Flip(key: key, onTap: () => taps++)));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(tester.getCenter(find.text('卡片')));
    await tester.pump(const Duration(milliseconds: 60));
    key.currentState!.toggle();
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 20));

    expect(taps, 1);
  });

  testWidgets('纯色恢复成玻璃发生在按下与抬起之间，轻点仍要提交', (tester) async {
    final key = GlobalKey<FlipState>();
    var taps = 0;
    await tester.pumpWidget(
      _app(_Flip(key: key, onTap: () => taps++, scrolling: true)),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(tester.getCenter(find.text('卡片')));
    await tester.pump(const Duration(milliseconds: 60));
    key.currentState!.toggle();
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 20));

    expect(taps, 1);
  });

  testWidgets('列表里一次轻点就进入下一页', (tester) async {
    await tester.pumpWidget(
      _app(
        ScrollGlassWatcher(
          child: CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Builder(
                      builder: (context) => StoreAppRow(
                        item: _item(),
                        onPressed: () => prism.BaseNavigator.push(
                          context,
                          const _NextPage(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('测试软件'));
    await tester.pumpAndSettle();

    expect(find.text('详情页'), findsOneWidget);
  });
}
