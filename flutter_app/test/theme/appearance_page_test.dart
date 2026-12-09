import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fengling_share/src/localization.dart';
import 'package:fengling_share/src/pages/appearance_page.dart';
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

Widget _app(ThemeController controller, {required Widget home}) {
  final scheme = controller.schemeFor(Brightness.light);
  return prism.PrismApp(
    locale: const Locale('zh', 'CN'),
    localizationsDelegates: const [AppUiLocalizations.delegate],
    supportedLocales: const [Locale('zh', 'CN')],
    theme: prism.ThemeData(colorScheme: scheme),
    builder: (context, child) => prism.ViewScope(
      size: const Size(390, 844),
      isMobile: true,
      child: child!,
    ),
    home: home,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('外观页切深色会写回 ThemeController', (tester) async {
    final controller = await _controller();
    await tester.pumpWidget(
      _app(controller, home: AppearancePage(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(controller.state.mode, prism.ThemeMode.system);
    // 多选一是「行 → prism 弹出菜单」：行右侧显示当前值，菜单项才带勾。
    final row = find.text('自动');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('深色'), findsNothing);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色').last);
    await tester.pumpAndSettle();

    expect(controller.state.mode, prism.ThemeMode.dark);
  });

  testWidgets('外观页切「固定」会写回底栏布局', (tester) async {
    final controller = await _controller();
    await tester.pumpWidget(
      _app(controller, home: AppearancePage(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(controller.state.dockMode, DockMode.floating);
    final row = find.text('悬浮');
    await tester.scrollUntilVisible(row, 300);
    await tester.pumpAndSettle();

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('固定').last);
    await tester.pumpAndSettle();

    expect(controller.state.dockMode, DockMode.docked);
  });
}
