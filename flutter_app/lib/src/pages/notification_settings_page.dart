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
          children: const [NotificationSection()],
        ),
      ),
    );
  }
}
