import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../config/app_info.dart';
import '../config/server_config.dart';
import '../design/tokens.dart';
import '../pages/settings_sections.dart';

/// `min_app_version` 高于当前版本时整棵界面换成更新页，更新前不能使用。
///
/// 配置刷新在首帧之后完成，所以监听 [ServerConfig.updates] 重新判断。
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  late final StreamSubscription<void> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = ServerConfig.updates.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ServerConfig.updateRequired) return widget.child;
    return const _RequiredUpdatePage();
  }
}

class _RequiredUpdatePage extends StatelessWidget {
  const _RequiredUpdatePage();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final minVersion = ServerConfig.config.minAppVersion ?? '';
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.xxl,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            Text(
              ServerConfig.displayName,
              style: prism.AppTextStyle.title1
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '需要更新后才能继续使用',
              style: prism.AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '当前版本 v$appVersionName，服务端要求 v$minVersion 及以上。'
              '安装更新后重新打开即可。',
              style: prism.AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            const VersionSection(autoCheck: true),
          ],
        ),
      ),
    );
  }
}
