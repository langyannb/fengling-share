import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'localization.dart';
import 'auth/auth_gate.dart';
import 'config/server_config.dart';
import 'design/components/app_dock.dart';
import 'legal/privacy_consent.dart';
import 'pages/message_banner.dart';
import 'pages/permission_check_page.dart';
import 'startup/startup_gate.dart';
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
          title: ServerConfig.displayName,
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
            final animationsOff = media.disableAnimations;
            // prism 的 CardPageRoute 弹簧不读 disableAnimations；关动画时把
            // 全局时间倍率压到极小，弹簧一帧到位（设大反而会慢，20 = 慢 20 倍）。
            timeDilation = animationsOff ? 0.001 : 1;
            return MediaQuery(
              data: media.copyWith(disableAnimations: animationsOff),
              child: prism.ViewScope(
                size: size,
                isMobile: size.width < 600,
                child: prism.LiquidGlassScope(
                  enabled: mode == GlassMode.shader,
                  quality: controller.state.glassQuality,
                  child: DockModeScope(
                    mode: controller.state.dockMode,
                    child: GlassModeScope(
                      mode: mode,
                      capability: controller.glassCapability,
                      forced: controller.forceFallback,
                      // 前台消息横幅挂在这里（Navigator 之上）：EMUI 在前台会把
                      // 本应用的通知吞掉，前台只能自己弹横幅、自己出声。
                      child: MessageBannerHost(child: child!),
                    ),
                  ),
                ),
              ),
            );
          },
          home: StartupGate(
            child: PrivacyConsentGate(
              child: PermissionOnboardingGate(
                child: AuthGate(controller: controller),
              ),
            ),
          ),
        );
      },
    );
  }
}
