import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 动效强度。全局一档，具体页面类型可以覆盖。
enum PageMotionLevel {
  off('关'),
  light('轻'),
  standard('标准'),
  rich('丰富');

  const PageMotionLevel(this.label);

  final String label;

  static PageMotionLevel fromName(String? name) =>
      tryFromName(name) ?? standard;

  static PageMotionLevel? tryFromName(String? name) {
    for (final level in values) {
      if (level.name == name) return level;
    }
    return null;
  }
}

/// 五种「打开方式」。`popup` 不是页面路由，是长按菜单那类从控件长出的浮层。
enum PageMotionKind {
  container('容器变换', '详情、全屏图、视频封面'),
  horizontal('横向层级', '设置、外观、列表子页'),
  rise('自下而上', '群聊、私聊、下载中心、抽奖'),
  fade('淡入微缩放', '搜索、关于、登录、权限引导'),
  popup('从控件长出', '长按菜单、快捷操作、评论输入条');

  const PageMotionKind(this.label, this.pages);

  final String label;

  /// 这个原型适合哪些页面，设置页里给用户看。
  final String pages;

  static PageMotionKind? fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// 落盘的动效设置：全局强度 + 每类页面的覆盖（没覆盖就是跟随）。
@immutable
class PageMotionSettings {
  const PageMotionSettings({
    this.level = PageMotionLevel.standard,
    this.overrides = const {},
  });

  static const defaults = PageMotionSettings();

  final PageMotionLevel level;
  final Map<PageMotionKind, PageMotionLevel> overrides;

  PageMotionLevel resolve(PageMotionKind kind, {bool reduceMotion = false}) =>
      reduceMotion ? PageMotionLevel.off : (overrides[kind] ?? level);

  PageMotionSettings withLevel(PageMotionLevel next) =>
      PageMotionSettings(level: next, overrides: overrides);

  /// `null` 表示这一类跟随全局。
  PageMotionSettings withOverride(PageMotionKind kind, PageMotionLevel? next) {
    final map = Map<PageMotionKind, PageMotionLevel>.of(overrides);
    if (next == null) {
      map.remove(kind);
    } else {
      map[kind] = next;
    }
    return PageMotionSettings(level: level, overrides: map);
  }

  @override
  bool operator ==(Object other) =>
      other is PageMotionSettings &&
      other.level == level &&
      mapEquals(other.overrides, overrides);

  @override
  int get hashCode => Object.hash(
    level,
    Object.hashAllUnordered(
      overrides.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

/// 某类页面在当前档位下要用的参数。所有值都从 `AppMotion` 的量级来，
/// 不在这里另造一套曲线。
@immutable
class PageMotionSpec {
  const PageMotionSpec({
    required this.open,
    required this.close,
    required this.spring,
    required this.startScale,
    required this.riseFraction,
  });

  final Duration open;
  final Duration close;
  final SpringDescription spring;

  /// 容器变换/淡入的起手缩放。
  final double startScale;

  /// 自下而上的起手位移（屏高的比例）。
  final double riseFraction;

  bool get instant => open == Duration.zero;

  static PageMotionSpec of(PageMotionKind kind, PageMotionLevel level) {
    if (level == PageMotionLevel.off) {
      return PageMotionSpec(
        open: Duration.zero,
        close: Duration.zero,
        spring: SpringDescription.withDurationAndBounce(
          duration: const Duration(milliseconds: 300),
        ),
        startScale: 1,
        riseFraction: 0,
      );
    }
    final factor = switch (level) {
      PageMotionLevel.light => 0.7,
      PageMotionLevel.standard => 1.0,
      PageMotionLevel.rich => 1.15,
      PageMotionLevel.off => 0.0,
    };
    final base = switch (kind) {
      PageMotionKind.horizontal => 300,
      PageMotionKind.container => 340,
      PageMotionKind.rise => 320,
      PageMotionKind.fade => 180,
      PageMotionKind.popup => 450,
    };
    final open = Duration(milliseconds: (base * factor).round());
    final close = Duration(milliseconds: (base * 0.85 * factor).round());
    return PageMotionSpec(
      open: open,
      close: close,
      spring: SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: switch (level) {
          PageMotionLevel.light => 520,
          PageMotionLevel.rich => 300,
          _ => 400,
        },
        ratio: 0.75,
      ),
      startScale: switch (kind) {
        PageMotionKind.container => switch (level) {
          PageMotionLevel.light => 0.97,
          PageMotionLevel.rich => 0.90,
          _ => 0.94,
        },
        PageMotionKind.fade => switch (level) {
          PageMotionLevel.light => 0.99,
          PageMotionLevel.rich => 0.96,
          _ => 0.98,
        },
        _ => 1.0,
      },
      riseFraction: kind == PageMotionKind.rise
          ? switch (level) {
              PageMotionLevel.light => 0.06,
              PageMotionLevel.rich => 0.14,
              _ => 0.10,
            }
          : 0,
    );
  }
}

/// 把动效设置放在 Navigator 之上：页面里的 `appPush` 和转场都从这里读，
/// 不直接依赖 ThemeController。
class PageMotionScope extends InheritedWidget {
  const PageMotionScope({
    super.key,
    required this.settings,
    required super.child,
  });

  final PageMotionSettings settings;

  static PageMotionSettings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageMotionScope>()?.settings;

  static PageMotionSettings of(BuildContext context) =>
      maybeOf(context) ?? PageMotionSettings.defaults;

  @override
  bool updateShouldNotify(PageMotionScope oldWidget) =>
      settings != oldWidget.settings;
}
