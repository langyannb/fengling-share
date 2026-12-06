import 'dart:ui' show Color;

import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/theme/color_scheme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final higher = la > lb ? la : lb;
  final lower = la > lb ? lb : la;
  return (higher + 0.05) / (lower + 0.05);
}

void main() {
  const seed = 0xFFFF8F1F;

  test('9 种色板样式 × 2 版规范 × 明暗都能生成完整色板', () {
    for (final style in PaletteStyle.values) {
      for (final spec in ColorSpecVersion.values) {
        for (final brightness in Brightness.values) {
          final scheme = buildColorScheme(
            seedArgb: seed,
            brightness: brightness,
            style: style,
            spec: spec,
          );
          expect(
            scheme.brightness,
            brightness,
            reason: '$style/$spec/$brightness',
          );
          expect(
            _contrast(scheme.primary, scheme.onPrimary),
            greaterThanOrEqualTo(4.5),
            reason: '$style/$spec/$brightness primary/onPrimary 对比度',
          );
          expect(
            _contrast(scheme.primaryContainer, scheme.onPrimaryContainer),
            greaterThanOrEqualTo(3.0),
            reason: '$style/$spec/$brightness container 对比度',
          );
        }
      }
    }
  });

  test('同一输入确定性输出；不同样式互不相同', () {
    List<prism.ColorScheme> buildAll(ColorSpecVersion spec) => [
      for (final style in PaletteStyle.values)
        buildColorScheme(
          seedArgb: seed,
          brightness: Brightness.light,
          style: style,
          spec: spec,
        ),
    ];

    for (final spec in ColorSpecVersion.values) {
      final first = buildAll(spec);
      final second = buildAll(spec);
      expect(first, second, reason: '$spec 不确定性');
      expect(
        first.toSet().length,
        PaletteStyle.values.length,
        reason: '$spec 下有样式生成相同色板',
      );
    }
  });

  test('2021 与 2025 至少有一个色位不同', () {
    for (final style in [PaletteStyle.tonalSpot, PaletteStyle.expressive]) {
      final old = buildColorScheme(
        seedArgb: seed,
        brightness: Brightness.light,
        style: style,
        spec: ColorSpecVersion.v2021,
      );
      final latest = buildColorScheme(
        seedArgb: seed,
        brightness: Brightness.light,
        style: style,
        spec: ColorSpecVersion.v2025,
      );
      expect(latest, isNot(old), reason: '$style 两版规范输出相同');
    }
  });

  test('浅色 surface 比深色亮', () {
    final light = buildColorScheme(
      seedArgb: seed,
      brightness: Brightness.light,
      style: PaletteStyle.tonalSpot,
      spec: ColorSpecVersion.v2021,
    );
    final dark = buildColorScheme(
      seedArgb: seed,
      brightness: Brightness.dark,
      style: PaletteStyle.tonalSpot,
      spec: ColorSpecVersion.v2021,
    );
    expect(
      light.surface.computeLuminance(),
      greaterThan(dark.surface.computeLuminance()),
    );
  });
}
