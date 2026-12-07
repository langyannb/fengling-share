import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/tokens.dart';
import '../components/states.dart';

/// 三态切换：loading 骨架、data 交叉淡入、error 错误态。
///
/// 刷新时 riverpod 的 AsyncData 仍带旧值，`.when` 默认保留 data，不会闪骨架。
/// 每页不用再各写一遍 loading/error 分支。
class CrossFadeAsync<T> extends StatelessWidget {
  const CrossFadeAsync({
    super.key,
    required this.value,
    required this.data,
    this.loading,
    this.error,
    this.onRetry,
  });

  final AsyncValue<T> value;
  final Widget Function(T value) data;
  final Widget? loading;
  final Widget Function(Object error, VoidCallback? retry)? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final child = value.when(
      data: (value) =>
          KeyedSubtree(key: const ValueKey('data'), child: data(value)),
      loading: () => KeyedSubtree(
        key: const ValueKey('loading'),
        child: loading ?? const SizedBox.shrink(),
      ),
      error: (error, _) => KeyedSubtree(
        key: const ValueKey('error'),
        child:
            this.error?.call(error, onRetry) ??
            ErrorState(message: error.toString(), onRetry: onRetry),
      ),
    );
    return AnimatedSwitcher(
      duration: AppMotion.enter,
      switchInCurve: AppMotion.fade,
      switchOutCurve: AppMotion.fade,
      child: child,
    );
  }
}
