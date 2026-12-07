import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/remote_image.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../theme/tokens.dart';
import 'chat_store.dart';
import 'chat_timeline.dart';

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

  /// 长按菜单；私聊不传，沿用原来的「长按自己消息撤回」。
  final List<prism.PopupMenuItem> Function(BuildContext context)? menuBuilder;

  /// 点引用块：跳到被引用的原消息。
  final void Function(int messageId)? onQuoteTap;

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
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      padding: atMe
          ? const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs,
            )
          : EdgeInsets.zero,
      decoration: atMe
          ? BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              borderRadius: AppRadii.circular(AppRadii.sm),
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

    // 群聊走统一长按菜单；私聊不传 menuBuilder，保留气泡自带的撤回长按。
    if (menuBuilder != null) {
      body = prism.ContextMenuRegion(menuBuilder: menuBuilder!, child: body);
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
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        borderRadius: AppRadii.circular(AppRadii.sm),
      ),
      child: column,
    );
  }

  List<Widget> _dividers(BuildContext context) => [
    if (dayLabel != null) _DayLabel(label: dayLabel!),
    if (showUnreadDivider) const _UnreadDivider(),
  ];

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
        ),
      );
    } else if (message != null && message.isVideo) {
      content = _VideoThumb(
        width: message.videoW,
        height: message.videoH,
        duration: message.videoDuration,
        onTap: () => onVideo(message.video),
      );
    } else if (pending != null && pending.isVideo) {
      content = _VideoThumb(
        width: pending.videoW,
        height: pending.videoH,
        duration: pending.videoDuration,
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
    final bubble = GestureDetector(
      onTap: failed ? onRetry : null,
      // 群聊的长按交给 ContextMenuRegion；这里只给私聊留原位撤回。
      onLongPress:
          menuBuilder == null && mine && message != null && !recalled && !failed
          ? onRecall
          : null,
      child: Container(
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
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(mine ? AppRadii.md : AppRadii.xs),
            topRight: Radius.circular(mine ? AppRadii.xs : AppRadii.md),
            bottomLeft: const Radius.circular(AppRadii.md),
            bottomRight: const Radius.circular(AppRadii.md),
          ),
          border: failed ? Border.all(color: scheme.error, width: 1.5) : null,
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
                  decoration: BoxDecoration(
                    color: foreground.withValues(alpha: 0.10),
                    borderRadius: AppRadii.circular(AppRadii.xs),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 2,
                        height: 28,
                        decoration: BoxDecoration(
                          color: foreground.withValues(alpha: 0.5),
                          borderRadius: AppRadii.circular(AppRadii.pill),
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
                                    color: foreground.withValues(alpha: 0.9),
                                  ),
                            ),
                            Text(
                              quoteContent,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: prism.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(
                                    color: foreground.withValues(alpha: 0.7),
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
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: AppRadii.circular(AppRadii.pill),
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

class _VideoThumb extends StatelessWidget {
  const _VideoThumb({
    required this.width,
    required this.height,
    required this.duration,
    this.onTap,
  });

  final int width;
  final int height;
  final int duration;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = _imageSize(width <= 0 ? 16 : width, height <= 0 ? 9 : height);
    final total = duration > 0
        ? '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}'
        : '';
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: AppRadii.circular(AppRadii.sm),
        child: Container(
          width: size.width,
          height: size.height,
          color: const Color(0xFF202124),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(
                CupertinoIcons.play_circle_fill,
                size: 40,
                color: Color(0xCCFFFFFF),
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
