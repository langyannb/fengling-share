import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'theme/glass.dart';
import 'theme/theme_controller.dart';
import 'theme_demo_page.dart';

/// 主题根节点：色板、themeMode 与玻璃档位都来自 [ThemeController]。
class FenglingApp extends StatelessWidget {
  const FenglingApp({super.key, required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final light = controller.schemeFor(Brightness.light);
        final dark = controller.schemeFor(Brightness.dark);
        final shader = controller.glassMode == GlassMode.shader;
        return prism.PrismApp(
          title: '风铃分享 · 主题演示',
          themeMode: controller.state.mode,
          theme: prism.ThemeData(colorScheme: light),
          darkTheme: prism.ThemeData(colorScheme: dark),
          liquidGlass: shader ? controller.state.glassQuality : null,
          builder: (context, child) {
            final size = MediaQuery.sizeOf(context);
            return prism.ViewScope(
              size: size,
              isMobile: size.width < 600,
              child: child!,
            );
          },
          home: ThemeDemoPage(controller: controller),
        );
      },
    );
  }
}
