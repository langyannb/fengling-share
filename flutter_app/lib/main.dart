import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'src/bootstrap.dart';
import 'src/glass_demo_page.dart';
import 'src/realtime/realtime_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // liquid_glass_widgets 需要预载着色器，否则首帧掉帧。
  await LiquidGlassWidgets.initialize();
  // M1 网络核心的启动点：配置 + 旧登录态/游标迁移；远程刷新在后台跑。
  final prefs = await bootstrap();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWith((ref) => prefs)],
      child: const FenglingApp(),
    ),
  );
}

class FenglingApp extends StatelessWidget {
  const FenglingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return prism.PrismApp(
      title: '风铃分享 · 玻璃验证',
      themeMode: prism.ThemeMode.dark,
      theme: prism.ThemeData(
        colorScheme: prism.ColorScheme.fromSeed(
          seedColor: const Color(0xFF0A84FF),
          brightness: Brightness.dark,
        ),
      ),
      // 不传 liquidGlass 时 prism_ui 完全不画玻璃。
      liquidGlass: prism.LiquidGlassQuality.ultra,
      builder: (context, child) {
        final size = MediaQuery.sizeOf(context);
        return prism.ViewScope(
          size: size,
          isMobile: size.width < 600,
          child: child!,
        );
      },
      home: LiquidGlassWidgets.wrap(child: const GlassDemoPage()),
    );
  }
}
