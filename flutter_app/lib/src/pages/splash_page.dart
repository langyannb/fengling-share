import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../config/server_config.dart';
import '../theme/tokens.dart';

/// 启动校验期间的全屏页（不裸转圈，用 prism 骨架）。
class SplashPage extends StatelessWidget {
  const SplashPage({super.key, this.label = '正在检查登录状态…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ServerConfig.displayName,
                style: prism.AppTextStyle.title1
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.sm),
              const prism.SkeletonPill(width: 140, height: 12),
              const SizedBox(height: AppSpacing.xs),
              Text(
                label,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
