import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';
import '../motion/press_scale.dart';
import 'scroll_glass.dart';

/// 内容卡片：玻璃/纯色双路径，统一圆角、内边距与按压反馈。
///
/// 玻璃走 [GlassSurface]（shader 可用用 shader，否则 fallback），滚动中自动
/// 退回纯色；[AppGlassLayer.flat] 永远走纯色。纯色路径复用 prism.Card 的
/// 绘制，点击一律由外层 [PressScale] 接。
///
/// 两条路径只换外观，不换命中结构：`PressScale` 的 tap 识别器必须在按下与
/// 抬起之间始终是同一个元素。以前纯色分支把点击交给 prism.Card、玻璃分支
/// 自己接，滚动降级正好落在一次轻点的按下与抬起之间时识别器就被换掉，
/// 第一次轻点只看到缩放、不跳转（体感「要点两次」）。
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
    return PressScale(
      onTap: onTap,
      child: degrade || mode == GlassMode.off
          ? prism.Card(
              radius: radius,
              padding: padding,
              fill: fill,
              // 点击由外层接：inert 保留正常内容色，只关掉 prism 自己的按压。
              inert: true,
              child: child,
            )
          : GlassSurface(
              mode: mode,
              radius: radius,
              padding: padding,
              child: child,
            ),
    );
  }
}
