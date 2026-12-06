import 'package:flutter/widgets.dart';

/// 尺寸 token。演示页只用这里的值，不再写裸的 dp。
///
/// 旧版 `AdaptivePadding.kt` 只有 16dp 固定边距，其余 1169 处是硬编码；
/// 新页面统一从这组 4dp 网格取值。迁移旧页面时按语义挑最近的档位，不要逐值换算。
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// 页面左右边距，对齐旧版 AdaptivePadding 的 16dp。
  static const double page = md;

  static const List<double> scale = [xxs, xs, sm, md, lg, xl, xxl];
}

abstract final class AppRadii {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;

  static BorderRadius circular(double value) => BorderRadius.circular(value);
}

abstract final class AppElevation {
  static const List<BoxShadow> level1 = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> level2 = [
    BoxShadow(color: Color(0x29000000), blurRadius: 24, offset: Offset(0, 8)),
  ];

  static const List<double> levels = [0, 8, 24];
}
