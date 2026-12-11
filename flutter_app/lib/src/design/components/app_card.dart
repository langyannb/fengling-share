import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';
import '../motion/press_scale.dart';

/// 内容卡片：实心主题面 + 统一圆角、内边距与按压反馈。
///
/// 内容不浮于任何东西之上，所以永远实心（玻璃只给浮层，见 `docs/glass-zoning.md`）。
/// 底色走 prism 的 `raisedSurfaceLevel`：浅色 `surfaceBright`、深色
/// `surfaceContainer`、纯黑模式自动再压一档；玻璃时代卡片底色来自 shader 的
/// tint，改成实心后深浅两档的色差全靠这一档，不要在这里另行调透明度。
///
/// 深色下相邻卡只剩色差，补 [solidEdgeOf] 那条 1px 边把边界钉住（浅色靠阴影就够）。
///
/// 点击一律由外层 [PressScale] 接，卡片的命中结构不随外观变化。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppRadii.card,
    this.fill,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final double radius;

  /// 覆盖默认的主题面（分类胶囊这类要自带底色）；给了就不再加分界边。
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    // 只有卡片的「面」跟着按压缩，里面的图标和文字反向缩放、原地不动。
    final content = PressInvariant(child: child);
    final card = prism.Card(
      radius: radius,
      padding: padding,
      fill: fill,
      // 点击由外层接：inert 保留正常内容色，只关掉 prism 自己的按压。
      inert: true,
      child: content,
    );
    final edge = fill == null ? solidEdgeOf(scheme) : null;
    return PressScale(
      onTap: onTap,
      child: edge == null
          ? card
          : DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: edge),
              ),
              child: card,
            ),
    );
  }
}
