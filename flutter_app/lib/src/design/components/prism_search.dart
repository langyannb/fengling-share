import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../pages/page_bar.dart';
import 'glass_input.dart';

/// 全 App 统一的搜索输入：prism 的 SearchField，套一层液体玻璃外壳。
///
/// 单独抽出来是为了「分类页」「群成员」「聊天记录」「全局搜索」看起来是同一个控件：
/// 之前各页要么不填底色（只剩一个放大镜），要么自己调间距。玻璃由
/// [GlassInputShell] 统一给，SearchField 自己保持透明填充，别再加实心底。
class PrismSearchField extends StatelessWidget {
  const PrismSearchField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hintText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return GlassInputShell(
      focusNode: focusNode,
      child: prism.SearchField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        hintText: hintText,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}

/// 搜索页骨架：左上角圆形返回 + 栏里就是搜索框（iOS 那种），下面是结果。
///
/// 全局搜索、群成员、聊天记录都用它，不再各写一份「标题栏 + 正文里塞搜索框」。
class PrismSearchScaffold extends StatelessWidget {
  const PrismSearchScaffold({
    super.key,
    required this.controller,
    required this.body,
    this.focusNode,
    this.hintText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.actions = const [],
  });

  final TextEditingController controller;
  final Widget body;
  final FocusNode? focusNode;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        leading: PageBar.circleBack(context),
        titleWidget: PrismSearchField(
          controller: controller,
          focusNode: focusNode,
          hintText: hintText,
          autofocus: autofocus,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        actions: actions,
      ),
      body: PageBody(child: body),
    );
  }
}
