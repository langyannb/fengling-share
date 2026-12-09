import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyph, GlyphIcon, Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/motion/press_scale.dart';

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
      leading: leading,
      actions: actions,
      centerTitle: false,
      titleTextStyle: titleStyle
          ?.of(context)
          .copyWith(color: prism.Theme.of(context).colorScheme.onSurface),
    );
  }

  /// 返回按钮：FlClash 同款圆形玻璃片；玻璃关掉时退化成带 1px 边的纯色圆片。
  static Widget back(BuildContext context) => circleBack(context);

  static Widget circleBack(BuildContext context) => glassCircle(
    context,
    glyph: Glyphs.backFor(prism.Theme.of(context).platform),
    tooltip: '返回',
    onPressed: () => Navigator.of(context).maybePop(),
  );

  /// 网页页的关闭键等也走这一颗，只换字形和动作。
  static Widget glassCircle(
    BuildContext context, {
    required Glyph glyph,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    final glass = prism.LiquidGlassScope.of(context);
    final scheme = prism.Theme.of(context).colorScheme;
    Widget button = prism.TonalButtonTheme(
      glass: glass,
      child: prism.IconButton(
        onPressed: onPressed,
        icon: GlyphIcon(glyph),
        tooltip: tooltip,
      ),
    );
    if (!glass) {
      button = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.onSurface.withValues(alpha: 0.12)),
        ),
        child: button,
      );
    }
    return PressScale(
      pressedScale: 0.96,
      enableLongPress: false,
      onPressDown: HapticFeedback.selectionClick,
      child: button,
    );
  }
}
