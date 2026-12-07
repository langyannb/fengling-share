import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/components/states.dart';
import '../design/motion/count_up_text.dart';
import '../models/lottery.dart';
import '../models/social.dart' show formatGroupTime;
import '../social/lottery_controller.dart';
import '../social/social_providers.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 抽奖页：剩余次数、老虎机揭晓动画、卡密复制、中奖记录。
class LotteryPage extends ConsumerStatefulWidget {
  const LotteryPage({super.key});

  @override
  ConsumerState<LotteryPage> createState() => _LotteryPageState();
}

class _LotteryPageState extends ConsumerState<LotteryPage>
    with SingleTickerProviderStateMixin {
  static final Duration _spinDuration = AppMotion.count * 3;

  late final AnimationController _spin;
  late final CurvedAnimation _spinCurve;
  int? _copiedDrawId;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: _spinDuration,
      value: ref.read(lotteryProvider).result == null ? 0 : 1,
    );
    _spinCurve = CurvedAnimation(parent: _spin, curve: AppMotion.settle);
    _spin.addStatusListener((status) {
      if (status != AnimationStatus.completed || !mounted) return;
      final controller = ref.read(lotteryProvider);
      controller.reveal();
      controller.refreshAfterReveal();
    });
    // 页面在旋转中途被关掉：回来时直接把暂存结果显示出来，不卡在「抽奖中」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(lotteryProvider);
      if (controller.phase == LotteryPhase.spinning) {
        controller.reveal();
        controller.refreshAfterReveal();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(lotteryProvider).load();
    });
  }

  @override
  void dispose() {
    _spinCurve.dispose();
    _spin.dispose();
    super.dispose();
  }

  Future<void> _draw() async {
    final controller = ref.read(lotteryProvider);
    final started = await controller.draw();
    if (!started || !mounted) return;
    if (disableAnimationsOf(context)) {
      controller.reveal();
      controller.refreshAfterReveal();
      return;
    }
    _spin.forward(from: 0);
  }

  Future<void> _copy(String code, int drawId) async {
    if (code.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _copiedDrawId = drawId);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(lotteryProvider);
    final info = controller.info;
    final Widget body;
    if (info == null) {
      body = controller.loading
          ? const _LotterySkeleton()
          : ErrorState(
              message: controller.loadError ?? '抽奖信息加载失败',
              onRetry: controller.load,
            );
    } else {
      body = _content(controller, info);
    }
    return prism.PrismScaffold(
      bar: PageBar(
        title: info != null && info.title.trim().isNotEmpty ? info.title : '抽奖',
        leading: PageBar.back(context),
      ),
      body: PageBody(child: body),
    );
  }

  Widget _content(LotteryController controller, LotteryInfo info) {
    final scheme = prism.Theme.of(context).colorScheme;
    final busy =
        controller.phase == LotteryPhase.requesting ||
        controller.phase == LotteryPhase.spinning;
    final reason = controller.blockReason();
    final result = controller.result;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        128,
      ),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '剩余次数',
                          style: prism.AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        CountUpText(
                          value: info.myQuota < 0 ? 0 : info.myQuota,
                          style: prism.AppTextStyle.title1
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.primary),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '已抽 ${info.myDrawn} 次',
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                      if (info.perUserLimit > 0) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '每人共 ${info.perUserLimit} 次',
                          style: prism.AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _LotteryReel(
                spin: _spin,
                curve: _spinCurve,
                spinning: controller.phase == LotteryPhase.spinning,
                resultLabel: result?.prizeName ?? info.emptyText,
                labels: [
                  for (final prize in info.prizes)
                    if (prize.name.trim().isNotEmpty) prize.name,
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (reason != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    reason,
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              prism.TonalButton(
                label: busy
                    ? '抽奖中…'
                    : controller.phase == LotteryPhase.revealed
                    ? '再抽一次'
                    : '抽一次',
                size: prism.TonalButtonSize.bar,
                onPressed: controller.canDraw ? _draw : null,
              ),
            ],
          ),
        ),
        if (controller.notice != null) ...[
          const SizedBox(height: AppSpacing.card),
          _NoticeCard(message: controller.notice!, error: true),
        ],
        if (result != null) ...[
          const SizedBox(height: AppSpacing.card),
          _ResultCard(
            result: result,
            copied: _copiedDrawId == result.drawId,
            onCopy: () => _copy(result.code, result.drawId),
          ),
        ],
        const SizedBox(height: AppSpacing.section),
        const SectionTitle('中奖记录'),
        _records(controller),
      ],
    );
  }

  Widget _records(LotteryController controller) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (controller.recordsLoading && controller.records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Center(child: prism.SkeletonText(width: 120)),
      );
    }
    if (controller.recordsError != null && controller.records.isEmpty) {
      return Column(
        children: [
          Text(
            controller.recordsError!,
            textAlign: TextAlign.center,
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          prism.TonalButton(
            label: '重新加载记录',
            size: prism.TonalButtonSize.compact,
            onPressed: () => controller.loadRecords(),
          ),
        ],
      );
    }
    if (controller.records.isEmpty) {
      return Text(
        '还没有中奖记录，抽一次试试。',
        style: prism.AppTextStyle.footnote
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final record in controller.records)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.card),
            child: AppCard(
              padding: EdgeInsets.zero,
              child: ContentListRow(
                title: record.prizeName.trim().isEmpty
                    ? '未知奖项'
                    : record.prizeName,
                subtitle: [
                  formatGroupTime(record.createdAt),
                  if (record.cardType.trim().isNotEmpty) record.cardType,
                ].join(' · '),
                showChevron: false,
                trailing: record.statusLabel.isEmpty
                    ? null
                    : Text(
                        record.statusLabel,
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.primary),
                      ),
              ),
            ),
          ),
        if (controller.hasMoreRecords)
          Center(
            child: prism.TonalButton(
              label: controller.recordsLoadingMore ? '加载中…' : '加载更多',
              size: prism.TonalButtonSize.compact,
              onPressed: controller.recordsLoadingMore
                  ? null
                  : () => controller.loadRecords(refresh: false),
            ),
          ),
      ],
    );
  }
}

/// 老虎机奖项池：空池不能显示「抽奖中」——那是正在转的文案。
List<String> lotteryReelPool(List<String> labels, {required bool spinning}) =>
    labels.isEmpty ? [spinning ? '抽奖中' : '暂无可抽奖项'] : labels;

/// 老虎机：一列奖项在窗口里滚过，`AppMotion.settle` 弹停在中奖结果上。
///
/// 动画由页面持有，结果卡片只在 [LotteryController.reveal] 之后出现。
class _LotteryReel extends StatelessWidget {
  const _LotteryReel({
    required this.spin,
    required this.curve,
    required this.spinning,
    required this.labels,
    required this.resultLabel,
  });

  static const double itemHeight = 72;
  static const int loops = 6;

  final AnimationController spin;
  final Animation<double> curve;

  /// 只有真在转的时候才显示「抽奖中」；空池是「暂无可抽奖项」。
  final bool spinning;
  final List<String> labels;
  final String resultLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final pool = lotteryReelPool(labels, spinning: spinning);
    final finalLabel = resultLabel.trim().isEmpty ? '谢谢参与' : resultLabel;
    final items = <String>[for (var i = 0; i < loops; i++) ...pool, finalLabel];
    final distance = (items.length - 1) * itemHeight;
    return Container(
      height: itemHeight,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // Positioned 只给左右和顶部：高度不约束，整列才会溢出窗口而不是被压扁。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedBuilder(
                animation: spin,
                builder: (context, _) {
                  final t = spin.status == AnimationStatus.completed
                      ? 1.0
                      : curve.value.clamp(0.0, 1.0);
                  return Transform.translate(
                    offset: Offset(0, -distance * t),
                    child: Column(
                      children: [
                        for (final label in items)
                          SizedBox(
                            height: itemHeight,
                            child: Center(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: prism.AppTextStyle.title2
                                    .of(context, emphasized: true)
                                    .copyWith(color: scheme.onSurface),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.message, this.error = false});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final color = error ? scheme.error : scheme.primary;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.info_circle, size: 18, color: color),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              message,
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.result,
    required this.copied,
    required this.onCopy,
  });

  final LotteryResult result;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final won = result.hasCode;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            won
                ? '🎉 恭喜抽中 ${result.prizeName.trim().isEmpty ? '奖品' : result.prizeName}'
                : '这次没有抽到奖品',
            style: prism.AppTextStyle.headline
                .of(context, emphasized: true)
                .copyWith(color: won ? scheme.primary : scheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (won) ...[
            if (result.cardType.trim().isNotEmpty)
              Text(
                result.cardType,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadii.small),
              ),
              child: Text(
                result.code,
                style: prism.AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: prism.TonalButton(
                label: copied ? '已复制' : '复制卡密',
                size: prism.TonalButtonSize.compact,
                onPressed: onCopy,
              ),
            ),
          ] else
            Text(
              '抽奖机会已扣除，可以关注群公告获取更多机会。',
              style: prism.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _LotterySkeleton extends StatelessWidget {
  const _LotterySkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.page,
      ),
      children: [
        const prism.SkeletonText(width: 120),
        const SizedBox(height: AppSpacing.sm),
        prism.SkeletonPill(width: double.infinity, height: 72),
        const SizedBox(height: AppSpacing.md),
        prism.SkeletonPill(width: double.infinity, height: 44),
        const SizedBox(height: AppSpacing.lg),
        for (var i = 0; i < 3; i++) ...[
          const prism.SkeletonText(width: 200),
          const SizedBox(height: AppSpacing.xs),
        ],
      ],
    );
  }
}
