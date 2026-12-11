import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction, TextInputType;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// 评论输入：prism 胶囊输入框 + 圆形发送键。
///
/// 不复用 `social/chat_composer.dart` 的 [ChatComposer]：那是聊天语义——
/// 附件入口、引用条、@ 面板、「发送后保持焦点不让键盘下沉」，评论一个都用不上，
/// 硬套只会把附件键和引用条带进评论区。这里只保留输入与提交两个动作，
/// 外观与聊天输入条一致：`prism.Surface` + `AppShape.full` + 无描边 `TextField`。
class CommentComposer extends StatelessWidget {
  const CommentComposer({
    super.key,
    required this.controller,
    required this.onSubmit,
    this.tooltip = '发表评论',
    this.hintText = '说说它好不好用，或者哪里有问题',
    this.minLines = 3,
    this.maxLines = 6,
    this.maxLength = 1000,
  });

  final TextEditingController controller;

  /// null 时发送键变灰（内容为空或正在提交）。
  final VoidCallback? onSubmit;
  final String tooltip;
  final String hintText;
  final int minLines;
  final int maxLines;
  final int maxLength;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: prism.Surface(
            color: scheme.surfaceContainerHigh,
            shape: prism.AppShape.full,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 9,
              ),
              child: prism.TextField(
                controller: controller,
                minLines: minLines,
                maxLines: maxLines,
                maxLength: maxLength,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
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
          ),
        ),
        const SizedBox(width: 8),
        prism.IconButton.filled(
          onPressed: onSubmit,
          icon: const Icon(CupertinoIcons.paperplane_fill, size: 18),
          tooltip: tooltip,
        ),
      ],
    );
  }
}
