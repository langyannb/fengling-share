import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/nav/page_motion.dart';
import 'package:fengling_share/src/pages/motion_settings_page.dart';
import 'package:fengling_share/src/theme/glass.dart';
import 'package:fengling_share/src/theme/theme_controller.dart';
import 'package:fengling_share/src/theme/theme_settings.dart';
import 'package:fengling_share/src/theme/theme_state.dart';

const _glass = GlassCapability(
  shaderSupported: false,
  shaderLoaded: false,
  reason: 'test',
);

Future<ThemeController> _controller() async {
  SharedPreferences.setMockInitialValues({});
  final store = ThemeSettingsStore(await SharedPreferences.getInstance());
  return ThemeController(
    store: store,
    initial: store.load(),
    glassCapability: _glass,
  );
}

Widget _app(ThemeController controller) => prism.PrismApp(
  locale: const Locale('zh', 'CN'),
  localizationsDelegates: const [AppUiLocalizations.delegate],
  supportedLocales: const [Locale('zh', 'CN')],
  theme: prism.ThemeData(colorScheme: controller.schemeFor(Brightness.light)),
  builder: (context, child) => prism.ViewScope(
    size: const Size(390, 844),
    isMobile: true,
    child: child!,
  ),
  home: MotionSettingsPage(controller: controller),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('动效默认标准、没有覆盖', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ThemeSettingsStore(await SharedPreferences.getInstance());
    final state = store.load();
    expect(state.motion.level, PageMotionLevel.standard);
    expect(state.motion.overrides, isEmpty);
    expect(
      state.motion.resolve(PageMotionKind.horizontal),
      PageMotionLevel.standard,
    );
  });

  test('全局与覆盖保存后能读回', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ThemeSettingsStore(await SharedPreferences.getInstance());
    final motion = PageMotionSettings.defaults
        .withLevel(PageMotionLevel.rich)
        .withOverride(PageMotionKind.horizontal, PageMotionLevel.off)
        .withOverride(PageMotionKind.rise, PageMotionLevel.light);
    await store.save(ThemeState.defaults.copyWith(motion: motion));
    expect(store.load().motion, motion);
  });

  test('档位换算：关瞬时，轻更短，丰富更长', () {
    final standard = PageMotionSpec.of(
      PageMotionKind.horizontal,
      PageMotionLevel.standard,
    );
    final light = PageMotionSpec.of(
      PageMotionKind.horizontal,
      PageMotionLevel.light,
    );
    final rich = PageMotionSpec.of(
      PageMotionKind.horizontal,
      PageMotionLevel.rich,
    );
    expect(
      PageMotionSpec.of(PageMotionKind.horizontal, PageMotionLevel.off).instant,
      isTrue,
    );
    expect(light.open, lessThan(standard.open));
    expect(rich.open, greaterThan(standard.open));
  });

  test('未知旧值回落：全局标准、覆盖跟随', () async {
    SharedPreferences.setMockInitialValues({
      ThemeSettingsStore.keyMotionLevel: 'nope',
      ThemeSettingsStore.keyMotionKind(PageMotionKind.rise): 'weird',
    });
    final state = ThemeSettingsStore(await SharedPreferences.getInstance())
        .load();
    expect(state.motion.level, PageMotionLevel.standard);
    expect(state.motion.overrides, isEmpty);
  });

  test('改档位后新建 store 读回（重启保持）', () async {
    final controller = await _controller();
    controller.update(
      controller.state.copyWith(
        motion: controller.state.motion
            .withLevel(PageMotionLevel.light)
            .withOverride(PageMotionKind.container, PageMotionLevel.rich),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final reloaded = ThemeSettingsStore(await SharedPreferences.getInstance())
        .load();
    expect(reloaded.motion.level, PageMotionLevel.light);
    expect(
      reloaded.motion.overrides[PageMotionKind.container],
      PageMotionLevel.rich,
    );
  });

  testWidgets('动画页切换强度与覆盖会写回控制器', (tester) async {
    final controller = await _controller();
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('motion-level')),
        matching: find.text('丰富'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.state.motion.level, PageMotionLevel.rich);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('motion-horizontal')),
        matching: find.text('关'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      controller.state.motion.overrides[PageMotionKind.horizontal],
      PageMotionLevel.off,
    );

    // 关掉覆盖回到跟随。
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('motion-horizontal')),
        matching: find.text('跟随'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      controller.state.motion.overrides.containsKey(PageMotionKind.horizontal),
      isFalse,
    );
  });
}
