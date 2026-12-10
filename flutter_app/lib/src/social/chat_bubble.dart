import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/remote_image.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/press_scale.dart';
import '../models/social.dart';
import '../theme/tokens.dart';
import 'chat_store.dart';
import 'video_cover.dart';

export 'chat_timeline.dart' show chatNeedsTime;

/// 群聊 / 私聊共用的气泡行：时间锚点、头像、左右布局、图片/视频/文字、
/// 发送中/失败状态；私聊复用同一套，不另写渲染。
class ChatMessageRow extends StatelessWidget {
  const ChatMessageRow({
    super.key,
    required this.entry,
    required this.myId,
    required this.showTime,
    required this.onRetry,
    required this.onRecall,
    required this.onImage,
    required this.onVideo,
    this.dayLabel,
    this.showUnreadDivider = false,
    this.highlighted = false,
    this.menuBuilder,
    this.onQuoteTap,
    this.onReply,
  });

  final ChatEntry entry;
  final int myId;

  /// 与上一条（更早）消息相隔 5 分钟以上时，在气泡上方显示一次时间。
  final bool showTime;
  final VoidCallback onRetry;
  final VoidCallback onRecall;
  final void Function(String url) onImage;
  final void Function(String url) onVideo;

  /// 跨天时这一行上方的日期分隔（今天 / 昨天 / 星期X / yyyy年M月d日）。
  final String? dayLabel;

  /// 这一行上方是「以下是新消息」分界线。
  final bool showUnreadDivider;

  /// 从引用块跳转过来时短暂高亮。
  final bool highlighted;

  /// 长按菜单（复制 / 引用 / 撤回）；null 时退回「长按自己的消息撤回」。
  final List<prism.PopupMenuItem> Function(BuildContext context)? menuBuilder;

  /// 点引用块：跳到被引用的原消息。
  final void Function(int messageId)? onQuoteTap;

  /// 向右拖动这条消息时引用它；null 就没有这个手势。
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    final message = entry.message;
    final pending = entry.pending;
    final scheme = prism.Theme.of(context).colorScheme;

    if (message != null && message.isSystem) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._dividers(context),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Center(
              child: Text(
                message.content.isEmpty
                    ? '${message.nickname} 加入/退出了群聊'
                    : message.content,
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      );
    }

    // pending 都是自己发的（服务端消息才有 userId）；否则自己的 pending 会跑到左边。
    final mine = message == null || message.userId == myId;
    final nickname = message?.nickname ?? pending?.nickname ?? '';
    final atMe = message?.atMe(myId) ?? false;
    final time =
        message?.displayTime ??
        (pending != null && pending.createdAt.length >= 16
            ? pending.createdAt.substring(11, 16)
            : '');

    Widget body = Container(
      // 同一组内 4dp、组与组之间 12dp：Telegram 的疏密节奏。
      margin: EdgeInsets.only(
        bottom: showTime ? AppSpacing.sm : AppSpacing.xxs,
      ),
      padding: atMe
          ? const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs,
            )
          : EdgeInsets.zero,
      decoration: atMe
          ? ShapeDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              shape: prism.AppShape.sm,
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!mine) ...[
            _Avatar(url: _avatarUrl(message), name: nickname),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!mine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2, left: 2),
                    child: Text(
                      nickname,
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                if (atMe)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '@你',
                      style: prism.AppTextStyle.caption2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.primary),
                    ),
                  ),
                _bubble(context, mine: mine),
                _statusLine(context),
              ],
            ),
          ),
          if (mine) const SizedBox(width: AppSpacing.xs),
          if (mine) _Avatar(url: _avatarUrl(message), name: nickname),
        ],
      ),
    );

    // 长按菜单不在这里包：prism 的 ContextMenuRegion 靠手势竞技场抢长按，
    // 列表里会和滚动/侧滑抢输，菜单弹不出来。改由 PressScale 的原始指针
    // 计时回调 `_openMenu` 直接开 prism 的锚定弹窗。

    final reply = onReply;
    if (reply != null && message != null && !message.isRecalled) {
      body = _ReplySwipe(
        key: ValueKey(entry.id > 0 ? 'reply-${entry.id}' : entry.clientMsgId),
        onReply: reply,
        child: body,
      );
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._dividers(context),
        if (showTime && time.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Center(
              child: Text(
                time,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        body,
      ],
    );

    if (!highlighted) return column;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: ShapeDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        shape: prism.AppShape.sm,
      ),
      child: column,
    );
  }

  List<Widget> _dividers(BuildContext context) => [
    if (dayLabel != null) _DayLabel(label: dayLabel!),
    if (showUnreadDivider) const _UnreadDivider(),
  ];

  /// 长按操作菜单：prism 的锚定弹窗，锚点取手指按下处，气泡矩形作为
  /// `avoid`，有空间弹在上面、没有就弹在下面。
  void _openMenu(BuildContext context, Offset globalPosition) {
    final items = menuBuilder?.call(context) ?? const <prism.PopupMenuItem>[];
    if (items.isEmpty) return;
    final navigator = Navigator.maybeOf(context);
    final navigatorBox = navigator?.context.findRenderObject();
    final box = context.findRenderObject();
    if (navigator == null ||
        navigatorBox is! RenderBox ||
        box is! RenderBox ||
        !box.hasSize) {
      return;
    }
    final point = navigatorBox.globalToLocal(globalPosition);
    final rowRect =
        box.localToGlobal(Offset.zero, ancestor: navigatorBox) & box.size;
    navigator.push(
      prism.AnchoredPopupRoute<void>(
        barrierLabel: '关闭',
        placement: prism.PopupPlacement.belowPoint,
        elevated: prism.ElevatedSurfaceTheme.isIn(context),
        anchorOf: () => point & Size.zero,
        avoid: rowRect,
        builder: (_) => prism.PopupMenu(items: items),
      ),
    );
  }

  Widget _bubble(BuildContext context, {required bool mine}) {
    final message = entry.message;
    final pending = entry.pending;
    final scheme = prism.Theme.of(context).colorScheme;
    final recalled = message?.isRecalled ?? false;
    final failed = entry.status == SendStatus.failed;
    final background = mine ? scheme.primary : scheme.surfaceContainerHigh;
    final foreground = mine ? scheme.onPrimary : scheme.onSurface;

    Widget content;
    if (recalled) {
      content = Text(
        '已撤回',
        style: prism.AppTextStyle.footnote
            .of(context)
            .copyWith(
              color: foreground.withValues(alpha: 0.7),
              fontStyle: FontStyle.italic,
            ),
      );
    } else if (pending != null &&
        pending.isImage &&
        pending.localImagePath.isNotEmpty) {
      content = ClipRRect(
        borderRadius: AppRadii.circular(AppRadii.sm),
        child: Image.file(
          File(pending.localImagePath),
          width: 180,
          height: 180,
          // 相册原图动辄 12MP，不按显示尺寸解码，旧机发一张图就掉帧。
          cacheWidth: (180 * MediaQuery.devicePixelRatioOf(context)).round(),
          fit: BoxFit.cover,
        ),
      );
    } else if (message != null && message.hasImage) {
      final size = _imageSize(message.imageW, message.imageH);
      content = GestureDetector(
        onTap: () => onImage(message.image),
        child: RemoteImage(
          url: message.image,
          width: size.width,
          height: size.height,
          radius: AppRadii.sm,
          fallback: _MediaSkeleton(width: size.width, height: size.height),
        ),
      );
    } else if (message != null && message.isVideo) {
      content = _VideoThumb(
        width: message.videoW,
        height: message.videoH,
        duration: message.videoDuration,
        src: message.video,
        onTap: () => onVideo(message.video),
      );
    } else if (pending != null && pending.isVideo) {
      content = _VideoThumb(
        width: pending.videoW,
        height: pending.videoH,
        duration: pending.videoDuration,
        // 自己的消息本地文件就在手边，优先用它出封面，不必等上传后的地址。
        src: pending.localVideoPath.isNotEmpty
            ? pending.localVideoPath
            : pending.video,
        onTap: pending.video.isEmpty || failed
            ? null
            : () => onVideo(pending.video),
      );
    } else {
      final text = message?.content ?? pending?.content ?? '';
      content = Text(
        text,
        style: prism.AppTextStyle.callout
            .of(context)
            .copyWith(color: foreground),
      );
    }

    final quoteId = message?.quoteId ?? pending?.quoteId ?? 0;
    final quoteNickname =
        message?.quoteNickname ?? pending?.quoteNickname ?? '';
    final quoteContent = message?.quoteContent ?? pending?.quoteContent ?? '';
    final hasQuote = quoteId > 0 && quoteNickname.isNotEmpty && !recalled;
    // iOS 观感：连续圆角（superellipse），贴着自己那侧更小，层次靠底色不靠描边。
    final radius = BorderRadius.only(
      topLeft: Radius.circular(mine ? AppRadii.md : AppRadii.xs),
      topRight: Radius.circular(mine ? AppRadii.xs : AppRadii.md),
      bottomLeft: const Radius.circular(AppRadii.md),
      bottomRight: const Radius.circular(AppRadii.md),
    );
    Widget bubble = GestureDetector(
      onTap: failed ? onRetry : null,
      // 有菜单时交给 PressScale 的指针计时；没有菜单就退回原位撤回。
      onLongPress:
          menuBuilder == null && mine && message != null && !recalled && !failed
          ? onRecall
          : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.sizeOf(context).width *
              (pending?.isImage == true ||
                      pending?.isVideo == true ||
                      (message?.hasImage ?? false) ||
                      (message?.isVideo ?? false)
                  ? 0.62
                  : 0.72),
        ),
        child: prism.Surface(
          color: background,
          shape: prism.AppShape.of(radius).copyWith(
            side: failed
                ? BorderSide(color: scheme.error, width: 1.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasQuote)
                  GestureDetector(
                    onTap: onQuoteTap == null ? null : () => onQuoteTap!(quoteId),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xs,
                        AppSpacing.xxs,
                        AppSpacing.xs,
                        AppSpacing.xxs,
                      ),
                      margin: const EdgeInsets.only(bottom: AppSpacing.xxs),
                      decoration: ShapeDecoration(
                        color: foreground.withValues(alpha: 0.10),
                        shape: prism.AppShape.xs,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 2,
                            height: 28,
                            decoration: ShapeDecoration(
                              color: foreground.withValues(alpha: 0.5),
                              shape: prism.AppShape.full,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  quoteNickname,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: prism.AppTextStyle.caption2
                                      .of(context, emphasized: true)
                                      .copyWith(
                                        color: foreground.withValues(
                                          alpha: 0.9,
                                        ),
                                      ),
                                ),
                                Text(
                                  quoteContent,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: prism.AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(
                                        color: foreground.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                content,
              ],
            ),
          ),
        ),
      ),
    );

    // 长按气泡缩到 0.97；群聊的菜单由 PressScale 的原始指针计时打开。
    bubble = PressScale(
      pressedScale: 1,
      longPressScale: 0.97,
      onLongPressAt: menuBuilder == null
          ? null
          : (at) => _openMenu(context, at),
      child: bubble,
    );
    return entry.status == SendStatus.pending
        ? Opacity(opacity: 0.7, child: bubble)
        : bubble;
  }

  Widget _statusLine(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final failed = entry.status == SendStatus.failed;
    final pending = entry.status == SendStatus.pending;
    final error = entry.pending?.error ?? '';
    // 时间只在组首上方显示一次（build 里的锚点）；成功消息下面不再重复。
    final label = failed
        ? '发送失败 · 点击重试'
        : pending
        ? '发送中…'
        : '';
    if (label.isEmpty && error.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label.isNotEmpty)
            Text(
              label,
              style: prism.AppTextStyle.caption2
                  .of(context, emphasized: failed)
                  .copyWith(
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
            ),
          if (failed && error.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 向右拖动引用（Telegram 手势）：越过 22% 宽度松手触发，没到就回弹。
///
/// 阈值、拖动位移和回弹动画都用 [Dismissible]，不自己写拖动状态机；
/// `confirmDismiss` 永远返回 false，所以消息不会被移出列表。
class _ReplySwipe extends StatelessWidget {
  const _ReplySwipe({super.key, required this.onReply, required this.child});

  final VoidCallback onReply;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Dismissible(
      key: const ValueKey('reply'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.22},
      movementDuration: AppMotion.exit,
      background: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.xs),
          child: Icon(CupertinoIcons.reply, size: 20, color: scheme.primary),
        ),
      ),
      confirmDismiss: (_) async {
        onReply();
        return false;
      },
      child: child,
    );
  }
}

/// 反向消息列表顶部的「更早消息」状态：加载中 / 失败重试 / 还有更多 / 到头。
class ChatOlderLoader extends StatelessWidget {
  const ChatOlderLoader({
    super.key,
    required this.loading,
    required this.error,
    required this.hasMore,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final bool hasMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: prism.SkeletonText(width: 80)),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(
          child: prism.TonalButton(label: '加载更早的消息失败，点此重试', onPressed: onRetry),
        ),
      );
    }
    if (hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Center(child: prism.SkeletonText(width: 60)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Center(
        child: Text(
          '没有更早的消息了',
          style: prism.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// 断线时列表顶部那条细提示条；connected 时不显示。
class ChatOfflineBanner extends StatelessWidget {
  const ChatOfflineBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs + 1),
      color: scheme.errorContainer,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GlyphIcon(Glyphs.eyeOff, size: 12, color: scheme.onErrorContainer),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            text,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onErrorContainer),
          ),
        ],
      ),
    );
  }
}

String _avatarUrl(SocialMessage? message) =>
    message == null ? '' : message.avatar;

/// 日期分隔（今天 / 昨天 / 星期X / yyyy年M月d日），参照 Telegram 的居中胶囊。
class _DayLabel extends StatelessWidget {
  const _DayLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(
        bottom: AppSpacing.sm,
        top: AppSpacing.xxs,
      ),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 2,
          ),
          decoration: ShapeDecoration(
            color: scheme.surfaceContainerHigh,
            shape: prism.AppShape.full,
          ),
          child: Text(
            label,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

/// 「以下是新消息」细线，参照微信 / Telegram 的未读分界。
class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final line = Expanded(
      child: Container(
        height: 1,
        color: scheme.primary.withValues(alpha: 0.35),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              '以下是新消息',
              style: prism.AppTextStyle.caption2
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.primary),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

Size _imageSize(int width, int height) {
  const maxWidth = 200.0;
  const maxHeight = 260.0;
  final w = width > 0 ? width.toDouble() : 4;
  final h = height > 0 ? height.toDouble() : 3;
  var outWidth = maxWidth;
  var outHeight = outWidth * h / w;
  if (outHeight > maxHeight) {
    outHeight = maxHeight;
    outWidth = outHeight * w / h;
  }
  return Size(outWidth, outHeight);
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim().substring(0, 1);
    return FadeInImageBox(
      url: url,
      width: 32,
      height: 32,
      radius: 16,
      fallback: Container(
        width: 32,
        height: 32,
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
    );
  }
}

/// 视频气泡：先画主题色占位，抽到首帧后淡入真封面。
///
/// 抽帧是异步的（见 [VideoCoverLoader]），列表滚动时不会同步解码视频；
/// 封面没出来之前也不是黑块，而是主题色渐变 + 播放图标。
class _VideoThumb extends StatefulWidget {
  const _VideoThumb({
    required this.width,
    required this.height,
    required this.duration,
    required this.src,
    this.onTap,
  });

  final int width;
  final int height;
  final int duration;

  /// 视频地址或本地文件路径；空串（已清理的视频）只画占位。
  final String src;
  final VoidCallback? onTap;

  @override
  State<_VideoThumb> createState() => _VideoThumbState();
}

class _VideoThumbState extends State<_VideoThumb> {
  String? _cover;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_VideoThumb old) {
    super.didUpdateWidget(old);
    if (old.src != widget.src) {
      _cover = null;
      _load();
    }
  }

  Future<void> _load() async {
    final src = widget.src;
    if (src.isEmpty) return;
    final path = await VideoCoverLoader.instance.cover(src);
    // 抽帧期间消息可能换了 src（例如本地文件换成上传后的地址）。
    if (!mounted || path == null || widget.src != src) return;
    setState(() => _cover = path);
  }

  @override
  Widget build(BuildContext context) {
    final size = _imageSize(
      widget.width <= 0 ? 16 : widget.width,
      widget.height <= 0 ? 9 : widget.height,
    );
    final total = widget.duration > 0
        ? '${widget.duration ~/ 60}:'
              '${(widget.duration % 60).toString().padLeft(2, '0')}'
        : '';
    final cover = _cover;
    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: AppRadii.circular(AppRadii.sm),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (cover != null)
                Image.file(
                  File(cover),
                  fit: BoxFit.cover,
                  // 存的是 640px 宽 JPEG，按气泡尺寸再解一次就够了。
                  cacheWidth:
                      (size.width * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  gaplessPlayback: true,
                  // 缓存目录被清理时回落到主题占位，别在聊天里抛红屏。
                  errorBuilder: (_, _, _) =>
                      _MediaSkeleton(width: size.width, height: size.height),
                )
              else
                _MediaSkeleton(width: size.width, height: size.height),
              Center(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0x33000000),
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(2),
                  child: const Icon(
                    CupertinoIcons.play_circle_fill,
                    size: 40,
                    color: Color(0xE6FFFFFF),
                  ),
                ),
              ),
              if (total.isNotEmpty)
                Positioned(
                  right: AppSpacing.xxs,
                  bottom: AppSpacing.xxs,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: AppRadii.circular(AppRadii.xs),
                    ),
                    child: Text(
                      total,
                      style: const TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 图片 / 视频加载前的骨架：主题色渐变而不是纯黑块。
class _MediaSkeleton extends StatelessWidget {
  const _MediaSkeleton({this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: 0.22),
            scheme.surfaceContainerHigh,
          ],
        ),
      ),
    );
  }
}
