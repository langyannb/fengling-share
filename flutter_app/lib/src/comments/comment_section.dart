import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../auth/require_auth.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show confirmDialog, showMessage;
import '../browse/widgets/remote_image.dart';
import '../design/components/app_card.dart';
import '../design/components/states.dart';
import '../models/comment.dart';
import '../theme/tokens.dart';
import 'comment_controller.dart';
import 'comment_format.dart';

/// 详情页评论区：评分摘要 + 发表/编辑 + 公开分页列表 + 删除自己的评论。
///
/// 游客照常看列表；发表区换成「登录后发表评论」，不在无 token 时发请求。
class CommentSection extends ConsumerStatefulWidget {
  const CommentSection({super.key, required this.appId});

  final int appId;

  @override
  ConsumerState<CommentSection> createState() => _CommentSectionState();
}

class _CommentSectionState extends ConsumerState<CommentSection> {
  late final CommentsController _controller;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    debugPrint('[cmt] section init app=${widget.appId}');
    final session = ref.read(authSessionProvider);
    _controller = CommentsController(
      ref.read(fenglingApiProvider),
      appId: widget.appId,
      signedIn: session.isSignedIn,
      myId: session.user?.id ?? 0,
      myNickname: session.user?.displayName ?? '',
      myAvatar: session.user?.avatarUrl ?? '',
    )..addListener(_onChanged);
    _controller.refresh();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debugPrint('[cmt] section dispose');
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit(String content, int? rating) async {
    final error = await _controller.submit(content: content, rating: rating);
    if (!mounted) return;
    if (error == null) return;
    await showMessage(context, title: '发表失败', message: error);
  }

  Future<void> _confirmDelete(AppComment comment) async {
    if (_deleting) return;
    final ok = await confirmDialog(
      context,
      title: '删除这条评论？',
      message: '删除后不能恢复，评分也会一起去掉。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok) return;
    if (!mounted) return;
    setState(() => _deleting = true);
    final error = await _controller.delete(comment.id);
    if (!mounted) return;
    setState(() => _deleting = false);
    if (error != null) {
      await showMessage(context, title: '删除失败', message: error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 登录/退出后同步 my_comment 与发表权限；applySession 只在身份真的变了时才重拉。
    ref.listen(authSessionProvider, (_, next) {
      _controller.applySession(
        signedIn: next.isSignedIn,
        myId: next.user?.id ?? 0,
        myNickname: next.user?.displayName ?? '',
        myAvatar: next.user?.avatarUrl ?? '',
      );
    });

    final signedIn = ref.watch(authSessionProvider).isSignedIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 标题由详情页的「评论」tab 承担，这里不再重复。
        // 摘要只有真有评论时才画：列表空/加载失败各自已有自己的空态与错误态，
        // 这里再写一遍「还没有评论」就是同屏两份。
        if (_controller.loadError == null && _controller.total > 0) ...[
          _SummaryCard(
            total: _controller.total,
            avgRating: _controller.avgRating,
          ),
          const SizedBox(height: AppSpacing.card),
        ],
        if (!signedIn)
          const SignInHint(
            message: '登录后可以给这个软件评分、发表评论。',
            action: '发表评论',
          )
        else
          _Composer(
            myComment: _controller.myComment,
            submitting: _controller.submitting,
            onSubmit: _submit,
          ),
        const SizedBox(height: AppSpacing.card),
        _buildList(),
      ],
    );
  }

  Widget _buildList() {
    if (_controller.loading && _controller.items.isEmpty) {
      return const _CommentSkeleton();
    }
    if (_controller.loadError != null && _controller.items.isEmpty) {
      return SizedBox(
        height: 220,
        child: ErrorState(
          message: _controller.loadError!,
          onRetry: _controller.refresh,
        ),
      );
    }
    if (_controller.items.isEmpty) {
      return const SizedBox(
        // 320 才能放下插画 + 两行文案（200 时只剩插画，空态看着像加载中）。
        height: 320,
        child: EmptyState(
          label: '还没有评论',
          description: '写第一条评论，说说它好不好用。',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final comment in _controller.items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.card),
            child: _CommentRow(
              comment: comment,
              mine: comment.isMine(_controller.myId),
              onDelete: _deleting ? null : () => _confirmDelete(comment),
            ),
          ),
        _footer(),
      ],
    );
  }

  Widget _footer() {
    final scheme = prism.Theme.of(context).colorScheme;
    if (_controller.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: prism.SkeletonText(width: 90)),
      );
    }
    if (_controller.moreError != null) {
      return Center(
        child: prism.TonalButton(
          label: '加载更多失败，点此重试',
          size: prism.TonalButtonSize.compact,
          onPressed: _controller.loadMore,
        ),
      );
    }
    if (_controller.hasMore) {
      return Center(
        child: prism.TonalButton(
          label: '加载更多评论',
          size: prism.TonalButtonSize.compact,
          onPressed: _controller.loadMore,
        ),
      );
    }
    return Center(
      child: Text(
        '没有更多评论了',
        style: prism.AppTextStyle.caption2
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// 评分摘要：平均分（一位小数）+ 星形 + 评论数。
///
/// 只在有评论时出现（调用处保证 total > 0），所以不再承担空态文案。
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.total, required this.avgRating});

  final int total;
  final double avgRating;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final avg = formatAvgRating(avgRating);
    return AppCard(
      child: Row(
        children: [
          Text(
            avg ?? '--',
            style: prism.AppTextStyle.title1
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (avg == null)
                  Text(
                    '暂无评分',
                    style: prism.AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  )
                else
                  Stars(value: avgRating, size: 16, color: scheme.primary),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '$total 条评论',
                  style: prism.AppTextStyle.caption1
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

/// 只读星形：按四舍五入的点亮（没有半星字形，4.7 显示 5 颗）。
class Stars extends StatelessWidget {
  const Stars({super.key, required this.value, this.size = 14, this.color});

  final double value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final lit = color ?? scheme.primary;
    final filled = value.round().clamp(0, 5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(
              i <= filled ? CupertinoIcons.star_fill : CupertinoIcons.star,
              size: size,
              color: i <= filled
                  ? lit
                  : scheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ),
      ],
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({
    required this.comment,
    required this.mine,
    required this.onDelete,
  });

  final AppComment comment;
  final bool mine;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final name = comment.nickname.trim().isEmpty ? '已注销用户' : comment.nickname;
    final row = Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: 36,
            child: RemoteImage(
              url: comment.avatar,
              width: 36,
              height: 36,
              radius: 18,
              fallback: _AvatarFallback(name: name),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                    ),
                    Text(
                      formatCommentTime(comment.createdAt),
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                if (comment.rating != null)
                  Stars(value: comment.rating!.toDouble(), size: 13)
                else
                  Text(
                    '未评分',
                    style: prism.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  comment.content,
                  style: prism.AppTextStyle.callout
                      .of(context)
                      .copyWith(color: scheme.onSurface, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return AppCard(
      padding: EdgeInsets.zero,
      child: mine && onDelete != null
          ? Semantics(
              hint: '长按删除我的评论',
              child: GestureDetector(onLongPress: onDelete, child: row),
            )
          : row,
    );
  }
}

class _AvatarFallback extends StatelessWidget {
  const _AvatarFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.center,
      color: scheme.primary.withValues(alpha: 0.14),
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
        style: prism.AppTextStyle.subheadline
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

/// 发表区：5 星（可空）+ 多行输入（≤1000，实时字数）+ 发布/更新。
class _Composer extends StatefulWidget {
  const _Composer({
    required this.myComment,
    required this.submitting,
    required this.onSubmit,
  });

  final AppComment? myComment;
  final bool submitting;
  final Future<void> Function(String content, int? rating) onSubmit;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();
  int? _rating;

  // DEBUG-TAP 临时埋点：查「输入框点一次掉焦点 / 评分点两次」。
  static int _seq = 0;
  final int _id = ++_seq;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    debugPrint('[cmt] composer#$_id init');
    _focus.addListener(
      () => debugPrint('[cmt] composer#$_id focus=${_focus.hasFocus}'),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _seedIfEmpty());
  }

  @override
  void didUpdateWidget(_Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    debugPrint('[cmt] composer#$_id didUpdate');
    final mine = widget.myComment;
    if (mine == null || _text.text.trim().isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _seedIfEmpty());
  }

  /// 服务端返回自己的评论（编辑态）后填入；用户已经打了字就不覆盖。
  void _seedIfEmpty() {
    final mine = widget.myComment;
    if (!mounted || mine == null || _text.text.trim().isNotEmpty) return;
    setState(() {
      _text.text = mine.content;
      _rating = mine.rating;
    });
  }

  @override
  void dispose() {
    debugPrint('[cmt] composer#$_id dispose');
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var star = 1; star <= 5; star++)
                Semantics(
                  button: true,
                  label: '$star 星',
                  child: GestureDetector(
                    onTap: () {
                      debugPrint('[cmt] star tap $star');
                      setState(() => _rating = _rating == star ? null : star);
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xxs),
                      child: Icon(
                        star <= (_rating ?? 0)
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        size: 28,
                        color: star <= (_rating ?? 0)
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  _rating == null ? '评分可选，再点一次取消' : '$_rating 星',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          prism.TextField(
            controller: _text,
            focusNode: _focus,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            buildCounter:
                (
                  context, {
                  required int currentLength,
                  required int? maxLength,
                  required bool isFocused,
                }) => Text(
                  '$currentLength/${maxLength ?? 1000}',
                  style: prism.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
            decoration: const prism.InputDecoration(
              hintText: '说说它好不好用，或者哪里有问题',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (context, value, _) {
              final enabled = commentCanSubmit(
                signedIn: true,
                content: value.text,
                submitting: widget.submitting,
              );
              return SizedBox(
                width: double.infinity,
                child: prism.TonalButton(
                  label: widget.submitting
                      ? '提交中…'
                      : commentSubmitLabel(editing: widget.myComment != null),
                  onPressed: enabled
                      ? () => widget.onSubmit(_text.text, _rating)
                      : null,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CommentSkeleton extends StatelessWidget {
  const _CommentSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 2; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.card),
            child: AppCard(
              child: Row(
                children: [
                  prism.SkeletonPill(width: 36, height: 36),
                  SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        prism.SkeletonText(width: 100),
                        SizedBox(height: AppSpacing.xs),
                        prism.SkeletonText(width: 220),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
