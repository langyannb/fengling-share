import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../theme/tokens.dart';

/// 骨架组：标题行 + 卡片块 + 列表行，替掉各页手写的 SkeletonText 组合。
///
/// 尺寸与真实内容同高，数据回来切换时不跳；[bannerHeight] 给首页轮播，
/// [header] 给详情页的图标+名称，[blockHeight] 给截图块。
class SkeletonGroup extends StatelessWidget {
  const SkeletonGroup({
    super.key,
    this.bannerHeight = 0,
    this.header = false,
    this.blockHeight = 0,
    this.rows = 4,
    this.chips = false,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpacing.page,
      AppSpacing.sm,
      AppSpacing.page,
      AppSpacing.lg,
    ),
  });

  final double bannerHeight;
  final bool header;
  final double blockHeight;
  final int rows;

  /// 首页轮播下方的分类胶囊行；骨架与真实首屏对齐靠它。
  final bool chips;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final titleStyle = prism.AppTextStyle.headline.of(context);
    final rowStyle = prism.AppTextStyle.footnote.of(context);
    return ListView(
      padding: padding,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        if (bannerHeight > 0) ...[
          prism.SkeletonPill(width: double.infinity, height: bannerHeight),
          const SizedBox(height: AppSpacing.xs),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: AppSpacing.xxs,
            children: [
              prism.SkeletonPill(width: 16, height: 6),
              prism.SkeletonPill(width: 6, height: 6),
              prism.SkeletonPill(width: 6, height: 6),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (chips) ...[
          prism.SkeletonText(width: 80, style: titleStyle),
          const SizedBox(height: AppSpacing.sm),
          const Row(
            spacing: AppSpacing.xs,
            children: [
              prism.SkeletonPill(width: 72, height: 36),
              prism.SkeletonPill(width: 56, height: 36),
              prism.SkeletonPill(width: 64, height: 36),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (header) ...[
          const Row(
            children: [
              prism.SkeletonPill(width: 72, height: 72),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    prism.SkeletonText(width: 160),
                    SizedBox(height: AppSpacing.xs),
                    prism.SkeletonText(width: 100),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (blockHeight > 0) ...[
          prism.SkeletonPill(width: double.infinity, height: blockHeight),
          const SizedBox(height: AppSpacing.lg),
        ],
        prism.SkeletonText(width: 80, style: titleStyle),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.card),
            child: Row(
              children: [
                const prism.SkeletonPill(width: 48, height: 48),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      prism.SkeletonText(width: 150, style: rowStyle),
                      const SizedBox(height: AppSpacing.xs),
                      prism.SkeletonText(width: 96, style: rowStyle),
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
