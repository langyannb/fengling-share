import 'dart:ui' show FontFeature;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../tokens.dart';

/// 千分位格式化：1234 → 1,234；负数保留符号。
String formatCount(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

/// 数字变化滚动（未读数、下载量、抽奖次数）。
///
/// 等宽数字，滚动时宽度不跳；无障碍只读最终值。
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    this.style,
    this.duration = AppMotion.count,
    this.format = formatCount,
  });

  final int value;
  final TextStyle? style;
  final Duration duration;
  final String Function(int value) format;

  @override
  Widget build(BuildContext context) {
    final textStyle = (style ?? prism.AppTextStyle.headline.of(context))
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    if (disableAnimationsOf(context)) {
      return Text(format(value), style: textStyle);
    }
    return Semantics(
      label: format(value),
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: value.toDouble()),
          duration: duration,
          curve: AppMotion.fade,
          builder: (context, animated, _) =>
              Text(format(animated.round()), style: textStyle),
        ),
      ),
    );
  }
}
