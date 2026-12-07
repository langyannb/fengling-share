import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_errors.dart';
import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../design/components/app_card.dart';
import '../design/components/app_dock.dart';
import '../design/components/content_list_row.dart';
import '../design/components/unread_badge.dart';
import '../models/user.dart';
import '../social/social_providers.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import 'edit_profile_page.dart';
import 'lottery_page.dart';
import 'notifications_page.dart';
import 'page_bar.dart';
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
    if (user == null) {
      return PageBody(
        child: Center(
          child: Text(
            '未登录',
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return PageBody(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.sm,
          AppSpacing.page,
          AppDock.insetOf(context),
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
                child: prism.TonalButton(
                  label: '编辑资料',
                  onPressed: () => _openEdit(user),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              prism.OutlinedButton(
                onPressed: _openSettings,
                child: const Text('设置'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('消息'),
          AppCard(
            padding: EdgeInsets.zero,
            onTap: _openNotifications,
            child: ContentListRow(
              leading: _MenuIcon(
                icon: CupertinoIcons.bell,
                color: scheme.primary,
              ),
              title: '通知中心',
              subtitle: notificationUnread > 0
                  ? '有 $notificationUnread 条未读通知'
                  : '系统、群聊、私聊与中奖通知',
              trailing: notificationUnread > 0
                  ? UnreadBadge(count: notificationUnread)
                  : null,
              showChevron: notificationUnread == 0,
            ),
          ),
          const SizedBox(height: AppSpacing.card),
          AppCard(
            padding: EdgeInsets.zero,
            onTap: _openLottery,
            child: ContentListRow(
              leading: _MenuIcon(
                icon: CupertinoIcons.gift,
                color: scheme.secondary,
              ),
              title: '抽奖',
              subtitle: '用抽奖券抽卡密，中奖记录随时可查',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('简介'),
          Text(
            user.bio.trim().isEmpty ? '还没写简介，点「编辑资料」补一句。' : user.bio,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('标签'),
          if (user.tags.isEmpty)
            Text(
              '还没有标签，标签由管理员设置。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final tag in user.tags)
                  prism.Chip(label: tag, selected: true),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('账号'),
          prism.Card(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              children: [
                _InfoRow(label: '用户名', value: user.username),
                const SizedBox(height: AppSpacing.xs),
                _InfoRow(
                  label: '邮箱',
                  value: user.email.trim().isEmpty ? '未绑定' : user.email,
                  trailing: user.email.trim().isEmpty
                      ? null
                      : _VerifiedBadge(verified: user.emailVerifiedBool),
                ),
                const SizedBox(height: AppSpacing.xs),
                _InfoRow(label: '注册时间', value: user.createdAt),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionTitle('调试'),
          const _ForceErrorRow(),
          const SizedBox(height: AppSpacing.xl),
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
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: scheme.scrim.withValues(alpha: .45),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '上传中',
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onPrimary),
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
                if (user.role == 'admin') ...[
                  const SizedBox(height: AppSpacing.xs),
                  prism.Chip(label: '管理员', selected: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuIcon extends StatelessWidget {
  const _MenuIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.trailing});

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: prism.AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.subheadline
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
        ),
        trailing ?? const SizedBox.shrink(),
      ],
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
