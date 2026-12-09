import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'localization.dart';
import 'auth/auth_gate.dart';
import 'design/components/app_dock.dart';
import 'design/components/tab_switch.dart';
import 'legal/privacy_consent.dart';
import 'pages/permission_check_page.dart';
import 'theme/glass.dart';
import 'theme/theme_controller.dart';

/// 主题根节点：色板、themeMode 与玻璃档位都来自 [ThemeController]；
/// 玻璃状态与 prism 的 LiquidGlassScope 在根节点给整棵树，页面不自己拼。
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
        final mode = controller.glassMode;
        return prism.PrismApp(
          navigatorKey: prism.rootNavigatorKey,
          title: '风铃分享',
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: const [AppUiLocalizations.delegate],
          supportedLocales: const [Locale('zh', 'CN')],
          themeMode: controller.state.mode,
          theme: prism.ThemeData(colorScheme: light),
          darkTheme: prism.ThemeData(colorScheme: dark),
          liquidGlass: mode == GlassMode.shader
              ? controller.state.glassQuality
              : null,
          builder: (context, child) {
            final size = MediaQuery.sizeOf(context);
            final media = MediaQuery.of(context);
            final animationsOff =
                media.disableAnimations || !controller.state.animationsEnabled;
            // prism 的 CardPageRoute 本身不读 disableAnimations；关动画时把
            // 全局时间倍率拉大，路由弹簧也一帧到位。组件仍靠 MediaQuery。
            SchedulerBinding.instance.timeDilation = animationsOff ? 20 : 1;
            return MediaQuery(
              data: media.copyWith(disableAnimations: animationsOff),
              child: prism.ViewScope(
                size: size,
                isMobile: size.width < 600,
                child: prism.LiquidGlassScope(
                  enabled: mode == GlassMode.shader,
                  quality: controller.state.glassQuality,
                  child: TabSwitchScope(
                    animation: controller.state.tabAnimation,
                    child: DockModeScope(
                      mode: controller.state.dockMode,
                      child: GlassModeScope(
                        mode: mode,
                        capability: controller.glassCapability,
                        forced: controller.forceFallback,
                        child: child!,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          home: PrivacyConsentGate(
            child: PermissionOnboardingGate(
              child: AuthGate(controller: controller),
            ),
          ),
        );
      },
    );
  }
}
