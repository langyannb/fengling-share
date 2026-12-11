import 'package:flutter/widgets.dart';

import '../../theme/glass.dart';
import '../../theme/tokens.dart';

/// 输入框 / 搜索框的液体玻璃外壳：prism `LiquidGlass`（经 [GlassSurface]，
/// 无 shader 时自动退到真模糊）+ 聚焦时 1.01 的轻微放大。
///
/// 玻璃只包外壳，输入控件自己仍要 `filled: false`，否则实心填充会把玻璃
/// 盖掉。动效只做缩放，不做位移或弹跳。
class GlassInputShell extends StatelessWidget {
  const GlassInputShell({
    super.key,
    required this.child,
    this.focusNode,
    this.radius = 22,
  });

  final Widget child;
  final FocusNode? focusNode;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shell = GlassSurface(
      layer: AppGlassLayer.glass,
      radius: radius,
      padding: EdgeInsets.zero,
      child: child,
    );
    final node = focusNode;
    if (node == null) return shell;
    return ListenableBuilder(
      listenable: node,
      builder: (context, _) => AnimatedScale(
        scale: node.hasFocus ? 1.01 : 1,
        duration: disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: shell,
      ),
    );
  }
}
