import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../core/tapdbg.dart';
import '../../theme/glass.dart';
import '../../theme/tokens.dart';
import '../motion/press_scale.dart';
import 'scroll_glass.dart';

/// 内容卡片：玻璃/纯色双路径，统一圆角、内边距与按压反馈。
///
/// 玻璃走 [GlassSurface]（shader 可用用 shader，否则 fallback），滚动中自动
/// 退回纯色；[AppGlassLayer.flat] 永远走纯色。纯色路径复用 prism.Card，
/// 保留它自带的 ink/焦点/无障碍语义。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppRadii.card,
    this.glass = AppGlassLayer.card,
    this.fill,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final double radius;
  final AppGlassLayer glass;

  /// 纯色路径的填充色；玻璃路径由 prism 的 tint 决定。
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final mode = GlassModeScope.modeOf(context);
    final degrade =
        glass == AppGlassLayer.flat || ScrollGlassScope.scrollingOf(context);
    tapdbg('CARD e=${identityHashCode(context)} degrade=$degrade '
        'mode=$mode glass=$glass onTap=${onTap != null}');
    if (degrade || mode == GlassMode.off) {
      return PressScale(
        child: prism.Card(
          radius: radius,
          padding: padding,
          fill: fill,
          onPressed: onTap,
          child: child,
        ),
      );
    }
    return PressScale(
      onTap: onTap,
      child: GlassSurface(
        mode: mode,
        radius: radius,
        padding: padding,
        child: child,
      ),
    );
  }
}
