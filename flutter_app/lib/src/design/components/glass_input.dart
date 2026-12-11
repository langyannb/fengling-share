import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';

/// 输入框 / 搜索框的液体玻璃外壳：prism `LiquidGlass`（经 [GlassSurface]，
/// 无 shader 时自动退到真模糊）+ 聚焦时 spring 放大到 1.015、主色细边渐显。
///
/// 玻璃只包外壳，输入控件自己仍要 `filled: false`，否则实心填充会把玻璃
/// 盖掉。动效走 [AppMotion.settle]（prism dropletSpring 的 450ms 弹簧），
/// 不是线性 tween。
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
      builder: (context, _) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: node.hasFocus ? 1 : 0),
        duration: disableAnimationsOf(context) ? Duration.zero : AppMotion.release,
        curve: AppMotion.settle,
        builder: (context, value, child) {
          final focus = value.clamp(0.0, 1.0).toDouble();
          final scheme = prism.Theme.of(context).colorScheme;
          return Transform.scale(
            scale: 1 + 0.015 * focus,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.32 * focus),
                ),
              ),
              child: child,
            ),
          );
        },
        child: shell,
      ),
    );
  }
}
