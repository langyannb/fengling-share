import 'dart:ui' show Color;

import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/hct/hct.dart' show Hct;
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/theme/color_scheme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final higher = la > lb ? la : lb;
  final lower = la > lb ? lb : la;
  return (higher + 0.05) / (lower + 0.05);
}

double _chroma(Color color) => Hct.fromInt(color.toARGB32()).chroma;

double _tone(Color color) => Hct.fromInt(color.toARGB32()).tone;

void main() {
  const seed = 0xFFFF8F1F;

  test('四档风格 × 明暗都能生成完整色板，主色上的字仍过 4.5:1', () {
    for (final style in prism.ColorStyle.values) {
      for (final brightness in Brightness.values) {
        final scheme = buildColorScheme(
          seedArgb: seed,
          brightness: brightness,
          style: style,
          pureBlack: false,
        );
        expect(scheme.brightness, brightness, reason: '$style/$brightness');
        expect(
          _contrast(scheme.primary, scheme.onPrimary),
          greaterThanOrEqualTo(4.5),
          reason: '$style/$brightness primary/onPrimary 对比度',
        );
        expect(
          _contrast(scheme.primaryContainer, scheme.onPrimaryContainer),
          greaterThanOrEqualTo(3.0),
          reason: '$style/$brightness container 对比度',
        );
      }
    }
  });

  test('四档风格两两不同，同一输入确定性输出', () {
    List<prism.ColorScheme> buildAll() => [
      for (final style in prism.ColorStyle.values)
        buildColorScheme(
          seedArgb: seed,
          brightness: Brightness.light,
          style: style,
          pureBlack: false,
        ),
    ];

    expect(buildAll(), buildAll());
    expect(buildAll().toSet().length, prism.ColorStyle.values.length);
  });

  test('鲜明与柔和的主色真的不同（色度差一截）', () {
    prism.ColorScheme build(prism.ColorStyle style) => buildColorScheme(
      seedArgb: seed,
      brightness: Brightness.light,
      style: style,
      pureBlack: false,
    );

    final vivid = build(prism.ColorStyle.vivid);
    final soft = build(prism.ColorStyle.soft);
    expect(vivid.primary, isNot(soft.primary));
    expect(_chroma(vivid.primary), greaterThan(_chroma(soft.primary)));
  });

  test('纯黑只动深色：页面底变纯黑、容器跟着压暗；浅色不受影响', () {
    prism.ColorScheme build(bool pureBlack, Brightness brightness) =>
        buildColorScheme(
          seedArgb: seed,
          brightness: brightness,
          style: prism.ColorStyle.vivid,
          pureBlack: pureBlack,
        );

    final dark = build(false, Brightness.dark);
    final black = build(true, Brightness.dark);
    expect(black.surface, const Color(0xFF000000));
    expect(_tone(black.surface), 0);
    expect(_tone(black.surfaceContainer), lessThan(_tone(dark.surfaceContainer)));
    expect(
      _tone(black.surfaceContainerHigh),
      lessThan(_tone(dark.surfaceContainerHigh)),
    );

    expect(build(true, Brightness.light).surface, build(false, Brightness.light).surface);
  });

  test('浅色 surface 比深色亮；旧 palette_style 值映射到四档', () {
    prism.ColorScheme build(Brightness brightness) => buildColorScheme(
      seedArgb: seed,
      brightness: brightness,
      style: prism.ColorStyle.vivid,
      pureBlack: false,
    );

    expect(
      build(Brightness.light).surface.computeLuminance(),
      greaterThan(build(Brightness.dark).surface.computeLuminance()),
    );

    expect(colorStyleFromName('TONAL_SPOT'), prism.ColorStyle.vivid);
    expect(colorStyleFromName('RAINBOW'), prism.ColorStyle.tinted);
    expect(colorStyleFromName('NEUTRAL'), prism.ColorStyle.soft);
    expect(colorStyleFromName('MONOCHROME'), prism.ColorStyle.monochrome);
    expect(colorStyleFromName('nope'), prism.ColorStyle.vivid);
  });
}
