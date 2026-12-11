import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction, TextInputType;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// 输入条里的胶囊输入框：prism 的 Surface 面 + 全圆角 + 无描边 TextField。
///
/// 聊天、私聊、评论共用一个，别在页面里再拼 Container + BoxDecoration。
class ComposerField extends StatelessWidget {
  const ComposerField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hintText = '消息',
    this.minLines = 1,
    this.maxLines = 6,
    this.maxLength = 500,
    this.autofocus = false,
    this.keyboardType = TextInputType.multiline,
    this.textInputAction = TextInputAction.newline,
    this.onSubmitted,
    this.fill,
    this.padding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 9,
    ),
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final int minLines;
  final int maxLines;
  final int? maxLength;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// 输入框的填充色；默认页面面色（聊天条上的那颗）。
  final Color? fill;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.Surface(
      color: fill ?? scheme.surface,
      shape: prism.AppShape.full,
      child: Padding(
        padding: padding,
        child: prism.TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onSubmitted: onSubmitted,
          style: prism.AppTextStyle.callout
              .of(context)
              .copyWith(color: scheme.onSurface),
          decoration: prism.InputDecoration(
            hintText: hintText,
            counterText: '',
            isDense: true,
            filled: false,
            border: const prism.NoInputBorder(),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}

/// 圆形发送键：prism 的填充图标按钮 + 纸飞机，跟聊天页那颗完全一样。
class ComposerSendButton extends StatelessWidget {
  const ComposerSendButton({
    super.key,
    required this.onPressed,
    this.tooltip = '发送',
  });

  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return prism.IconButton.filled(
      onPressed: onPressed,
      icon: const Icon(CupertinoIcons.paperplane_fill, size: 18),
      tooltip: tooltip,
    );
  }
}
