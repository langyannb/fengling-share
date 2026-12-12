import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyph, Glyphs;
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
  const PageBar({
    super.key,
    this.title,
    this.titleWidget,
    this.leading,
    this.actions = const [],
    this.titleStyle,
  });

  final String? title;

  /// 自绘标题（内置浏览器的地址栏）；给了就不再用 [title]。
  final Widget? titleWidget;
  final Widget? leading;
  final List<Widget> actions;

  /// 页面级标题的字号；不传就用 AppBar 默认的 title3。
  final prism.AppTextStyle? titleStyle;

  @override
  Size get preferredSize => const Size.fromHeight(prism.pageToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final titleWidget = this.titleWidget;
    final titleStyle = this.titleStyle;
    return prism.AppBar(
      title: titleWidget ?? (title == null ? null : Text(title)),
      // prism 给 leading 的槽宽是 bar 按钮 + 两侧 inset（手机上 76dp），
      // 不包 Center 按钮会被撑成 76 的圆；FlClash 也是 Center 包一层。
      leading: leading == null ? null : Center(child: leading),
      actions: actions,
      centerTitle: false,
      titleTextStyle: titleStyle
          ?.of(context)
          .copyWith(color: prism.Theme.of(context).colorScheme.onSurface),
    );
  }

  /// 返回键照 FlClash：prism 原生 AppBarActionButton，外套
  /// BarItemPresence + ElasticPress，尺寸用 bar 档（44dp，和 FlClash 一致）。
  static Widget back(BuildContext context) => action(
    context,
    glyph: Glyphs.backFor(prism.Theme.of(context).platform),
    tooltip: '返回',
    onPressed: () => Navigator.of(context).maybePop(),
  );

  static Widget circleBack(BuildContext context) => back(context);

  /// 网页页的关闭键也走这一颗，只换字形和动作。
  ///
  /// prism 的图标集里没有齿轮之类的系统符号，[icon] 直接给一个 Cupertino 图标；
  /// [AppBarActionButton] 的 `icon` 会顶替字形，所以 [glyph] 仍是必填但不会画出来。
  static Widget action(
    BuildContext context, {
    Glyph? glyph,
    IconData? icon,
    required VoidCallback onPressed,
    String? tooltip,
    bool isLoading = false,
  }) {
    final button = prism.AppBarActionButton(
      data: prism.IconButtonData(
        glyph: glyph ?? Glyphs.more,
        onPressed: onPressed,
        tooltip: tooltip,
        isLoading: isLoading,
      ),
      icon: icon == null ? null : Icon(icon),
    );
    return prism.TonalButtonTheme(
      glass: prism.LiquidGlassScope.of(context),
      // 44dp/24 图标（prism 的 bar 档，= FlClash）。76dp 那个是 leading 槽被
      // 撑满的假象，已由上面的 Center 修掉，别再用 size 去补偿。
      size: prism.TonalButtonSize.bar,
      child: prism.BarItemPresence(
        child: prism.ElasticPress(enabled: !isLoading, child: button),
      ),
    );
  }
}
