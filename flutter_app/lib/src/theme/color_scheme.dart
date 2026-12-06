import 'package:flutter/widgets.dart' show Brightness, Color;
import 'package:libmonet/material_color_utilities.dart' as monet;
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
  v2021('V2021', 'Material 3 (2021)', monet.SpecVersion.spec2021),
  v2025('V2025', 'Material 3 Expressive (2025)', monet.SpecVersion.spec2025);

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
  Color color(int argb) => Color(argb);
  return prism.ColorScheme(
    brightness: brightness,
    primary: color(scheme.primary),
    onPrimary: color(scheme.onPrimary),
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
    surface: color(scheme.surface),
    onSurface: color(scheme.onSurface),
    surfaceDim: color(scheme.surfaceDim),
    surfaceBright: color(scheme.surfaceBright),
    surfaceContainerLowest: color(scheme.surfaceContainerLowest),
    surfaceContainerLow: color(scheme.surfaceContainerLow),
    surfaceContainer: color(scheme.surfaceContainer),
    surfaceContainerHigh: color(scheme.surfaceContainerHigh),
    surfaceContainerHighest: color(scheme.surfaceContainerHighest),
    onSurfaceVariant: color(scheme.onSurfaceVariant),
    outline: color(scheme.outline),
    outlineVariant: color(scheme.outlineVariant),
    shadow: color(scheme.shadow),
    scrim: color(scheme.scrim),
    inverseSurface: color(scheme.inverseSurface),
    onInverseSurface: color(scheme.inverseOnSurface),
    inversePrimary: color(scheme.inversePrimary),
    surfaceTint: color(scheme.surfaceTint),
  );
}
