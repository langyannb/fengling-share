import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction, TextInputType;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/glass_input.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/social.dart';
import '../theme/tokens.dart';

/// 群聊 / 私聊共用的底部输入区：附件 → 胶囊输入框 → 圆形发送。
///
/// 样式全部落在 prism 原生组件上（[GlassInputShell] 的液体玻璃、
/// [prism.TextField]、[prism.IconButton.filled]、[prism.PopupAnchor]），
/// 两个页面只是回调与顶部附加区不同。
///
/// 回车只换行、不发送（`TextInputAction.newline`），发送只走右侧按钮；发送后
/// 由调用方保持焦点，键盘不下沉。
class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSend,
    required this.onImage,
    required this.onVideo,
    this.quote,
    this.onQuoteClose,
    this.header,
    this.attaching = false,
    this.allowVideo = true,
    this.maxLength = 500,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  /// 输入框上方待引用的消息；null = 不引用。
  final SocialMessage? quote;
  final VoidCallback? onQuoteClose;

  /// 引用条上方的附加区（群聊的 @ 面板 / 禁言提示），私聊不传。
  final Widget? header;

  /// 正在选图 / 选视频时禁用附件入口。
  final bool attaching;
  final bool allowVideo;
  final int maxLength;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final quote = this.quote;
    final header = this.header;
    return SafeArea(
      top: false,
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?header,
            if (quote != null)
              _QuoteBar(
                quote: quote,
                onClose: onQuoteClose ?? () {},
              ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _AttachButton(
                    enabled: !attaching,
                    allowVideo: allowVideo,
                    onImage: onImage,
                    onVideo: onVideo,
                  ),
                  Expanded(child: _inputPill(context, scheme)),
                  const SizedBox(width: AppSpacing.xs),
                  _SendButton(controller: controller, onSend: onSend),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 液体玻璃圆角输入区：多行自适应（1~5 行），超出后在框内滚动。
  Widget _inputPill(BuildContext context, prism.ColorScheme scheme) {
    return GlassInputShell(
      focusNode: focusNode,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 1,
        ),
        child: prism.TextField(
          controller: controller,
          focusNode: focusNode,
          minLines: 1,
          maxLines: 5,
          maxLength: maxLength,
          // 移动端回车换行，不发送；发送只走右边那颗按钮。
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          // 行高钉死：中文字体回退的 ascent/descent 比拉丁字体大，不强制
          // strut 时 prism/Flutter 会按字体度量把每行撑高。
          style: prism.AppTextStyle.callout
              .of(context)
              .copyWith(color: scheme.onSurface, height: 1.3),
          strutStyle: const StrutStyle(height: 1.3, forceStrutHeight: true),
          decoration: const prism.InputDecoration(
            hintText: '消息',
            counterText: '',
            isDense: true,
            filled: false,
            border: prism.NoInputBorder(),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}

/// 附件入口：一个回形针，点开是「图片 / 视频」。
class _AttachButton extends StatelessWidget {
  const _AttachButton({
    required this.enabled,
    required this.allowVideo,
    required this.onImage,
    required this.onVideo,
  });

  final bool enabled;
  final bool allowVideo;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  @override
  Widget build(BuildContext context) {
    return prism.PopupAnchor(
      targetBuilder: (open) => prism.IconButton(
        onPressed: enabled ? open : null,
        icon: const Icon(CupertinoIcons.paperclip, size: 22),
        tooltip: '附件',
      ),
      popupBuilder: (_) => prism.PopupMenu(
        items: [
          prism.PopupMenuItem(label: '图片', onPressed: onImage),
          if (allowVideo)
            prism.PopupMenuItem(label: '视频', onPressed: onVideo),
        ],
      ),
    );
  }
}

/// 发送键：有内容才点亮（Telegram 的圆形箭头），点完保持焦点。
class _SendButton extends StatelessWidget {
  const _SendButton({required this.controller, required this.onSend});

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final ready = value.text.trim().isNotEmpty;
        return prism.IconButton.filled(
          onPressed: ready ? onSend : null,
          // 显式给图标色：filled 按钮的 onPrimary 在部分主题/父 IconTheme
          // 下没有落下来，真机上出现过蓝圆里看不见飞机的样子。
          icon: Icon(
            CupertinoIcons.paperplane_fill,
            size: 18,
            color: ready
                ? scheme.onPrimary
                : scheme.onSurface.withValues(alpha: 0.38),
          ),
          tooltip: '发送',
        );
      },
    );
  }
}

/// 输入框上方待引用的缩略条：头像 + 昵称 + 原文摘要，点 × 取消引用。
class _QuoteBar extends StatelessWidget {
  const _QuoteBar({required this.quote, required this.onClose});

  final SocialMessage quote;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final initial = quote.nickname.trim().isEmpty
        ? '?'
        : quote.nickname.trim().substring(0, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        0,
      ),
      child: prism.Surface(
        color: scheme.surface,
        shape: prism.AppShape.sm,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.xxs,
            AppSpacing.xxs,
            AppSpacing.xxs,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 28,
                child: FadeInImageBox(
                  url: quote.avatar,
                  radius: 14,
                  fallback: Container(
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      shape: prism.AppShape.circle,
                    ),
                    child: Text(
                      initial,
                      style: prism.AppTextStyle.caption2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.primary),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Container(
                width: 2,
                height: 30,
                decoration: ShapeDecoration(
                  color: scheme.primary,
                  shape: prism.AppShape.full,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '引用 ${quote.nickname}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.caption2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.primary),
                    ),
                    Text(
                      quote.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                // 36dp 的点击区：图标本身 18dp，手指很难点准。
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      size: 18,
                      color: scheme.onSurfaceVariant,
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
