import 'package:prism_ui/hct/hct.dart' show Hct;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:flutter/widgets.dart' show Brightness, Color;

/// 配色风格：四个档位与 FlClash 实物一致，取色也走 FlClash 那份 prism_ui
/// 实现（vivid/tinted/soft/monochrome），所以每档真的换饱和度与色相关系。
extension ColorStyleLabel on prism.ColorStyle {
  String get label => switch (this) {
    prism.ColorStyle.vivid => '鲜明',
    prism.ColorStyle.tinted => '氛围',
    prism.ColorStyle.soft => '柔和',
    prism.ColorStyle.monochrome => '单色',
  };
}

/// 旧版 9 种 `palette_style`（以及现在存下的四档名）都读得回。
///
/// 默认值 TONAL_SPOT 映射成「鲜明」：旧版默认的柔和棕主色正是用户觉得
/// 不像 FlClash 的那版，而 FlClash 自己的默认就是鲜明。
prism.ColorStyle colorStyleFromName(String? name) => switch (name) {
  'tinted' || 'EXPRESSIVE' || 'CONTENT' || 'RAINBOW' || 'FRUIT_SALAD' =>
    prism.ColorStyle.tinted,
  'soft' || 'NEUTRAL' => prism.ColorStyle.soft,
  'monochrome' || 'MONOCHROME' => prism.ColorStyle.monochrome,
  _ => prism.ColorStyle.vivid,
};

/// 用 HCT 种子色生成整套色板：取色、纯黑、四档风格都由 prism_ui 与 FlClash
/// 共用的那份代码算，这里只补一条无障碍规则 —— FlClash 主色上的白字在鲜橙
/// 上只有 3.2:1，本项目按 4.5:1 决定用白字还是深棕字。
prism.ColorScheme buildColorScheme({
  required int seedArgb,
  required Brightness brightness,
  required prism.ColorStyle style,
  required bool pureBlack,
}) {
  final scheme = prism
      .seededColorScheme(
        seedColor: Color(seedArgb),
        brightness: brightness,
        style: style,
      )
      .toPureBlack(pureBlack);
  return scheme.copyWith(onPrimary: _onPrimary(scheme.primary));
}

const _white = Color(0xFFFFFFFF);

Color _onPrimary(Color fill) {
  if (_contrast(fill, _white) >= 4.5) return _white;
  final hct = Hct.fromInt(fill.toARGB32());
  return Color(Hct.from(hct.hue, hct.chroma, 10).toInt());
}

/// WCAG 对比度，只用来决定 primary 上的字色是白还是深。
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final high = la > lb ? la : lb;
  final low = la > lb ? lb : la;
  return (high + 0.05) / (low + 0.05);
}
