import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';

/// 输入框的玻璃外壳：照 FlClash 的输入胶囊——prism `LiquidGlassStyle.pill`
/// 的玻璃面 + [prism.ElasticPress] 按压鼓胀（prism 自己的 311/0.593 弹簧，
/// 增长 1/8 边长），不再自己调 rim/blur，也不在聚焦时放大或加主色描边。
///
/// 多行输入（聊天/评论 1~5 行）保留固定 [radius]，所以不走 `GooSurface`
/// 的胶囊轮廓；搜索框那层胶囊与取消键融合见 `PrismSearchField`。
class GlassInputShell extends StatelessWidget {
  const GlassInputShell({
    super.key,
    required this.child,
    this.focusNode,
    this.radius = 22,
  });

  final Widget child;

  /// 兼容旧调用点；聚焦样式已交还 prism（触摸聚焦不再有额外装饰）。
  final FocusNode? focusNode;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.ElasticPress(
      child: GlassSurface(
        layer: AppGlassLayer.glass,
        radius: radius,
        padding: EdgeInsets.zero,
        style: prism.LiquidGlassStyle.pill(scheme),
        child: child,
      ),
    );
  }
}
