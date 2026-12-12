import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../design/components/app_card.dart';
import '../design/components/states.dart' show EmptyState, ErrorState;
import '../design/motion/format_count.dart';
import '../models/lottery.dart';
import '../models/social.dart' show formatGroupTime;
import '../social/lottery_controller.dart';
import '../social/social_providers.dart';
import '../theme/glass.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 抽奖页：剩余次数、老虎机揭晓动画、奖项概率、中奖记录（卡密可复制）。
class LotteryPage extends ConsumerStatefulWidget {
  const LotteryPage({super.key});

  @override
  ConsumerState<LotteryPage> createState() => _LotteryPageState();
}

class _LotteryPageState extends ConsumerState<LotteryPage>
    with SingleTickerProviderStateMixin {
  static final Duration _spinDuration = AppMotion.count * 3;

  late final AnimationController _spin;

  /// 结果 Sheet 是否已经开着：动画监听与重建都可能触发，只开一次。
  bool _sheetOpen = false;

  int? _copiedRecordId;
  Timer? _copyReset;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: _spinDuration,
      value: ref.read(lotteryProvider).result == null ? 0 : 1,
    );
    _spin.addStatusListener((status) {
      if (status != AnimationStatus.completed || !mounted) return;
      final controller = ref.read(lotteryProvider);
      controller.reveal();
      controller.refreshAfterReveal();
      _presentResult();
    });
    // 页面在旋转中途被关掉：回来时直接把暂存结果显示出来，不卡在「抽奖中」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(lotteryProvider);
      if (controller.phase == LotteryPhase.spinning) {
        _spin.value = 1;
        controller.reveal();
        controller.refreshAfterReveal();
        _presentResult();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(lotteryProvider).load();
    });
  }

  @override
  void dispose() {
    _copyReset?.cancel();
    _spin.dispose();
    super.dispose();
  }

  Future<void> _draw() async {
    final controller = ref.read(lotteryProvider);
    final started = await controller.draw();
    if (!started || !mounted) return;
    if (disableAnimationsOf(context)) {
      _spin.value = 1;
      controller.reveal();
      controller.refreshAfterReveal();
      _presentResult();
      return;
    }
    _spin.forward(from: 0);
  }

  /// 结果只在 [LotteryController.reveal] 之后出现，这里用 prism Sheet 揭晓。
  void _presentResult() {
    final result = ref.read(lotteryProvider).result;
    if (result == null || _sheetOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openResultSheet(result);
    });
  }

  Future<void> _openResultSheet(LotteryResult result) async {
    if (_sheetOpen || !mounted) return;
    _sheetOpen = true;
    await prism.showSheet<void>(
      context: context,
      builder: (_) => _ResultSheet(result: result),
    );
    _sheetOpen = false;
  }

  Future<void> _copyRecord(LotteryRecord record) async {
    final code = record.code.trim();
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    _showCopiedBanner();
    _copyReset?.cancel();
    setState(() => _copiedRecordId = record.id);
    _copyReset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedRecordId = null);
    });
  }

  void _showCopiedBanner() {
    prism.BannerHost.maybeOf(
      context,
    )?.show('卡密已复制', level: prism.BannerLevel.success);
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        128,
      ),
      children: [
        _drawCard(controller, info),
        if (controller.notice != null) ...[
          const SizedBox(height: AppSpacing.card),
          _NoticeCard(message: controller.notice!),
        ],
        const SizedBox(height: AppSpacing.section),
        SectionTitle(
          '中奖记录',
          trailing: controller.records.isEmpty
              ? null
              : '${controller.records.length} 条',
        ),
        _records(controller),
        if (info.prizes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.section),
          _prizes(info),
        ],
        if (info.content.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            info.content,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  Widget _drawCard(LotteryController controller, LotteryInfo info) {
    final scheme = prism.Theme.of(context).colorScheme;
    final busy =
        controller.phase == LotteryPhase.requesting ||
        controller.phase == LotteryPhase.spinning;
    final reason = controller.blockReason();
    final drawn = info.myDrawn < 0 ? 0 : info.myDrawn;
    final limit = info.perUserLimit;
    final double? progress = limit > 0
        ? (drawn / limit).clamp(0.0, 1.0).toDouble()
        : null;
    final limits = [
      if (info.dailyLimit > 0) '今日剩 ${info.myTodayLeft}',
      if (info.weekLimit > 0) '本周剩 ${info.myWeekLeft}',
      '总剩 ${info.myQuota < 0 ? 0 : info.myQuota}',
    ].join(' · ');
    return GlassSurface(
      layer: AppGlassLayer.glass,
      radius: AppRadii.card,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (info.title.trim().isNotEmpty)
            Text(
              info.title,
              style: prism.AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
          if (info.content.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              info.content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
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
                    Text(
                      formatCount(info.myQuota < 0 ? 0 : info.myQuota),
                      style: prism.AppTextStyle.display
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.primary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      limits,
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '已抽 $drawn 次',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (limit > 0) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      '每人共 $limit 次',
                      style: prism.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: AppSpacing.md),
            prism.LinearProgressIndicator(value: progress, minHeight: 6),
          ],
          const SizedBox(height: AppSpacing.md),
          _SpinStatus(controller: controller),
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
          SizedBox(
            height: 48,
            child: prism.FilledButton(
              onPressed: controller.canDraw ? _draw : null,
              child: Text(
                busy
                    ? '抽奖中…'
                    : controller.phase == LotteryPhase.revealed
                    ? '再抽一次'
                    : '抽一次',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _records(LotteryController controller) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (controller.recordsLoading && controller.records.isEmpty) {
      return const _RecordsSkeleton();
    }
    if (controller.recordsError != null && controller.records.isEmpty) {
      return ErrorState(
        message: controller.recordsError!,
        onRetry: () => controller.loadRecords(),
      );
    }
    if (controller.records.isEmpty) {
      return const EmptyState(
        label: '还没有中奖记录',
        description: '抽一次试试，中奖卡密会出现在这里',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prism.generateGroup([
          for (final record in controller.records) _recordRow(record),
        ]),
        if (controller.hasMoreRecords)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: prism.TonalButton(
                label: controller.recordsLoadingMore ? '加载中…' : '加载更多',
                size: prism.TonalButtonSize.compact,
                onPressed: controller.recordsLoadingMore
                    ? null
                    : () => controller.loadRecords(refresh: false),
              ),
            ),
          ),
        if (controller.recordsError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              controller.recordsError!,
              textAlign: TextAlign.center,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.error),
            ),
          ),
      ],
    );
  }

  /// 一条中奖记录：奖品名 + 卡密 + 时间，整行或按钮都能复制。
  Widget _recordRow(LotteryRecord record) {
    final scheme = prism.Theme.of(context).colorScheme;
    final code = record.code.trim();
    final copied = _copiedRecordId == record.id;
    final meta = [
      formatGroupTime(record.createdAt),
      if (record.cardType.trim().isNotEmpty) record.cardType,
      if (record.statusLabel.isNotEmpty) record.statusLabel,
    ].join(' · ');
    return prism.DecorationListItem(
      alignment: prism.ListRowAlignment.top,
      title: Text(
        record.prizeName.trim().isEmpty ? '未知奖项' : record.prizeName,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 2),
          Text(
            code.isEmpty ? '暂无卡密' : code,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurface, fontFamily: 'monospace'),
          ),
          const SizedBox(height: 2),
          Text(meta),
        ],
      ),
      trailing: code.isEmpty
          ? null
          : prism.TonalButton(
              label: copied ? '已复制' : '复制',
              size: prism.TonalButtonSize.compact,
              glyph: copied ? Glyphs.check : Glyphs.copy,
              onPressed: () => _copyRecord(record),
            ),
      onPressed: code.isEmpty ? null : () => _copyRecord(record),
    );
  }

  Widget _prizes(LotteryInfo info) {
    final scheme = prism.Theme.of(context).colorScheme;
    final prizes = [
      for (final prize in info.prizes)
        if (prize.name.trim().isNotEmpty) prize,
    ];
    final total = prizes.fold<int>(
      0,
      (sum, prize) => sum + (prize.weight > 0 ? prize.weight : 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('奖品'),
        for (final prize in prizes)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: GlassSurface(
              layer: AppGlassLayer.glass,
              radius: AppRadii.card,
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: scheme.primaryContainer,
                      shape: prism.AppShape.all(AppRadii.md),
                    ),
                    child: Text(
                      String.fromCharCode(prize.name.runes.first),
                      style: prism.AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onPrimaryContainer),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          prize.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.subheadline
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.onSurface),
                        ),
                        Text(
                          [
                            prize.cardType.trim().isEmpty
                                ? '虚拟奖品'
                                : prize.cardType,
                            if (info.showStock != 0)
                              '剩 ${prize.left < 0 ? 0 : prize.left} 份',
                          ].join(' · '),
                          style: prism.AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    lotteryPrizeChance(prize.weight, total),
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            '概率按奖项权重换算，仅供参考，以实际抽奖结果为准。',
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// 权重换算成展示概率：总权重为 0 时给「—」，≥10% 取整、否则保留一位。
String lotteryPrizeChance(int weight, int totalWeight) {
  if (weight <= 0 || totalWeight <= 0) return '—';
  final percent = weight * 100 / totalWeight;
  final text = percent >= 10
      ? percent.toStringAsFixed(0)
      : percent.toStringAsFixed(1);
  return '$text%';
}

/// 老虎机奖项池：空池不能显示「抽奖中」——那是正在转的文案。
List<String> lotteryReelPool(List<String> labels, {required bool spinning}) =>
    labels.isEmpty ? [spinning ? '抽奖中' : '暂无可抽奖项'] : labels;

/// 抽奖状态：idle / 抽奖中 / 最近结果，弹簧淡入。
///
class _SpinStatus extends StatelessWidget {
  const _SpinStatus({required this.controller});

  final LotteryController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final result = controller.result;
    final busy =
        controller.phase == LotteryPhase.requesting ||
        controller.phase == LotteryPhase.spinning;
    final Widget child;
    if (busy) {
      child = Row(
        key: const ValueKey('spinning'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const prism.ActivityIndicator(size: 20),
          const SizedBox(width: AppSpacing.xs),
          Text(
            '抽奖中…',
            style: prism.AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
        ],
      );
    } else if (result != null) {
      child = Column(
        key: ValueKey('result-${result.drawId}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            result.prizeName.trim().isEmpty ? '谢谢参与' : result.prizeName,
            textAlign: TextAlign.center,
            style: prism.AppTextStyle.title3
                .of(context, emphasized: true)
                .copyWith(color: scheme.primary),
          ),
          if (result.hasCode)
            Text(
              '卡密 ${result.code}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      );
    } else {
      child = Text(
        '准备好就抽一次',
        key: const ValueKey('idle'),
        style: prism.AppTextStyle.subheadline
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return SizedBox(
      height: 72,
      child: Center(
        child: AnimatedSwitcher(
          duration: AppMotion.release,
          switchInCurve: AppMotion.settle,
          switchOutCurve: AppMotion.fade,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: 0.9,
                end: 1,
              ).animate(animation),
              child: child,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 抽奖结果：prism Sheet，中奖时给出卡密与复制。
class _ResultSheet extends StatefulWidget {
  const _ResultSheet({required this.result});

  final LotteryResult result;

  @override
  State<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends State<_ResultSheet> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final code = widget.result.code.trim();
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    prism.BannerHost.maybeOf(
      context,
    )?.show('卡密已复制', level: prism.BannerLevel.success);
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final result = widget.result;
    final won = result.hasCode;
    final prize = result.prizeName.trim().isEmpty ? '奖品' : result.prizeName;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const prism.SheetDragHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: won
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerHigh,
                      shape: BoxShape.circle,
                    ),
                    child: GlyphIcon(
                      won ? Glyphs.check : Glyphs.close,
                      size: 26,
                      color: won
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  won ? '恭喜中奖' : '这次没有抽到奖品',
                  textAlign: TextAlign.center,
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: won ? scheme.primary : scheme.onSurface),
                ),
                if (won) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    prize,
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.title2
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                  if (result.cardType.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      result.cardType,
                      textAlign: TextAlign.center,
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(AppRadii.small),
                    ),
                    child: Text(
                      result.code,
                      textAlign: TextAlign.center,
                      style: prism.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(
                            color: scheme.onSurface,
                            fontFamily: 'monospace',
                          ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  prism.TonalButton(
                    label: _copied ? '已复制' : '复制卡密',
                    size: prism.TonalButtonSize.bar,
                    glyph: _copied ? Glyphs.check : Glyphs.copy,
                    onPressed: _copy,
                  ),
                ] else ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '抽奖机会已扣除，可以关注群公告获取更多机会。',
                    textAlign: TextAlign.center,
                    style: prism.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: prism.TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlyphIcon(Glyphs.clearField, size: 18, color: scheme.error),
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

class _RecordsSkeleton extends StatelessWidget {
  const _RecordsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 3; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: prism.SkeletonPill(width: double.infinity, height: 64),
          ),
      ],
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
