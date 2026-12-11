import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/bootstrap.dart';
import 'src/realtime/realtime_providers.dart';
import 'src/theme/theme_controller.dart';
import 'src/theme/theme_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // M1 网络核心的启动点：配置 + 旧登录态/游标/主题迁移；远程刷新在后台跑。
  final boot = await bootstrap();
  final controller = ThemeController(
    store: ThemeSettingsStore(boot.prefs),
    initial: boot.theme,
    systemColors: boot.systemColors,
    glassCapability: boot.glassCapability,
    // 真机验证降级路径：flutter build apk --dart-define=GLASS_MODE=fallback
    forceFallback: const String.fromEnvironment('GLASS_MODE') == 'fallback',
  );
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => boot.prefs),
        nativeTransportAvailableProvider.overrideWith(
          (ref) => boot.nativeTransport,
        ),
      ],
      child: FenglingApp(controller: controller),
    ),
  );
}
