import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../models/social.dart';
import '../social/group_rules.dart';
import '../theme/tokens.dart';
import 'group_album_page.dart';
import 'group_members_page.dart';
import 'page_bar.dart';

/// 群信息：公告、成员入口、群相册、免打扰、全体禁言、加入/退出。
class GroupInfoPage extends ConsumerStatefulWidget {
  const GroupInfoPage({
    super.key,
    required this.group,
    required this.isAdmin,
    required this.myId,
  });

  final SocialGroup group;

  /// 全站管理员（禁言/公告/全体禁言接口都要求 role=admin）。
  final bool isAdmin;
  final int myId;

  @override
  ConsumerState<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends ConsumerState<GroupInfoPage> {
  late SocialGroup _group;
  late bool _allMuted;
  late bool _muted;
  late bool _joined;
  late String _notice;
  late int _memberCount;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _group = widget.group;
    _allMuted = widget.group.allMuted == 1;
    _muted = widget.group.muted == 1;
    _joined = widget.group.joined;
    _notice = widget.group.notice;
    _memberCount = widget.group.memberCount;
    _load();
  }

  Future<void> _load() async {
    try {
      final latest = await ref
          .read(fenglingApiProvider)
          .socialGroup(widget.group.id);
      if (!mounted) return;
      setState(() {
        _group = latest;
        _allMuted = latest.allMuted == 1;
        _muted = latest.muted == 1;
        _joined = latest.joined;
        _notice = latest.notice;
        _memberCount = latest.memberCount;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showMessage(context, title: '群信息加载失败', message: messageOf(error));
    }
  }

  Future<void> _editNotice() async {
    final next = await prism.showFloatingDialog<String>(
      context: context,
      child: _NoticeDialog(initial: _notice),
    );
    if (next == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(fenglingApiProvider)
          .socialGroupNoticeSet(groupId: _group.id, notice: next);
      if (!mounted) return;
      setState(() => _notice = next);
      await showMessage(
        context,
        title: '公告已更新',
        message: next.isEmpty ? '公告已清空。' : '已在群里展示新的公告。',
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '公告保存失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _viewNotice() {
    final text = noticeText(_notice);
    prism.showFloatingDialog<void>(
      context: context,
      child: prism.AlertDialog(
        title: '群公告',
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: Text(text),
      ),
    );
  }

  Future<void> _toggleAllMute(bool value) async {
    setState(() => _busy = true);
    try {
      final next = await ref
          .read(fenglingApiProvider)
          .socialGroupAllMuteSet(groupId: _group.id, muted: value);
      if (!mounted) return;
      setState(() => _allMuted = next);
      if (next) {
        await showMessage(
          context,
          title: '已开启全体禁言',
          message: '普通成员现在不能发言，管理员不受影响。',
        );
      }
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '设置失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMute(bool value) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(fenglingApiProvider)
          .socialMuteSet(groupId: _group.id, muted: value);
      if (!mounted) return;
      setState(() => _muted = value);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '设置失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(fenglingApiProvider)
          .socialGroupJoin(_group.id);
      if (!mounted) return;
      setState(() {
        _joined = true;
        _memberCount = count;
      });
      await showMessage(
        context,
        title: '已加入群聊',
        message: '现在可以在群里发言了。',
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '加入失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    final confirmed = await confirmDialog(
      context,
      title: '退出这个群？',
      message: '退出后要重新加入才能发言，群里的历史消息仍可查看。',
      confirmLabel: '退出',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(fenglingApiProvider).socialGroupLeave(_group.id);
      if (!mounted) return;
      setState(() => _joined = false);
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '退出失败', message: messageOf(error));
      setState(() => _busy = false);
    }
  }

  void _openMembers() {
    prism.BaseNavigator.push(
      context,
      GroupMembersPage(
        groupId: _group.id,
        groupName: _group.name,
        isAdmin: widget.isAdmin,
        myId: widget.myId,
      ),
    );
  }

  void _openAlbum() {
    prism.BaseNavigator.push(
      context,
      GroupAlbumPage(groupId: _group.id, groupName: _group.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PrismScaffold(
      bar: PageBar(title: '群信息', leading: PageBar.back(context)),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.sm,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          children: [
            _Header(group: _group, memberCount: _memberCount),
            const SizedBox(height: AppSpacing.md),
            prism.Card(
              onPressed: _busy
                  ? null
                  : () {
                      if (widget.isAdmin) {
                        _editNotice();
                      } else {
                        _viewNotice();
                      }
                    },
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(CupertinoIcons.bell, size: 18),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        '群公告',
                        style: prism.AppTextStyle.callout
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                      const Spacer(),
                      if (widget.isAdmin)
                        const prism.Chip(label: '编辑')
                      else
                        const Icon(CupertinoIcons.chevron_right, size: 16),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    noticeText(_notice),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            prism.Card(
              child: Column(
                children: [
                  _tapRow(
                    _openMembers,
                    prism.ListRow(
                      leading: const Icon(CupertinoIcons.person_2, size: 20),
                      title: const Text('群成员'),
                      subtitle: Text('$_memberCount 位成员'),
                      trailing: const Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                      ),
                    ),
                  ),
                  const prism.Divider(),
                  _tapRow(
                    _openAlbum,
                    prism.ListRow(
                      leading: const Icon(CupertinoIcons.photo, size: 20),
                      title: const Text('群相册'),
                      trailing: const Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                      ),
                    ),
                  ),
                  if (_joined) ...[
                    const prism.Divider(),
                    prism.ListRow(
                      leading: const Icon(CupertinoIcons.bell_slash, size: 20),
                      title: const Text('消息免打扰'),
                      trailing: prism.Switch(
                        value: _muted,
                        onChanged: _busy ? null : _toggleMute,
                        semanticLabel: '消息免打扰',
                      ),
                    ),
                  ],
                  if (widget.isAdmin) ...[
                    const prism.Divider(),
                    prism.ListRow(
                      leading: const Icon(
                        CupertinoIcons.speaker_slash,
                        size: 20,
                      ),
                      title: const Text('全体禁言'),
                      subtitle: const Text('普通成员不能发言，管理员不受影响'),
                      trailing: prism.Switch(
                        value: _allMuted,
                        onChanged: _busy ? null : _toggleAllMute,
                        semanticLabel: '全体禁言',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_loading)
              const Center(child: prism.ActivityIndicator(size: 22))
            else if (_joined)
              SizedBox(
                width: double.infinity,
                child: prism.TonalButton(
                  label: '退出群聊',
                  onPressed: _busy ? null : _leave,
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: prism.TonalButton(
                  label: '加入群聊',
                  onPressed: _busy ? null : _join,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// ListRow 本身不响应点击，外面包一层接住整行。
  Widget _tapRow(VoidCallback onTap, Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: child,
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.group, required this.memberCount});

  final SocialGroup group;
  final int memberCount;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = group.name.trim().isEmpty
        ? '群'
        : group.name.trim().substring(0, 1);
    return Row(
      children: [
        RemoteImage(
          url: group.icon,
          width: 64,
          height: 64,
          radius: AppRadii.md,
          fallback: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            color: scheme.primary.withValues(alpha: 0.14),
            child: Text(
              initial,
              style: prism.AppTextStyle.title2
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.primary),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                '$memberCount 位成员',
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              if (group.description.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  group.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _NoticeDialog extends StatefulWidget {
  const _NoticeDialog({required this.initial});

  final String initial;

  @override
  State<_NoticeDialog> createState() => _NoticeDialogState();
}

class _NoticeDialogState extends State<_NoticeDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return prism.AlertDialog(
      title: '编辑群公告',
      hasFields: true,
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        prism.TextButton(
          onPressed: () {
            FocusManager.instance.primaryFocus?.unfocus();
            Navigator.of(context).pop(_controller.text.trim());
          },
          child: const Text('保存'),
        ),
      ],
      child: prism.TextField(
        controller: _controller,
        minLines: 4,
        maxLines: 8,
        maxLength: 500,
        decoration: const prism.InputDecoration(
          hintText: '写一条群公告（最多 500 字）',
          counterText: '',
        ),
      ),
    );
  }
}
