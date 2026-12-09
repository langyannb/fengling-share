import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../config/app_info.dart';
import '../config/legacy_migration.dart';
import '../design/components/settings_group.dart';
import '../legal/privacy_policy.dart';
import '../nav/app_page_route.dart';
import '../nav/page_motion.dart';
import '../models/user.dart';
import '../realtime/realtime_providers.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import 'about_page.dart';
import 'appearance_page.dart';
import 'change_password_page.dart';
import 'download_center_page.dart';
import 'edit_profile_page.dart';
import 'email_verify_page.dart';
import 'licenses_page.dart';
import 'motion_settings_page.dart';
import 'notification_settings_page.dart';
import 'page_bar.dart';
import 'permission_check_page.dart';
import 'settings_sections.dart';

/// 设置：账号摘要 + 账号与安全 / 外观 / 通知保活 / 存储 / 关于，
/// 危险操作单独一区（退出登录、清空缓存），运作逻辑与旧页一致。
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
    final user = ref.watch(authSessionProvider).user;
    final migration = ref
        .watch(sharedPreferencesProvider)
        .getString(LegacyMigration.keySummary);
    final mode = switch (controller.state.mode) {
      prism.ThemeMode.system => '跟随系统',
      prism.ThemeMode.light => '浅色',
      prism.ThemeMode.dark => '深色',
    };
    final migrated = migration == null
        ? '未运行'
        : migration.contains('完成：')
        ? '已完成'
        : '未完成';
    return prism.PrismScaffold(
      bar: PageBar(leading: PageBar.circleBack(context)),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: Text(
                '设置',
                style: prism.AppTextStyle.title2
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
            ),
            if (user != null) ...[_AccountCard(user: user)],
            SettingsGroup(
              title: '账号与安全',
              children: [
                SettingsRow(
                  icon: CupertinoIcons.lock,
                  title: '修改密码',
                  subtitle: '需要原密码，至少 6 位',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const ChangePasswordPage(),
                  ),
                ),
                SettingsRow(
                  icon: CupertinoIcons.envelope,
                  title: '验证邮箱',
                  subtitle: user?.email.trim().isEmpty ?? true
                      ? '还没有绑定邮箱'
                      : user!.email.trim(),
                  value: (user?.emailVerifiedBool ?? false) ? '已验证' : '未验证',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const EmailVerifyPage(),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '外观',
              children: [
                SettingsRow(
                  icon: CupertinoIcons.paintbrush,
                  title: '主题与外观',
                  subtitle: '模式、种子色、配色与玻璃',
                  value: mode,
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    AppearancePage(controller: controller),
                  ),
                ),
                SettingsRow(
                  icon: CupertinoIcons.rectangle_split_3x1,
                  title: '页面动画',
                  subtitle: '强度与各类页面的打开方式',
                  value: controller.state.motion.level.label,
                  onTap: () => appPush(
                    context,
                    MotionSettingsPage(controller: controller),
                    kind: PageMotionKind.horizontal,
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '通知与保活',
              children: [
                SettingsRow(
                  icon: CupertinoIcons.bell,
                  title: '通知权限与后台保活',
                  subtitle: '通知权限、电池优化与自启动引导',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const NotificationSettingsPage(),
                  ),
                ),
                SettingsRow(
                  icon: CupertinoIcons.checkmark_shield,
                  title: '权限检查',
                  subtitle: '通知、安装未知应用、电池优化与自启动的真实状态',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const PermissionCheckPage(),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '存储与下载',
              children: [
                const StorageSection(),
                SettingsRow(
                  icon: CupertinoIcons.arrow_down_circle,
                  title: '下载中心',
                  subtitle: 'APK 与版本更新的下载任务',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const DownloadCenterPage(),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '关于',
              children: [
                SettingsRow(
                  icon: CupertinoIcons.info_circle,
                  title: '关于风铃分享',
                  subtitle: '版本、许可、贡献者与旧版迁移',
                  value: 'v$appVersionName',
                  onTap: () =>
                      prism.BaseNavigator.push(context, const AboutPage()),
                ),
                SettingsRow(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  title: '检查更新',
                  subtitle: '在关于页查看更新日志并下载',
                  value: 'v$appVersionName',
                  onTap: () =>
                      prism.BaseNavigator.push(context, const AboutPage()),
                ),
                SettingsRow(
                  icon: CupertinoIcons.doc_text,
                  title: '开源许可',
                  subtitle: 'GPL-3.0 声明与第三方依赖',
                  onTap: () =>
                      prism.BaseNavigator.push(context, const LicensesPage()),
                ),
                SettingsRow(
                  icon: CupertinoIcons.hand_raised,
                  title: '隐私政策',
                  subtitle: '收集哪些数据、第三方服务与你的权利',
                  onTap: () => prism.BaseNavigator.push(
                    context,
                    const PrivacyPolicyPage(),
                  ),
                ),
                SettingsRow(
                  icon: CupertinoIcons.arrow_right_arrow_left,
                  title: '旧版数据迁移',
                  subtitle: migration ?? '启动时自动运行',
                  value: migrated,
                  onTap: () =>
                      prism.BaseNavigator.push(context, const AboutPage()),
                ),
              ],
            ),
            SettingsGroup(
              title: '危险操作',
              children: [
                SettingsRow(
                  icon: CupertinoIcons.trash,
                  title: '清空缓存',
                  subtitle: '只清图片缓存，下载的文件不受影响',
                  danger: true,
                  onTap: () => unawaited(clearImageCache(context)),
                ),
                SettingsRow(
                  icon: CupertinoIcons.square_arrow_right,
                  title: '退出登录',
                  subtitle: '清除本机会话，需要重新输入密码',
                  danger: true,
                  onTap: () => unawaited(_logout(context, ref)),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Center(
              child: Text(
                '风铃分享 Flutter 版 · GPL-3.0',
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

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final email = user.email.trim();
    return prism.Card(
      padding: const EdgeInsets.all(AppSpacing.md),
      onPressed: () =>
          prism.BaseNavigator.push(context, EditProfilePage(user: user)),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 56,
              child: RemoteImage(
                url: user.avatarUrl,
                width: 56,
                height: 56,
                radius: 28,
                fallback: Container(
                  alignment: Alignment.center,
                  color: scheme.secondaryContainer,
                  child: Text(
                    user.initial,
                    style: prism.AppTextStyle.title3
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSecondaryContainer),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  email.isEmpty ? '未绑定邮箱' : email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          GlyphIcon(
            Glyphs.chevronForward,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
