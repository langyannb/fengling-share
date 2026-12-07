import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 统一空态：prism 的插画 + 轻微上浮入场。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.label,
    this.description,
    this.action,
  });

  final String label;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: _Enter(
        child: prism.NullStatus(
          label: label,
          description: description,
          action: action,
          illustration: prism.Illustration.search,
        ),
      ),
    );
  }
}

/// 统一错误态：卡片 + 明确文案 + 重试。
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: _Enter(
          child: prism.Card(
            radius: AppRadii.card,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlyphIcon(Glyphs.close, size: 28, color: scheme.error),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '加载失败',
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  prism.TonalButton(label: '重试', onPressed: onRetry),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 入场只跑 opacity/transform；第一帧就是 0，不会先闪一下完整内容。
class _Enter extends StatelessWidget {
  const _Enter({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.enter,
      curve: AppMotion.fade,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, AppSpacing.sm * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
