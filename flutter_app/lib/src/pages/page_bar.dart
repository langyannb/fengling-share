import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

/// 页面内容的起点：`PrismScaffold` 把 bar 的高度写进 body 的 MediaQuery
/// top padding，页面得在 body 里让开这一段；在页面自己的 build 里读
/// MediaQuery 拿不到它（那时还在 scaffold 外面），所以要包一层 widget。
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: child,
      );
}

/// 页面的 bar。prism 的 [prism.AppBar] 不是 PreferredSizeWidget，
/// 这里补上高度，交给 `PrismScaffold.bar`。
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar({super.key, this.title, this.leading, this.actions = const []});

  final String? title;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(prism.pageToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return prism.AppBar(
      title: title == null ? null : Text(title),
      leading: leading,
      actions: actions,
      centerTitle: false,
    );
  }

  /// 返回按钮（CardPageRoute 自带左滑返回，这只补可见的入口）。
  static Widget back(BuildContext context) => prism.IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const GlyphIcon(Glyphs.chevronBack),
        tooltip: '返回',
      );
}
