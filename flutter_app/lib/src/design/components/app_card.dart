import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';
import '../motion/press_scale.dart';

/// 内容卡片：玻璃面 + 统一圆角、内边距与按压反馈。
///
/// 外观只由「画质档位」决定，滚动与按压都不换面：以前滚动中会退回纯色，
/// 手指一动卡片就闪一下白，滑到顶/底回弹时更是停在纯色上。现在只有
/// [AppGlassLayer.flat]（搜索框这类本来就不要玻璃的）和画质为「无」时才画
/// 平面，其余一律走同一条玻璃路径。
///
/// 点击一律由外层 [PressScale] 接，卡片的命中结构不随外观变化。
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

  /// 平面路径的填充色；玻璃路径由 prism 的 tint 决定。
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final mode = GlassModeScope.modeOf(context);
    // 只有卡片的「面」跟着按压缩，里面的图标和文字反向缩放、原地不动。
    final content = PressInvariant(child: child);
    return PressScale(
      onTap: onTap,
      child: glass == AppGlassLayer.flat || mode == GlassMode.off
          ? prism.Card(
              radius: radius,
              padding: padding,
              fill: fill,
              // 点击由外层接：inert 保留正常内容色，只关掉 prism 自己的按压。
              inert: true,
              child: content,
            )
          : GlassSurface(
              mode: mode,
              radius: radius,
              padding: padding,
              child: content,
            ),
    );
  }
}
