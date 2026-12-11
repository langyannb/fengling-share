import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/prism_search.dart';
import '../design/components/states.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../social/group_rules.dart';
import '../theme/tokens.dart';

enum _MemberAction { mute10, mute60, muteForever, unmute, kick }

/// 群成员列表：按群主/管理员/成员分组，可搜索；全站管理员可点按/长按操作。
class GroupMembersPage extends ConsumerStatefulWidget {
  const GroupMembersPage({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.isAdmin,
    required this.myId,
  });

  final int groupId;
  final String groupName;
  final bool isAdmin;
  final int myId;

  @override
  ConsumerState<GroupMembersPage> createState() => _GroupMembersPageState();
}

class _GroupMembersPageState extends ConsumerState<GroupMembersPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final List<SocialGroupMember> _items = [];
  Timer? _debounce;
  String _keyword = '';
  int _request = 0;
  int _page = 0;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  bool get _hasMore => _items.length < _total;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _load(page: 1);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.removeListener(_maybeLoadMore);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients || _loadingMore || !_hasMore) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 240) {
      _load(page: _page + 1);
    }
  }

  /// 输入防抖 300ms：停下来才带着 keyword 重拉第一页。
  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final next = value.trim();
      if (next == _keyword) return;
      _keyword = next;
      _reload();
    });
  }

  Future<void> _reload() async {
    _request++;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    _items.clear();
    _page = 0;
    await _load(page: 1);
  }

  Future<void> _load({required int page}) async {
    if (_loadingMore) return;
    final request = _request;
    setState(() {
      _loadingMore = true;
      if (page == 1) _loading = true;
    });
    try {
      final result = await ref
          .read(fenglingApiProvider)
          .socialGroupMembers(
            groupId: widget.groupId,
            page: page,
            pageSize: 30,
            keyword: _keyword,
          );
      if (!mounted || request != _request) return;
      setState(() {
        if (page == 1) _items.clear();
        _items.addAll(result.list);
        _page = result.page;
        _total = result.total;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = messageOf(error);
      });
    } finally {
      if (mounted && request == _request) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _openActions(SocialGroupMember member) async {
    if (!canModerateMember(
      isSiteAdmin: widget.isAdmin,
      target: member,
      myId: widget.myId,
    )) {
      return;
    }
    final action = await prism.showFloatingDialog<_MemberAction>(
      context: context,
      child: _MemberActionDialog(member: member),
    );
    if (action == null || !mounted) return;
    await _run(action, member);
  }

  Future<void> _run(_MemberAction action, SocialGroupMember member) async {
    final api = ref.read(fenglingApiProvider);
    try {
      switch (action) {
        case _MemberAction.mute10: {
          final left = await api.adminUserMute(
            userId: member.id,
            groupId: widget.groupId,
            minutes: 10,
          );
          if (!mounted) return;
          await showMessage(
            context,
            title: '已禁言',
            message: left.isEmpty ? '已禁言 10 分钟。' : '已禁言：$left',
          );
          break;
        }
        case _MemberAction.mute60: {
          final left = await api.adminUserMute(
            userId: member.id,
            groupId: widget.groupId,
            minutes: 60,
          );
          if (!mounted) return;
          await showMessage(
            context,
            title: '已禁言',
            message: left.isEmpty ? '已禁言 1 小时。' : '已禁言：$left',
          );
          break;
        }
        case _MemberAction.muteForever: {
          await api.adminUserMute(
            userId: member.id,
            groupId: widget.groupId,
            minutes: 0,
          );
          if (!mounted) return;
          await showMessage(
            context,
            title: '已永久禁言',
            message: '${member.displayName} 不能再在群里发言。',
          );
          break;
        }
        case _MemberAction.unmute: {
          await api.adminUserUnmute(
            userId: member.id,
            groupId: widget.groupId,
          );
          if (!mounted) return;
          await showMessage(
            context,
            title: '已解除禁言',
            message: '${member.displayName} 可以正常发言了。',
          );
          break;
        }
        case _MemberAction.kick: {
          final confirmed = await confirmDialog(
            context,
            title: '把 ${member.displayName} 移出群？',
            message: '移除后对方需要重新加入才能发言。',
            confirmLabel: '移出',
            destructive: true,
          );
          if (!confirmed || !mounted) return;
          await api.adminGroupMemberRemove(
            groupId: widget.groupId,
            userId: member.id,
          );
          if (!mounted) return;
          await showMessage(
            context,
            title: '已移出群聊',
            message: '${member.displayName} 已不在群里。',
          );
          break;
        }
      }
      await _reload();
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '操作失败', message: messageOf(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PrismSearchScaffold(
      controller: _search,
      hintText: '搜索昵称或用户名',
      onChanged: _onQueryChanged,
      body: widget.groupName.isEmpty
          ? _body(context)
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    0,
                    AppSpacing.page,
                    AppSpacing.xs,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${widget.groupName} · 成员',
                      style: prism.AppTextStyle.caption2.of(context).copyWith(
                        color: prism.Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                Expanded(child: _body(context)),
              ],
            ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.page),
        children: [
          for (var i = 0; i < 8; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: Row(
                children: [
                  prism.SkeletonPill(width: 40, height: 40),
                  SizedBox(width: AppSpacing.sm),
                  Expanded(child: prism.SkeletonText(width: 160)),
                ],
              ),
            ),
        ],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ErrorState(message: _error!, onRetry: _reload);
    }
    if (_items.isEmpty) {
      return EmptyState(
        label: _keyword.isEmpty ? '还没有成员' : '没找到相关成员',
        description: _keyword.isEmpty
            ? '有人加入群聊后会出现在这里。'
            : '换个昵称或用户名再搜。',
      );
    }
    final entries = _entries();
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xxs,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      itemCount: entries.length + 1,
      itemBuilder: (context, index) {
        if (index == entries.length) return _footer(context);
        final entry = entries[index];
        if (entry is MemberSection) return _SectionHeader(section: entry);
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
          child: _memberCard(entry as SocialGroupMember),
        );
      },
    );
  }

  /// 分组后的扁平列表：分组标题与成员交替，直接交给 ListView.builder。
  List<Object> _entries() {
    final entries = <Object>[];
    for (final section in groupMemberSections(_items)) {
      entries
        ..add(section)
        ..addAll(section.members);
    }
    return entries;
  }

  Widget _memberCard(SocialGroupMember member) {
    final canTap = canModerateMember(
      isSiteAdmin: widget.isAdmin,
      target: member,
      myId: widget.myId,
    );
    final card = AppCard(
      onTap: canTap ? () => _openActions(member) : null,
      padding: EdgeInsets.zero,
      child: _MemberRow(member: member),
    );
    if (!canTap) return card;
    return GestureDetector(onLongPress: () => _openActions(member), child: card);
  }

  Widget _footer(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: prism.ActivityIndicator(size: 18)),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(
          child: Text(
            _keyword.isEmpty ? '共 $_total 位成员' : '找到 $_total 位成员',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Center(child: prism.SkeletonText(width: 60)),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});

  final MemberSection section;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        0,
        AppSpacing.sm,
        0,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          Text(
            section.label,
            style: prism.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            '${section.members.length}',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member});

  final SocialGroupMember member;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final name = member.displayName.trim();
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    final mute = muteStatusText(member);
    return prism.ListRow(
      leading: SizedBox.square(
        dimension: 40,
        child: FadeInImageBox(
          url: member.avatar,
          radius: 20,
          fallback: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: prism.AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.primary),
            ),
          ),
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              member.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (member.role != 'member') ...[
            const SizedBox(width: AppSpacing.xxs),
            prism.Chip(
              label: memberRoleLabel(member.role),
              selected: member.isOwner,
            ),
          ],
        ],
      ),
      subtitle: Text(
        mute ?? '加入于 ${_dateText(member.joinedAt)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: prism.AppTextStyle.caption2.of(context).copyWith(
          color: mute != null ? scheme.error : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String _dateText(String raw) {
  if (raw.length >= 10) return raw.substring(0, 10);
  return raw.isEmpty ? '未知时间' : raw;
}

class _MemberActionDialog extends StatelessWidget {
  const _MemberActionDialog({required this.member});

  final SocialGroupMember member;

  @override
  Widget build(BuildContext context) {
    final actions = <(_MemberAction, String)>[
      for (final option in muteDurationOptions)
        (
          option.$1 == 10
              ? _MemberAction.mute10
              : option.$1 == 60
              ? _MemberAction.mute60
              : _MemberAction.muteForever,
          option.$2,
        ),
      if (member.mutedNow) (_MemberAction.unmute, '取消禁言'),
      (_MemberAction.kick, '移出群聊'),
    ];
    return prism.AlertDialog(
      title: member.displayName,
      hasFields: true,
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (action, label) in actions)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: SizedBox(
                width: 220,
                child: prism.TonalButton(
                  label: label,
                  onPressed: () => Navigator.of(context).pop(action),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
