import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../design/components/app_dock.dart';
import '../design/components/settings_group.dart';
import '../design/components/unread_badge.dart';
import '../design/motion/format_count.dart';
import '../config/server_config.dart';
import '../models/user.dart';
import '../points/points_providers.dart';
import '../social/social_providers.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import 'download_center_page.dart';
import 'edit_profile_page.dart';
import 'lottery_page.dart';
import 'notifications_page.dart';
import 'page_bar.dart';
import 'invite_page.dart';
import 'points_page.dart';
import 'tasks_page.dart';
import 'settings_page.dart';

/// 「我的」tab：头像、昵称、简介、标签、邮箱与验证状态；头像可上传，资料可编辑。
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, required this.controller});

  final ThemeController controller;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _uploading = false;

  Future<void> _pickAvatar(User user) async {
    if (_uploading) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;

    setState(() => _uploading = true);
    try {
      final url = await ref
          .read(fenglingApiProvider)
          .uploadAvatar(File(picked.path));
      await ref
          .read(authSessionProvider)
          .updateUser(user.copyWith(avatar: url));
      if (!mounted) return;
      setState(() {});
    } catch (error) {
      if (!mounted) return;
      await showMessage(
        context,
        title: '头像上传失败',
        message: authErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _openEdit(User user) =>
      prism.BaseNavigator.push(context, EditProfilePage(user: user));

  void _openSettings() => prism.BaseNavigator.push(
    context,
    SettingsPage(controller: widget.controller),
  );

  void _openNotifications() =>
      prism.BaseNavigator.push(context, const NotificationsPage());

  void _openLottery() => prism.BaseNavigator.push(context, const LotteryPage());

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final user = ref.watch(authSessionProvider).user;
    final notificationUnread = ref.watch(notificationsProvider).unread;
    final pointsBalance = ref.watch(pointsProvider).summary?.balance;
    if (user == null) return _GuestProfile(onSettings: _openSettings);
    return PageBody(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.sm,
          AppSpacing.page,
          AppDock.insetOf(context) + AppSpacing.lg,
        ),
        children: [
          _ProfileHeader(
            user: user,
            uploading: _uploading,
            onAvatarTap: () => _pickAvatar(user),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: prism.TonalButtonTheme(
                  glass: prism.LiquidGlassScope.of(context),
                  size: prism.TonalButtonSize.section,
                  child: prism.FilledButton(
                    onPressed: () => _openEdit(user),
                    child: const Text('编辑资料'),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: prism.TonalButtonTheme(
                  glass: prism.LiquidGlassScope.of(context),
                  size: prism.TonalButtonSize.section,
                  child: prism.FilledButton(
                    onPressed: _openSettings,
                    child: const Text('设置'),
                  ),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: '常用',
            children: [
              SettingsRow(
                icon: CupertinoIcons.star_fill,
                title: '积分',
                value: pointsBalance == null
                    ? '查看'
                    : '${formatCount(pointsBalance)} 分',
                onTap: () => openPointsPage(context, ref),
              ),
              SettingsRow(
                icon: CupertinoIcons.checkmark_seal,
                title: '任务',
                onTap: () => openTasksPage(context, ref),
              ),
              SettingsRow(
                icon: CupertinoIcons.person_2,
                title: '邀请好友',
                onTap: () => openInvitePage(context, ref),
              ),
              SettingsRow(
                icon: CupertinoIcons.arrow_down_circle,
                title: '下载中心',
                onTap: () => prism.BaseNavigator.push(
                  context,
                  const DownloadCenterPage(),
                ),
              ),
              if (ServerConfig.config.features.lotteryEnabled)
                SettingsRow(
                  icon: CupertinoIcons.gift,
                  title: '抽奖',
                  onTap: _openLottery,
                ),
            ],
          ),
          SettingsGroup(
            title: '消息',
            children: [
              SettingsRow(
                icon: CupertinoIcons.bell,
                title: '通知中心',
                trailing: notificationUnread > 0
                    ? UnreadBadge(count: notificationUnread)
                    : null,
                onTap: _openNotifications,
              ),
            ],
          ),
          const prism.ListHeader(title: '简介'),
          prism.Card(
            inert: true,
            padding: const EdgeInsets.all(AppSpacing.md),
            // Card 会把单个子件居中，简介要占满整行才左对齐。
            child: SizedBox(
              width: double.infinity,
              child: Text(
                user.bio.trim().isEmpty ? '还没写简介，点「编辑资料」补一句。' : user.bio,
                style: prism.AppTextStyle.callout
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SettingsGroup(
            title: '账号',
            children: [
              SettingsRow(
                title: '用户名',
                value: user.username,
                showChevron: false,
              ),
              SettingsRow(
                title: '邮箱',
                value: user.email.trim().isEmpty ? '未绑定' : user.email,
                trailing: user.email.trim().isEmpty
                    ? null
                    : _VerifiedBadge(verified: user.emailVerifiedBool),
                showChevron: false,
              ),
              SettingsRow(
                title: '身份',
                value: user.role == 'admin' ? '管理员' : '普通用户',
                showChevron: false,
              ),
              SettingsRow(
                title: '注册时间',
                value: user.createdAt,
                showChevron: false,
              ),
              SettingsRow(
                title: '标签',
                value: user.tags.isEmpty ? '未设置' : user.tags.join(' · '),
                showChevron: false,
              ),
            ],
          ),
          // 调试开关只活在 debug 包里；release 构建时 kDebugMode 是常量 false，
          // 整段被摇掉，发版包不留这个入口。
          if (kDebugMode) ...[
            const SizedBox(height: AppSpacing.lg),
            const prism.ListHeader(title: '调试'),
            const _ForceErrorRow(),
          ],
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

/// 「我的」tab 的游客态：说明能做什么、登录入口，以及本机设置（主题等）仍可用。
class _GuestProfile extends ConsumerWidget {
  const _GuestProfile({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    return PageBody(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.sm,
          AppSpacing.page,
          AppDock.insetOf(context) + 128,
        ),
        children: [
          prism.Card(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                prism.Card(
                  inert: true,
                  shape: prism.AppShape.circle,
                  fill: scheme.surfaceContainerHigh,
                  padding: EdgeInsets.zero,
                  child: SizedBox.square(
                    dimension: 88,
                    child: Icon(
                      CupertinoIcons.person_crop_circle,
                      size: 44,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '游客模式',
                        style: prism.AppTextStyle.title2
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: prism.TonalButton(
              label: '登录 / 注册',
              onPressed: () => requireSignIn(context, ref, action: '进入个人页'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: prism.TonalButton(
              label: '设置',
              onPressed: onSettings,
            ),
          ),
          SettingsGroup(
            title: '常用',
            children: [
              SettingsRow(
                icon: CupertinoIcons.star_fill,
                title: '积分',
                value: '登录后查看',
                onTap: () => openPointsPage(context, ref),
              ),
              SettingsRow(
                icon: CupertinoIcons.checkmark_seal,
                title: '任务',
                onTap: () => openTasksPage(context, ref),
              ),
              SettingsRow(
                icon: CupertinoIcons.person_2,
                title: '邀请好友',
                onTap: () => openInvitePage(context, ref),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const SettingsGroup(
            title: '登录后可以',
            children: [
              SettingsRow(
                icon: CupertinoIcons.star,
                title: '发表评论与评分',
                showChevron: false,
              ),
              SettingsRow(
                icon: CupertinoIcons.bubble_left,
                title: '加入群聊、私聊与发消息',
                showChevron: false,
              ),
              SettingsRow(
                icon: CupertinoIcons.bell,
                title: '查看通知中心',
                showChevron: false,
              ),
              SettingsRow(
                icon: CupertinoIcons.gift,
                title: '参与抽奖、查看中奖记录',
                showChevron: false,
              ),
              SettingsRow(
                icon: CupertinoIcons.person_crop_circle,
                title: '同步头像、昵称与资料',
                showChevron: false,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.user,
    required this.uploading,
    required this.onAvatarTap,
  });

  final User user;
  final bool uploading;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Card(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Semantics(
            button: true,
            label: '更换头像',
            child: GestureDetector(
              onTap: uploading ? null : onAvatarTap,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 88,
                      child: RemoteImage(
                        url: user.avatarUrl,
                        width: 88,
                        height: 88,
                        radius: 44,
                      ),
                    ),
                  ),
                  if (uploading)
                    ClipOval(
                      child: SizedBox.square(
                        dimension: 88,
                        child: ColoredBox(
                          color: scheme.scrim.withValues(alpha: .45),
                          child: Center(
                            child: Text(
                              '上传中',
                              style: prism.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: scheme.onPrimary),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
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
                  style: prism.AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '@${user.username}',
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlyphIcon(
          verified ? Glyphs.check : Glyphs.close,
          size: 14,
          color: verified ? scheme.primary : scheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.xxs),
        Text(
          verified ? '已验证' : '未验证',
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(
                color: verified ? scheme.primary : scheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _ForceErrorRow extends ConsumerWidget {
  const _ForceErrorRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = prism.Theme.of(context).colorScheme;
    final forced = ref.watch(forceErrorProvider);
    return Row(
      children: [
        prism.Switch(
          value: forced,
          onChanged: (value) =>
              ref.read(forceErrorProvider.notifier).enabled = value,
          semanticLabel: '强制错误态',
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            '调试：强制错误态（DEBUG_FORCE_ERROR）',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
