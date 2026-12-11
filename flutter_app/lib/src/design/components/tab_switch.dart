import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../tokens.dart';

/// 四个 tab 全部保活，切换时整块横向平移（下一页从行进方向进来）。
///
/// 动画设置项已删除：这里只有一条路径，系统「减少动效」仍由
/// [disableAnimationsOf] 变成瞬时。
///
/// 平移量用 (i - index) 整格算：离开视野的页一直待在 ±1 屏外，不会穿帮；
/// 相隔两格以上直跳时，所有页一起平移，走的仍是同一条路线。
class TabSwitch extends StatelessWidget {
  const TabSwitch({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final duration = disableAnimationsOf(context)
        ? Duration.zero
        : prism.kTabScrollDuration;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, child) in children.indexed)
          AnimatedSlide(
            offset: Offset((i - index).toDouble(), 0),
            duration: duration,
            curve: Curves.easeOut,
            // 动效必须在 TickerMode 外面：包在里面的话，切走的那一页
            // ticker 立刻被停，动画冻在 1，两页会一直叠着画。
            child: IgnorePointer(
              ignoring: i != index,
              child: ExcludeFocus(
                excluding: i != index,
                child: ExcludeSemantics(
                  excluding: i != index,
                  child: TickerMode(enabled: i == index, child: child),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
