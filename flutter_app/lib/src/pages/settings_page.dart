import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../legal/privacy_policy.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import '../theme_demo_page.dart';
import 'about_page.dart';
import 'change_password_page.dart';
import 'download_center_page.dart';
import 'email_verify_page.dart';
import 'licenses_page.dart';
import 'notification_section.dart';
import 'page_bar.dart';
import 'settings_sections.dart';

/// 设置：账号安全、主题、下载中心、存储、版本检查、开源许可、退出登录。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key, required this.controller});

  final ThemeController controller;

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmDialog(
      context,
      title: '退出登录',
      message: '退出后需要重新输入密码；本地保存的旧版登录态不会再次自动迁入。',
      confirmLabel: '退出',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final session = ref.read(authSessionProvider);
    final token = session.token;
    try {
      if (token.isNotEmpty) {
        await ref.read(fenglingApiProvider).logout(token);
      }
    } catch (_) {
      // 服务端没删掉会话也要本地退出，不能把用户卡在设置页。
    }
    await session.signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(title: '设置', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            const _GroupTitle('账号安全'),
            _SettingsRow(
              title: '修改密码',
              subtitle: '需要原密码，至少 6 位',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const ChangePasswordPage()),
            ),
            const SizedBox(height: AppSpacing.xs),
            _SettingsRow(
              title: '验证邮箱',
              subtitle: '验证后接收通知，并可用于改密码',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const EmailVerifyPage()),
            ),
            const SizedBox(height: AppSpacing.lg),
            const _GroupTitle('通用'),
            _SettingsRow(
              title: '主题与外观',
              subtitle: '色板、玻璃与动效演示（M2）',
              onPressed: () => prism.BaseNavigator.push(
                context,
                ThemeDemoPage(controller: controller),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _SettingsRow(
              title: '下载中心',
              subtitle: 'APK 与版本更新的下载任务',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const DownloadCenterPage()),
            ),
            const SizedBox(height: AppSpacing.xs),
            const StorageSection(),
            const SizedBox(height: AppSpacing.lg),
            const _GroupTitle('消息通知'),
            const NotificationSection(),
            const SizedBox(height: AppSpacing.lg),
            const _GroupTitle('版本'),
            const VersionSection(),
            const SizedBox(height: AppSpacing.lg),
            const _GroupTitle('关于'),
            _SettingsRow(
              title: '关于风铃分享',
              subtitle: '版本、公告与联系方式',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const AboutPage()),
            ),
            const SizedBox(height: AppSpacing.xs),
            _SettingsRow(
              title: '隐私政策',
              subtitle: '收集哪些数据、第三方服务与你的权利',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const PrivacyPolicyPage()),
            ),
            const SizedBox(height: AppSpacing.xs),
            _SettingsRow(
              title: '开源许可',
              subtitle: 'GPL-3.0 声明与第三方依赖',
              onPressed: () =>
                  prism.BaseNavigator.push(context, const LicensesPage()),
            ),
            const SizedBox(height: AppSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: prism.TextButton(
                onPressed: () => _logout(context, ref),
                child: Text(
                  '退出登录',
                  style: prism.AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: scheme.error),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Center(
              child: Text(
                '风铃分享 Flutter 版',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xxs,
        bottom: AppSpacing.xs,
      ),
      child: Text(
        title,
        style: prism.AppTextStyle.footnote
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: prism.ListRow(
        title: Text(
          title,
          style: prism.AppTextStyle.subheadline
              .of(context)
              .copyWith(color: scheme.onSurface),
        ),
        subtitle: Text(
          subtitle,
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        trailing: GlyphIcon(
          Glyphs.chevronForward,
          size: 16,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
