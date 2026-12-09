import 'package:flutter/foundation.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// 旧版 ThemeColor 的持久化值（`Settings.themeColor`）。顺序与旧版一致。
enum PresetColor {
  blue('blue', '经典蓝', 0xFF4C8DFF),
  green('green', '清新绿', 0xFF00B96B),
  orange('orange', '活力橙', 0xFFFF8F1F),
  pink('pink', '少女粉', 0xFFFF4D6D),
  purple('purple', '高雅紫', 0xFF7C4DFF),
  teal('teal', '海洋青', 0xFF00B8D4),
  gold('gold', '奢华金', 0xFFFFB300),
  red('red', '热烈红', 0xFFF44336),
  rose('rose', '玫瑰红', 0xFFE91E63),
  indigo('indigo', '靛蓝', 0xFF3F51B5),
  sky('sky', '天青', 0xFF2196F3),
  cyan('cyan', '青碧', 0xFF00BCD4),
  jade('jade', '玉石绿', 0xFF009688),
  lemon('lemon', '柠檬黄', 0xFFFFEB3B),
  amber('amber', '琥珀', 0xFFFFC107),
  brown('brown', '咖啡棕', 0xFF795548),
  slate('slate', '石板灰', 0xFF607D8F),
  custom('custom', '自定义', 0xFF4C8DFF);

  const PresetColor(this.storageName, this.label, this.seed);

  final String storageName;
  final String label;
  final int seed;

  static PresetColor fromName(String? name) => values.firstWhere(
    (preset) => preset.storageName == name,
    orElse: () => blue,
  );

  /// 可选色列表（不含自定义，自定义走独立入口）。
  static List<PresetColor> get presets =>
      values.where((preset) => preset != custom).toList(growable: false);
}

/// 选项卡切换动画：FlClash 的两项，切换时真的滑动或原地淡入。
enum TabAnimation {
  slide('滑动'),
  fade('淡入');

  const TabAnimation(this.label);

  final String label;

  static TabAnimation fromName(String? name) =>
      values.firstWhere((value) => value.name == name, orElse: () => fade);
}

/// 底栏布局：悬浮（浮在内容上、左右留边、圆角完整）与固定（通栏贴底、顶上一条分隔）。
enum DockMode {
  floating('悬浮'),
  docked('固定');

  const DockMode(this.label);

  final String label;

  static DockMode fromName(String? name) =>
      values.firstWhere((value) => value.name == name, orElse: () => floating);
}

@immutable
class ThemeState {
  const ThemeState({
    required this.mode,
    required this.color,
    required this.customColor,
    required this.style,
    required this.pureBlack,
    required this.tabAnimation,
    required this.dockMode,
    required this.enableBlur,
    required this.useDynamicColor,
    required this.glassQuality,
    this.animationsEnabled = true,
  });

  static const defaults = ThemeState(
    mode: prism.ThemeMode.system,
    // 默认种子跟 FlClash 的橙同色系：暖米白底 + 橙主色，不会像琥珀那样发橄榄。
    color: PresetColor.orange,
    customColor: 0xFF4C8DFF,
    style: prism.ColorStyle.vivid,
    pureBlack: false,
    tabAnimation: TabAnimation.fade,
    dockMode: DockMode.floating,
    enableBlur: true,
    useDynamicColor: false,
    // 默认标准档：极致在真机上（华为 SEA-AL00 实测）滚动掉帧 46%，标准 19%，
    // 两者都是真玻璃（折射 24/60），极致留给用户自选。
    glassQuality: prism.LiquidGlassQuality.standard,
    animationsEnabled: true,
  );

  final prism.ThemeMode mode;
  final PresetColor color;
  final int customColor;
  final prism.ColorStyle style;

  /// 深色模式下把背景与浮层压到纯黑（FlClash 的「纯黑模式」）。
  final bool pureBlack;
  final TabAnimation tabAnimation;
  final DockMode dockMode;
  final bool enableBlur;
  final bool useDynamicColor;
  final prism.LiquidGlassQuality glassQuality;

  /// 动画总开关；关 = 根节点把 MediaQuery.disableAnimations 置 true，prism 全部瞬时。
  final bool animationsEnabled;

  /// 种子色：选了自定义就用自定义值。
  int get seed => color == PresetColor.custom ? customColor : color.seed;

  ThemeState copyWith({
    prism.ThemeMode? mode,
    PresetColor? color,
    int? customColor,
    prism.ColorStyle? style,
    bool? pureBlack,
    TabAnimation? tabAnimation,
    DockMode? dockMode,
    bool? enableBlur,
    bool? useDynamicColor,
    prism.LiquidGlassQuality? glassQuality,
    bool? animationsEnabled,
  }) => ThemeState(
    mode: mode ?? this.mode,
    color: color ?? this.color,
    customColor: customColor ?? this.customColor,
    style: style ?? this.style,
    pureBlack: pureBlack ?? this.pureBlack,
    tabAnimation: tabAnimation ?? this.tabAnimation,
    dockMode: dockMode ?? this.dockMode,
    enableBlur: enableBlur ?? this.enableBlur,
    useDynamicColor: useDynamicColor ?? this.useDynamicColor,
    glassQuality: glassQuality ?? this.glassQuality,
    animationsEnabled: animationsEnabled ?? this.animationsEnabled,
  );

  @override
  bool operator ==(Object other) =>
      other is ThemeState &&
      other.mode == mode &&
      other.color == color &&
      other.customColor == customColor &&
      other.style == style &&
      other.pureBlack == pureBlack &&
      other.tabAnimation == tabAnimation &&
      other.dockMode == dockMode &&
      other.enableBlur == enableBlur &&
      other.useDynamicColor == useDynamicColor &&
      other.glassQuality == glassQuality &&
      other.animationsEnabled == animationsEnabled;

  @override
  int get hashCode => Object.hash(
    mode,
    color,
    customColor,
    style,
    pureBlack,
    tabAnimation,
    dockMode,
    enableBlur,
    useDynamicColor,
    glassQuality,
    animationsEnabled,
  );
}
