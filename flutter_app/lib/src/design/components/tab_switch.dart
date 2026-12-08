import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/theme_state.dart';
import '../tokens.dart';

/// 选项卡切换动画的设置。app.dart 在根节点放一次，切换器从上下文里读，
/// 这样外壳页的 tab 结构不用把控制器一路传下来。
class TabSwitchScope extends InheritedWidget {
  const TabSwitchScope({
    super.key,
    required this.animation,
    required super.child,
  });

  final TabAnimation animation;

  static TabAnimation of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabSwitchScope>()?.animation ??
      TabAnimation.fade;

  @override
  bool updateShouldNotify(TabSwitchScope oldWidget) =>
      animation != oldWidget.animation;
}

/// 四个 tab 全部保活，只按设置换场：
/// 「滑动」= 整块横向平移（下一页从行进方向进来），「淡入」= 原地交叉淡入。
///
/// 平移量用 (i - index) 整格算：离开视野的页一直待在 ±1 屏外，不会穿帮；
/// 相隔两格以上直跳时，所有页一起平移，走的仍是同一条路线。
class TabSwitch extends StatelessWidget {
  const TabSwitch({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final slide = TabSwitchScope.of(context) == TabAnimation.slide;
    final duration = disableAnimationsOf(context)
        ? Duration.zero
        : slide
        ? prism.kTabScrollDuration
        : AppMotion.enter;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, child) in children.indexed)
          AnimatedSlide(
            offset: slide ? Offset((i - index).toDouble(), 0) : Offset.zero,
            duration: duration,
            curve: slide ? Curves.easeOut : AppMotion.fade,
            child: AnimatedOpacity(
              opacity: slide ? 1 : (i == index ? 1 : 0),
              duration: duration,
              curve: AppMotion.fade,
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
          ),
      ],
    );
  }
}
