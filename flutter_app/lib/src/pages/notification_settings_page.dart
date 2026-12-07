import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../theme/tokens.dart';
import 'notification_section.dart';
import 'page_bar.dart';

/// 设置页「通知与保活」的详情页：权限、电池优化与自启动引导。
///
/// 三个动作都需要跳到系统页面，放在单独一页，避免设置页里塞三个按钮。
class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(title: '通知与保活', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: const [
            NotificationSection(),
            SizedBox(height: AppSpacing.sm),
            _Note(),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Text(
      '后台提醒依赖系统通知权限与电池优化放行；ColorOS / MIUI 还需要允许自启动，'
      '划掉后台后才容易恢复长连接。',
      style: prism.AppTextStyle.caption1
          .of(context)
          .copyWith(color: scheme.onSurfaceVariant),
    );
  }
}
