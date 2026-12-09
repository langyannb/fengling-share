import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../realtime/realtime_providers.dart';
import '../social/group_list_rules.dart';
import '../social/group_rules.dart';
import '../theme/tokens.dart';
import 'group_album_page.dart';
import 'group_chat_search_page.dart';
import 'group_members_page.dart';
import 'page_bar.dart';

/// 群资料页关闭时带回聊天页的结果。
enum GroupInfoResult {
  /// 已退出群聊：聊天页要一起关掉，回到群列表。
  left,
}

/// 群资料：头图、成员预览、可展开公告、免打扰/置顶/查找/相册/退出。
class GroupInfoPage extends ConsumerStatefulWidget {
  const GroupInfoPage({
    super.key,
    required this.group,
    required this.isAdmin,
    required this.myId,
    this.chatMessages = const [],
  });

  final SocialGroup group;

  /// 全站管理员（禁言/公告/全体禁言接口都要求 role=admin）。
  final bool isAdmin;
  final int myId;

  /// 聊天页已加载的消息，供「查找聊天记录」本地搜索。
  final List<SocialMessage> chatMessages;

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
  List<SocialGroupMember> _preview = const [];
  Set<int> _pinned = {};
  bool _noticeExpanded = false;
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
    _pinned = _readPins();
    _load();
  }

  String get _pinKey =>
      'group_pins_${ref.read(authSessionProvider).user?.id ?? 0}';

  Set<int> _readPins() {
    final raw =
        ref.read(sharedPreferencesProvider).getStringList(_pinKey) ??
        const <String>[];
    return raw.map(int.tryParse).whereType<int>().toSet();
  }

  Future<void> _load() async {
    await Future.wait([_loadGroup(), _loadPreview()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadGroup() async {
    try {
      final latest = await ref.read(fenglingApiProvider).socialGroup(_group.id);
      if (!mounted) return;
      setState(() {
        _group = latest;
        _allMuted = latest.allMuted == 1;
        _muted = latest.muted == 1;
        _joined = latest.joined;
        _notice = latest.notice;
        _memberCount = latest.memberCount;
      });
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '群信息加载失败', message: messageOf(error));
    }
  }

  /// 成员横排只取第一页；失败不弹窗，聊天页仍有成员入口。
  Future<void> _loadPreview() async {
    try {
      final page = await ref
          .read(fenglingApiProvider)
          .socialGroupMembers(groupId: _group.id, pageSize: 10);
      if (!mounted) return;
      setState(() {
        _preview = page.list;
        if (page.memberCount > 0) _memberCount = page.memberCount;
      });
    } catch (_) {}
  }

  Future<void> _togglePin(bool value) async {
    final next = {..._pinned};
    if (value) {
      next.add(_group.id);
    } else {
      next.remove(_group.id);
    }
    setState(() => _pinned = next);
    await ref.read(sharedPreferencesProvider).setStringList(_pinKey, [
      for (final id in next) '$id',
    ]);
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
      setState(() {
        _notice = next;
        _noticeExpanded = true;
      });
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
      await _loadPreview();
      if (!mounted) return;
      await showMessage(context, title: '已加入群聊', message: '现在可以在群里发言了。');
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
      message: '退出「${_group.name}」后要重新加入才能发言，群里的历史消息仍可查看。',
      confirmLabel: '退出',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(fenglingApiProvider).socialGroupLeave(_group.id);
      if (!mounted) return;
      // 交给聊天页一起退出，群列表会在返回时重拉，该群随之消失。
      Navigator.of(context).pop(GroupInfoResult.left);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '退出失败', message: messageOf(error));
      setState(() => _busy = false);
    }
  }

  Future<void> _openSearch() async {
    final id = await Navigator.of(context).push<int>(
      prism.FadePageRoute<int>(
        builder: (_) => GroupChatSearchPage(
          groupName: _group.name,
          messages: widget.chatMessages,
        ),
      ),
    );
    if (id == null || !mounted) return;
    Navigator.of(context).pop(id);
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
    final actions = groupActionsFor(
      joined: _joined,
      isSiteAdmin: widget.isAdmin,
    );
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
            _header(context),
            const SizedBox(height: AppSpacing.card),
            _memberCard(context),
            const SizedBox(height: AppSpacing.card),
            _noticeCard(context),
            const SizedBox(height: AppSpacing.card),
            _actionsCard(context, actions),
            if (actions.contains(GroupAction.join)) ...[
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: prism.TonalButton(
                  label: '加入群聊',
                  onPressed: _busy ? null : _join,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final brightness = prism.Theme.of(context).brightness;
    return Row(
      children: [
        SizedBox.square(
          dimension: 76,
          child: FadeInImageBox(
            url: _group.icon,
            radius: AppRadii.md,
            fallback: Container(
              alignment: Alignment.center,
              color: groupAvatarColor(_group.name, brightness),
              child: Text(
                groupInitial(_group.name),
                style: prism.AppTextStyle.title1
                    .of(context, emphasized: true)
                    .copyWith(
                      color: groupAvatarTextColor(_group.name, brightness),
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
                _group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                '$_memberCount 位成员',
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              if (!_joined) ...[
                const SizedBox(height: 2),
                Text(
                  '你还不是这个群的成员',
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.error),
                ),
              ],
              if (_group.description.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  _group.description,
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

  Widget _memberCard(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return AppCard(
      onTap: _openMembers,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(CupertinoIcons.person_2, size: 18),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '群成员',
                style: prism.AppTextStyle.callout
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const Spacer(),
              Text(
                '$_memberCount 位',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: AppSpacing.xxs),
              Icon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_loading && _preview.isEmpty)
            Row(
              children: [
                for (var i = 0; i < 5; i++)
                  const Padding(
                    padding: EdgeInsets.only(right: AppSpacing.sm),
                    child: prism.SkeletonPill(width: 40, height: 40),
                  ),
              ],
            )
          else if (_preview.isEmpty)
            Text(
              '还没有成员',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final member in _preview.take(10))
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: _PreviewAvatar(member: member),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _noticeCard(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final text = _notice.trim();
    final long = isLongNotice(text);
    final canEdit = canEditNotice(isSiteAdmin: widget.isAdmin);
    final expanded = _noticeExpanded || !long;
    return AppCard(
      onTap: long
          ? () => setState(() => _noticeExpanded = !_noticeExpanded)
          : null,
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
              if (canEdit)
                prism.TonalButton(
                  size: prism.TonalButtonSize.compact,
                  label: text.isEmpty ? '发布' : '编辑',
                  onPressed: _busy ? null : _editNotice,
                )
              else if (long)
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          AnimatedSize(
            duration: disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.enter,
            curve: AppMotion.fade,
            alignment: Alignment.topCenter,
            child: Text(
              noticeText(text),
              maxLines: expanded ? null : 3,
              overflow: expanded ? null : TextOverflow.ellipsis,
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    color: text.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
            ),
          ),
          if (long) ...[
            const SizedBox(height: AppSpacing.xxs),
            GestureDetector(
              onTap: () => setState(() => _noticeExpanded = !_noticeExpanded),
              child: Text(
                _noticeExpanded ? '收起' : '展开全文',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.primary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionsCard(BuildContext context, List<GroupAction> actions) {
    final rows = <Widget>[];
    for (final action in actions) {
      final row = switch (action) {
        GroupAction.mute => ContentListRow(
          leading: const Icon(CupertinoIcons.bell_slash, size: 20),
          title: '消息免打扰',
          showChevron: false,
          trailing: prism.Switch(
            value: _muted,
            onChanged: _busy ? null : _toggleMute,
            semanticLabel: '消息免打扰',
          ),
        ),
        GroupAction.pin => ContentListRow(
          leading: const Icon(CupertinoIcons.pin, size: 20),
          title: '置顶群聊',
          subtitle: '只在本机生效',
          showChevron: false,
          trailing: prism.Switch(
            value: _pinned.contains(_group.id),
            onChanged: _busy ? null : _togglePin,
            semanticLabel: '置顶群聊',
          ),
        ),
        GroupAction.search => _tapRow(
          _openSearch,
          const ContentListRow(
            leading: Icon(CupertinoIcons.search, size: 20),
            title: '查找聊天记录',
            subtitle: '搜索已加载的消息',
          ),
        ),
        GroupAction.album => _tapRow(
          _openAlbum,
          const ContentListRow(
            leading: Icon(CupertinoIcons.photo, size: 20),
            title: '群相册',
          ),
        ),
        GroupAction.allMute => ContentListRow(
          leading: const Icon(CupertinoIcons.speaker_slash, size: 20),
          title: '全体禁言',
          subtitle: '普通成员不能发言，管理员不受影响',
          showChevron: false,
          trailing: prism.Switch(
            value: _allMuted,
            onChanged: _busy ? null : _toggleAllMute,
            semanticLabel: '全体禁言',
          ),
        ),
        GroupAction.leave => _tapRow(
          _leave,
          const ContentListRow(
            leading: Icon(CupertinoIcons.square_arrow_right, size: 20),
            title: '退出群聊',
            danger: true,
            showChevron: false,
          ),
        ),
        GroupAction.join => null,
      };
      if (row == null) continue;
      if (rows.isNotEmpty) rows.add(const prism.Divider());
      rows.add(row);
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(children: rows),
    );
  }

  /// ListRow 本身不响应点击，外面包一层接住整行。
  Widget _tapRow(VoidCallback onTap, Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: child,
  );
}

class _PreviewAvatar extends StatelessWidget {
  const _PreviewAvatar({required this.member});

  final SocialGroupMember member;

  @override
  Widget build(BuildContext context) {
    final brightness = prism.Theme.of(context).brightness;
    final name = member.displayName;
    final initial = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first);
    return SizedBox.square(
      dimension: 40,
      child: FadeInImageBox(
        url: member.avatar,
        radius: 20,
        fallback: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: groupAvatarColor(name, brightness),
            shape: BoxShape.circle,
          ),
          child: Text(
            initial,
            style: prism.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: groupAvatarTextColor(name, brightness)),
          ),
        ),
      ),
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
