import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/glass.dart';
import '../../theme/tokens.dart';

/// 分组标题 + 右侧说明（首页 / 详情共用）。
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: prism.AppTextStyle.headline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// 首屏骨架：图标方块 + 两行文字条，与真实列表同高，切数据不跳。
class BrowseSkeleton extends StatelessWidget {
  const BrowseSkeleton({super.key, this.rows = 5});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              children: [
                const prism.SkeletonPill(width: 48, height: 48),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      prism.SkeletonText(width: 150),
                      SizedBox(height: AppSpacing.xs),
                      prism.SkeletonText(width: 96),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 错误态：玻璃卡片 + 明确文案 + 重试。文案来自 ApiException.message。
class BrowseErrorView extends StatelessWidget {
  const BrowseErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: GlassSurface(
          mode: GlassModeScope.modeOf(context),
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
              const SizedBox(height: AppSpacing.md),
              prism.TonalButton(label: '重试', onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}

/// 空态。搜索无结果与「分类下没有软件」文案不同，其余样式一致。
class BrowseEmptyView extends StatelessWidget {
  const BrowseEmptyView({
    super.key,
    required this.label,
    this.description,
  });

  final String label;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return prism.NullStatus(
      label: label,
      description: description,
      illustration: prism.Illustration.search,
    );
  }
}
