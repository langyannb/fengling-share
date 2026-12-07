import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/design/tokens.dart';

void main() {
  test('间距 token 都在 4dp 网格上', () {
    for (final value in AppSpacing.scale) {
      expect(value % 4, 0, reason: '$value 不是 4 的倍数');
    }
    expect(AppSpacing.page, AppSpacing.md);
    expect(AppSpacing.card, AppSpacing.sm);
    expect(AppSpacing.section, AppSpacing.lg);
  });

  test('圆角档位按从小到大排列', () {
    const levels = [
      AppRadii.small,
      AppRadii.sm,
      AppRadii.md,
      AppRadii.card,
      AppRadii.lg,
      AppRadii.xl,
    ];
    for (var i = 1; i < levels.length; i++) {
      expect(levels[i], greaterThan(levels[i - 1]));
    }
    expect(AppRadii.sheet, AppRadii.xl);
    expect(AppRadii.pill, greaterThan(AppRadii.sheet));
  });

  test('高程只有平面/卡片/浮层三层', () {
    expect(AppElevation.levels, [0, 8, 24]);
    expect(AppElevation.flat, isEmpty);
    expect(AppElevation.card, AppElevation.level1);
    expect(AppElevation.overlay, AppElevation.level2);
  });

  test('动效时长是正的，stagger 间隔 40ms', () {
    for (final duration in [
      AppMotion.enter,
      AppMotion.exit,
      AppMotion.press,
      AppMotion.release,
      AppMotion.count,
    ]) {
      expect(duration, greaterThan(Duration.zero));
    }
    expect(AppMotion.stagger, const Duration(milliseconds: 40));
  });

  test('玻璃层级只区分纯色/卡片/浮层', () {
    expect(AppGlassLayer.values, [
      AppGlassLayer.flat,
      AppGlassLayer.card,
      AppGlassLayer.overlay,
    ]);
  });
}
