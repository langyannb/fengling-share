import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';
import 'unread_badge.dart';

/// 底部导航的目的地：图标可以自带未读角标，标签一行。
class AppDockDestination {
  const AppDockDestination({
    required this.icon,
    required this.label,
    this.badge = 0,
  });

  final Widget icon;
  final String label;
  final int badge;
}

/// 悬浮底栏，视觉与交互对齐 FlClash 的 NavigationDock：
/// 62dp 高的胶囊、左右 21dp 浮在内容上、选中项一块会滑动的镜头、
/// shader 可用时整条栏走玻璃，否则走抬升一级的纯色 + 阴影。
class AppDock extends StatelessWidget {
  const AppDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double _barHeight = 62;

  /// FlClash 实物的左右浮边只有 13dp（源码里的 21 是更早一版）。
  static const double _edge = 13;
  static const double _shadowRoom = 8;

  static double heightOf(BuildContext context) =>
      _shadowRoom +
      _barHeight +
      math.max(_edge, MediaQuery.paddingOf(context).bottom);

  /// 列表滚到底要留的空白：底栏整条高度 + 一点呼吸，最后一项才不会被胶囊盖住。
  static double insetOf(BuildContext context) =>
      heightOf(context) + AppSpacing.md;

  @override
  Widget build(BuildContext context) {
    final bottom = math.max(_edge, MediaQuery.paddingOf(context).bottom);
    return SizedBox(
      width: double.infinity,
      height: _shadowRoom + _barHeight + bottom,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_edge, _shadowRoom, _edge, bottom),
        child: RepaintBoundary(
          child: _DockSurface(
            destinations: destinations,
            selectedIndex: selectedIndex,
            onSelected: onSelected,
          ),
        ),
      ),
    );
  }
}

class _DockSurface extends StatelessWidget {
  const _DockSurface({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final glass = prism.LiquidGlassScope.of(context);
    final bar = _DockBar(
      destinations: destinations,
      selectedIndex: selectedIndex,
      onSelected: onSelected,
    );
    if (glass) {
      return prism.LiquidGlass(
        style: prism.LiquidGlassStyle.regular(scheme),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        shadows: AppElevation.level2,
        child: bar,
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
        shape: prism.AppShape.full,
        shadows: AppElevation.level2,
      ),
      child: bar,
    );
  }
}

class _DockBar extends StatelessWidget {
  const _DockBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double _inset = 4;
  static const double _iconSize = 24;

  /// 镜头几乎顶满整格：FlClash 的选中块是盖住图标和标签的一整块气泡。
  static const double _lensInset = 2.5;

  @override
  Widget build(BuildContext context) {
    final count = destinations.length;
    final glass = prism.LiquidGlassScope.of(context);
    final reduced = disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = count == 0
            ? 0.0
            : (constraints.maxWidth - _inset * 2) / count;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (count > 0)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: selectedIndex.toDouble()),
                duration: reduced ? Duration.zero : AppMotion.release,
                curve: AppMotion.settle,
                builder: (context, position, _) => Positioned(
                  left: _inset + position * cell,
                  top: _lensInset,
                  bottom: _lensInset,
                  width: math.max(0, cell),
                  child: _Lens(glass: glass),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(_inset),
              child: Row(
                children: [
                  for (final (index, destination) in destinations.indexed)
                    Expanded(
                      child: _DockItem(
                        destination: destination,
                        selected: index == selectedIndex,
                        iconSize: _iconSize,
                        onTap: () => onSelected(index),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 选中项背后的镜头：玻璃上是一层主色薄雾，纯色底时把主色压进底色，
/// 于是选中项看起来是一块橙色气泡而不是圆角方块。
class _Lens extends StatelessWidget {
  const _Lens({required this.glass});

  final bool glass;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final Color color;
    if (glass) {
      color = scheme.primary.withValues(alpha: 0.16);
    } else {
      color = Color.alphaBlend(
        scheme.primary.withValues(alpha: 0.22),
        prism.SurfaceLevel.floatingOf(scheme).next.colorOf(scheme),
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(color: color, shape: prism.AppShape.full),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.selected,
    required this.iconSize,
    required this.onTap,
  });

  final AppDockDestination destination;
  final bool selected;
  final double iconSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    final reduced = disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : AppMotion.enter;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: prism.AppShape.full,
        onPressed: onTap,
        selected: selected,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 40,
              height: iconSize + 2,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: color),
                    duration: duration,
                    curve: AppMotion.fade,
                    builder: (context, animated, child) => IconTheme.merge(
                      data: IconThemeData(color: animated, size: iconSize),
                      child: child!,
                    ),
                    child: destination.icon,
                  ),
                  Positioned(
                    top: -3,
                    right: -2,
                    child: AnimatedScale(
                      scale: destination.badge > 0 ? 1 : 0,
                      alignment: Alignment.topRight,
                      duration: duration,
                      curve: AppMotion.settle,
                      child: UnreadBadge(count: destination.badge),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: duration,
              curve: AppMotion.fade,
              style: prism.AppTextStyle.caption2
                  .of(context, emphasized: selected)
                  .copyWith(color: color),
              child: Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
