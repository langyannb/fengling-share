import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../nav/predictive_back.dart';

/// 页面内容的起点：`PrismScaffold` 把 bar 的高度写进 body 的 MediaQuery
/// top padding，页面得在 body 里让开这一段；在页面自己的 build 里读
/// MediaQuery 拿不到它（那时还在 scaffold 外面），所以要包一层 widget。
///
/// 顺带在这里挂 [PredictiveBackScope]：每页一份，手势进来只有当前路由那份
/// 应答，页面自己的转场就能跟手。
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PredictiveBackScope(
    child: Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: child,
    ),
  );
}

/// 页面的 bar。prism 的 [prism.AppBar] 不是 PreferredSizeWidget，
/// 这里补上高度，交给 `PrismScaffold.bar`。
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar({
    super.key,
    this.title,
    this.titleWidget,
    this.leading,
    this.actions = const [],
    this.titleStyle,
    this.height = prism.pageToolbarHeight,
  });

  final String? title;

  /// 自绘标题（内置浏览器的地址栏）；给了就不再用 [title]。
  final Widget? titleWidget;
  final Widget? leading;
  final List<Widget> actions;

  /// 页面级标题的字号；不传就用 AppBar 默认的 title3。
  final prism.AppTextStyle? titleStyle;

  /// 栏的高度；0 表示这一页不要固定栏（首页把标题交给会滚走的 masthead），
  /// body 的顶部内边距就只剩状态栏。
  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    if (height <= 0) return const SizedBox.shrink();
    final title = this.title;
    final titleWidget = this.titleWidget;
    final titleStyle = this.titleStyle;
    return prism.AppBar(
      title: titleWidget ?? (title == null ? null : Text(title)),
      leading: leading,
      actions: actions,
      centerTitle: false,
      titleTextStyle: titleStyle
          ?.of(context)
          .copyWith(color: prism.Theme.of(context).colorScheme.onSurface),
    );
  }

  /// 返回按钮（CardPageRoute 自带左滑返回，这只补可见的入口）。
  static Widget back(BuildContext context) => prism.IconButton(
    onPressed: () => Navigator.of(context).maybePop(),
    icon: const GlyphIcon(Glyphs.chevronBack),
    tooltip: '返回',
  );

  /// 外观/设置用的圆形返回键：FlClash 实物里是一枚落在页面上的圆片。
  static Widget circleBack(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: prism.PressSurface(
        fill: prism.SurfaceLevel.card.colorOf(scheme),
        shape: prism.AppShape.circle,
        onPressed: () => Navigator.of(context).maybePop(),
        child: SizedBox.square(
          dimension: 40,
          child: Center(
            child: GlyphIcon(
              Glyphs.chevronBack,
              size: 20,
              color: scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
