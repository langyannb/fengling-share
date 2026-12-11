import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../design/components/app_card.dart' as design;
import '../../design/motion/app_hero.dart';
import '../../design/motion/fade_in_image_box.dart';
import '../../download/app_download_action.dart';
import '../../models/app_item.dart';
import '../../theme/glass.dart';
import '../../theme/tokens.dart';
import '../catalog.dart';
import 'dialogs.dart';

/// 商店式软件卡：左图标、中间名称/版本/下载数/分类标签、右侧「获取 / 安装」按钮。
///
/// 首页与分类/搜索共用。图标 18dp 圆角 + 轻阴影是商店列表的层次来源；
/// 整卡点击进详情，行尾按钮自己接手势去做下载，两者互不干扰。
/// [heroScope] 传了才包 Hero（详情头图会从这张卡飞过去）。
class StoreAppRow extends StatelessWidget {
  const StoreAppRow({
    super.key,
    required this.item,
    this.onPressed,
    this.heroScope,
    this.bottomGap = AppSpacing.card,
  });

  final AppItem item;
  final VoidCallback? onPressed;
  final String? heroScope;
  final double bottomGap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = appMetaLine(item);
    final category = (item.categoryName ?? '').trim();
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: design.AppCard(
        padding: EdgeInsets.zero,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              AppHero(
                scope: heroScope ?? '',
                appId: item.id,
                enabled: heroScope != null,
                child: _Icon(item: item),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      // 分类页右栏的卡片只有 ~236dp，标题区剩 ~100dp，单行
                      // 只放得下 5 个字；两行让 8-10 字的名字完整可读。
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (category.isNotEmpty || item.isNew == 1) ...[
                      const SizedBox(height: AppSpacing.xs - 2),
                      Row(
                        children: [
                          if (category.isNotEmpty)
                            _CategoryTag(
                              label: category,
                              tint: categoryColor(
                                item.categoryColor ?? '',
                                scheme.primary,
                              ),
                            ),
                          if (category.isNotEmpty && item.isNew == 1)
                            const SizedBox(width: AppSpacing.xxs),
                          if (item.isNew == 1) const _NewTag(),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _InstallButton(item: item, onOpen: onPressed),
            ],
          ),
        ),
      ),
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon({required this.item});

  final AppItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppElevation.card,
      ),
      child: FadeInImageBox(
        url: item.icon,
        width: 58,
        height: 58,
        radius: AppRadii.card,
        fallback: _IconFallback(name: item.name),
      ),
    );
  }
}

class _IconFallback extends StatelessWidget {
  const _IconFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Center(
        child: Text(
          name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
          style: prism.AppTextStyle.title2
              .of(context, emphasized: true)
              .copyWith(color: scheme.primary),
        ),
      ),
    );
  }
}

/// 分类标签：中性底 + 分类色圆点，深色主题下也不会读不出字。
class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.label, required this.tint});

  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            label,
            maxLines: 1,
            style: prism.AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _NewTag extends StatelessWidget {
  const _NewTag();

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        '新',
        style: prism.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: scheme.onPrimaryContainer),
      ),
    );
  }
}

/// 行尾的下载按钮，两态看列表数据里有没有 APK 直链：
///
/// - 没有直链（现在全部如此）：显示「获取」，点一下就是进详情页，和点卡片一样；
/// - 有 `.apk` 直链（后端补 `apk_url` 后）：显示「安装」，点一下直接入队，
///   成功后原位显示「已加入」两秒。
///
/// 命中由按钮自己的手势识别器接住，点它不会同时触发整卡进详情。
class _InstallButton extends ConsumerStatefulWidget {
  const _InstallButton({required this.item, this.onOpen});

  final AppItem item;

  /// 整卡进详情的回调；「获取」直接复用它，不在这里再 push 一个详情页。
  final VoidCallback? onOpen;

  @override
  ConsumerState<_InstallButton> createState() => _InstallButtonState();
}

class _InstallButtonState extends ConsumerState<_InstallButton> {
  static const _noteDuration = Duration(seconds: 2);
  static const _busyWidth = 56.0;

  bool _busy = false;
  bool _added = false;
  Timer? _noteTimer;

  @override
  void dispose() {
    _noteTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy || _added) return;
    setState(() => _busy = true);
    final result = await startAppDownload(ref, widget.item);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.outcome == AppDownloadOutcome.started) {
      _noteTimer?.cancel();
      setState(() => _added = true);
      _noteTimer = Timer(_noteDuration, () {
        if (mounted) setState(() => _added = false);
      });
      return;
    }
    await showMessage(
      context,
      title: '下载失败',
      message: result.message,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 忙碌与按钮同宽，入队时不把整行文字挤一下。
    if (_busy) {
      return SizedBox(
        width: _busyWidth,
        height: prism.TonalButtonSize.compact.button,
        child: const Center(child: prism.ActivityIndicator(size: 18)),
      );
    }
    if (directApkUrl(widget.item) == null) {
      return _primaryButton('获取', widget.onOpen);
    }
    if (_added) {
      // 成功反馈弱化：灰色「已加入」两秒，不再抢主色。
      return prism.TonalButton(
        label: '已加入',
        size: prism.TonalButtonSize.compact,
        onPressed: null,
      );
    }
    return _primaryButton('安装', _start);
  }

  /// 主色实心按钮：整行唯一的色彩落点。tonal 在深浅两档都太弱，行里看不出
  /// 可点；实心 primary + onPrimary 两种主题都够显眼。
  Widget _primaryButton(String label, VoidCallback? onPressed) {
    return prism.TonalButtonTheme(
      grouped: true,
      size: prism.TonalButtonSize.compact,
      child: prism.FilledButton(
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// 分类页网格卡：图标 + 两行标题 + 元信息 + 底部标签/安装键。
///
/// 与 [StoreAppRow] 的区别是给标题两行、把标签和按钮放到单独一行，
/// 右栏只有 240~360dp 时文字不会被挤成「五个字 + 省略号」。
class StoreAppGridCard extends StatelessWidget {
  const StoreAppGridCard({
    super.key,
    required this.item,
    this.onPressed,
    this.heroScope,
  });

  final AppItem item;
  final VoidCallback? onPressed;
  final String? heroScope;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = appMetaLine(item);
    final category = (item.categoryName ?? '').trim();
    final edge = solidEdgeOf(scheme);
    // 整面 tint 是 prism PressSurface 的 iOS 27 按法；分类页不再自己缩放。
    return prism.PressSurface(
      fill: context.raisedSurfaceLevel.colorOf(scheme),
      shape: prism.AppShape.all(AppRadii.card),
      look: prism.PressLook.tint,
      side: edge == null ? BorderSide.none : BorderSide(color: edge),
      ringColor: scheme.primary,
      padding: const EdgeInsets.all(AppSpacing.sm),
      onPressed: onPressed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppHero(
                  scope: heroScope ?? '',
                  appId: item.id,
                  enabled: heroScope != null,
                  child: _Icon(item: item),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.callout
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface, height: 1.25),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.xxs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    if (category.isNotEmpty)
                      _CategoryTag(
                        label: category,
                        tint: categoryColor(
                          item.categoryColor ?? '',
                          scheme.primary,
                        ),
                      ),
                    if (item.isNew == 1) const _NewTag(),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _InstallButton(item: item, onOpen: onPressed),
            ],
          ),
        ],
      ),
    );
  }
}

/// 无卡片的紧凑条目（横向精选栏用）：图标 + 名称 + 一行元信息。
class StoreAppTile extends StatelessWidget {
  const StoreAppTile({
    super.key,
    required this.item,
    this.onPressed,
    this.heroScope,
    this.width = 156,
  });

  final AppItem item;
  final VoidCallback? onPressed;

  /// 精选栏和主列表会同时挂同一个 app，tag 必须按来源分开。
  final String? heroScope;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final meta = appMetaLine(item);
    return SizedBox(
      width: width,
      child: design.AppCard(
        padding: const EdgeInsets.all(AppSpacing.sm),
        onTap: onPressed,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppHero(
              scope: heroScope ?? '',
              appId: item.id,
              enabled: heroScope != null,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  boxShadow: AppElevation.card,
                ),
                child: FadeInImageBox(
                  url: item.icon,
                  width: 52,
                  height: 52,
                  radius: AppRadii.card,
                  fallback: _IconFallback(name: item.name),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
