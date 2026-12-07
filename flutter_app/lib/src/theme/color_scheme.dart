import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Brightness, Color;
import 'package:libmonet/material_color_utilities.dart' as monet;
import 'package:prism_ui/hct/hct.dart' show Hct;
import 'package:prism_ui/prism_ui.dart' as prism;

/// 旧版 `PaletteStyle` 的持久化名与顺序保持不变（Settings.paletteStyle 存枚举名）。
enum PaletteStyle {
  tonalSpot('TONAL_SPOT', '柔和 (默认)', monet.Variant.tonalSpot),
  vibrant('VIBRANT', '鲜艳', monet.Variant.vibrant),
  expressive('EXPRESSIVE', '活泼', monet.Variant.expressive),
  fidelity('FIDELITY', '忠实原色', monet.Variant.fidelity),
  content('CONTENT', '内容优先', monet.Variant.content),
  neutral('NEUTRAL', '中性', monet.Variant.neutral),
  monochrome('MONOCHROME', '单色', monet.Variant.monochrome),
  rainbow('RAINBOW', '彩虹', monet.Variant.rainbow),
  fruitSalad('FRUIT_SALAD', '水果沙拉', monet.Variant.fruitSalad);

  const PaletteStyle(this.storageName, this.label, this.variant);

  final String storageName;
  final String label;
  final monet.Variant variant;

  static PaletteStyle fromName(String? name) => values.firstWhere(
    (style) => style.storageName == name,
    orElse: () => tonalSpot,
  );
}

/// 旧版 `SpecVersionOption` 的持久化名（Settings.colorSpec）。
enum ColorSpecVersion {
  v2021('V2021', '2021', monet.SpecVersion.spec2021),
  v2025('V2025', '2025 Expressive', monet.SpecVersion.spec2025);

  const ColorSpecVersion(this.storageName, this.label, this.version);

  final String storageName;
  final String label;
  final monet.SpecVersion version;

  static ColorSpecVersion fromName(String? name) => values.firstWhere(
    (spec) => spec.storageName == name,
    orElse: () => v2021,
  );
}

/// 用 HCT 种子色生成 prism_ui 的整套 ColorScheme。
///
/// 9 种 Variant × 2021/2025 两版 spec 由 libmonet 计算，只把结果装进
/// prism_ui 的色位；不引入 Material 组件库。
prism.ColorScheme buildColorScheme({
  required int seedArgb,
  required Brightness brightness,
  required PaletteStyle style,
  required ColorSpecVersion spec,
}) {
  final scheme = monet.DynamicScheme.fromPalettesOrKeyColors(
    sourceColorHct: monet.Hct.fromInt(seedArgb),
    variant: style.variant,
    isDark: brightness == Brightness.dark,
    platform: monet.Platform.phone,
    specVersion: spec.version,
  );
  final dark = brightness == Brightness.dark;
  final seed = Hct.fromInt(seedArgb);

  /// M3 的中性色阶带着种子的色度，暖色种子会把整页染成橄榄/土黄；
  /// 和 FlClash 的实物对齐，surface 只留 1.5~3 的色度。
  Color neutral(int argb, double maxChroma) {
    final hct = Hct.fromInt(argb);
    return Color(
      Hct.from(hct.hue, math.min(hct.chroma, maxChroma), hct.tone).toInt(),
    );
  }

  /// primary 不走 M3 的 tone 40（暖色种子在 40 是发闷的棕），按种子自己的
  /// 鲜度重新定调：浅色 35~60、深色 50~75，落在 FlClash 的橙色 #DE7405 附近。
  Color toned(double tone) =>
      Color(Hct.from(seed.hue, seed.chroma, tone).toInt());
  final accent = toned(
    seed.tone.clamp(dark ? 50.0 : 35.0, dark ? 75.0 : 60.0).toDouble(),
  );
  // 白字在鲜橙上只有 3.2:1；按对比度挑字色，宁可与 FlClash 的橙底白字差一点。
  Color on(Color fill) => _contrast(fill, const Color(0xFFFFFFFF)) >= 4.5
      ? const Color(0xFFFFFFFF)
      : toned(dark ? 20 : 10);
  final useSeedAccent = _seedAccentStyles.contains(style);
  final primary = useSeedAccent ? accent : Color(scheme.primary);
  Color color(int argb) => Color(argb);
  return prism.ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: useSeedAccent ? on(accent) : color(scheme.onPrimary),
    primaryContainer: color(scheme.primaryContainer),
    onPrimaryContainer: color(scheme.onPrimaryContainer),
    primaryFixed: color(scheme.primaryFixed),
    primaryFixedDim: color(scheme.primaryFixedDim),
    onPrimaryFixed: color(scheme.onPrimaryFixed),
    onPrimaryFixedVariant: color(scheme.onPrimaryFixedVariant),
    secondary: color(scheme.secondary),
    onSecondary: color(scheme.onSecondary),
    secondaryContainer: color(scheme.secondaryContainer),
    onSecondaryContainer: color(scheme.onSecondaryContainer),
    secondaryFixed: color(scheme.secondaryFixed),
    secondaryFixedDim: color(scheme.secondaryFixedDim),
    onSecondaryFixed: color(scheme.onSecondaryFixed),
    onSecondaryFixedVariant: color(scheme.onSecondaryFixedVariant),
    tertiary: color(scheme.tertiary),
    onTertiary: color(scheme.onTertiary),
    tertiaryContainer: color(scheme.tertiaryContainer),
    onTertiaryContainer: color(scheme.onTertiaryContainer),
    tertiaryFixed: color(scheme.tertiaryFixed),
    tertiaryFixedDim: color(scheme.tertiaryFixedDim),
    onTertiaryFixed: color(scheme.onTertiaryFixed),
    onTertiaryFixedVariant: color(scheme.onTertiaryFixedVariant),
    error: color(scheme.error),
    onError: color(scheme.onError),
    errorContainer: color(scheme.errorContainer),
    onErrorContainer: color(scheme.onErrorContainer),
    surface: neutral(scheme.surface, dark ? 3 : 1.5),
    onSurface: color(scheme.onSurface),
    surfaceDim: neutral(scheme.surfaceDim, dark ? 3 : 4),
    surfaceBright: neutral(scheme.surfaceBright, dark ? 3 : 1.5),
    surfaceContainerLowest: neutral(scheme.surfaceContainerLowest, 3),
    surfaceContainerLow: neutral(scheme.surfaceContainerLow, 3),
    surfaceContainer: neutral(scheme.surfaceContainer, 3),
    surfaceContainerHigh: neutral(scheme.surfaceContainerHigh, 3),
    surfaceContainerHighest: neutral(scheme.surfaceContainerHighest, 3),
    onSurfaceVariant: color(scheme.onSurfaceVariant),
    outline: color(scheme.outline),
    outlineVariant: neutral(scheme.outlineVariant, 4),
    shadow: color(scheme.shadow),
    scrim: color(scheme.scrim),
    inverseSurface: color(scheme.inverseSurface),
    onInverseSurface: color(scheme.inverseOnSurface),
    inversePrimary: color(scheme.inversePrimary),
    surfaceTint: primary,
  );
}

/// 种子就是本色主题的四种样式；expressive/rainbow 之类故意换色调，还 M3 的结果。
const _seedAccentStyles = {
  PaletteStyle.tonalSpot,
  PaletteStyle.vibrant,
  PaletteStyle.fidelity,
  PaletteStyle.content,
};

/// WCAG 对比度，只用来决定 primary 上的字色是白还是深。
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final high = la > lb ? la : lb;
  final low = la > lb ? lb : la;
  return (high + 0.05) / (low + 0.05);
}
