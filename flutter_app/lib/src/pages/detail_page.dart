import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';

import '../browse/browse_providers.dart';
import '../browser/browser_rules.dart';
import '../browse/pan_type.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../comments/comment_section.dart';
import '../design/components/app_card.dart';
import '../design/components/collapsing_header.dart';
import '../design/components/content_list_row.dart';
import '../design/components/skeleton_group.dart';
import '../design/components/states.dart';
import '../design/motion/app_hero.dart';
import '../design/motion/count_up_text.dart';
import '../design/motion/cross_fade_async.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../download/apk_link.dart';
import '../download/download_providers.dart';
import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/pan_link.dart';
import '../theme/tokens.dart';
import 'download_center_page.dart';
import 'page_bar.dart';
import 'web_page.dart';

/// 详情页：折叠头图、截图、整合包/子包、网盘链接（link_click）、和谐反馈。
class AppDetailPage extends ConsumerStatefulWidget {
  const AppDetailPage({super.key, required this.appId, this.heroScope});

  final int appId;

  /// 从哪条列表点进来；用它拼 Hero tag，避免同时挂着的列表撞 tag。
  final String? heroScope;

  @override
  ConsumerState<AppDetailPage> createState() => _AppDetailPageState();
}

class _AppDetailPageState extends ConsumerState<AppDetailPage> {
  final _scroll = ScrollController();

  /// 头图标题淡完的位置：滚过这里改由 bar 标题接管，避免两个标题同时在屏。
  static const _barTitleOffset = 180.0;
  bool _showBarTitle = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > _barTitleOffset;
    if (show != _showBarTitle) setState(() => _showBarTitle = show);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(appDetailProvider(widget.appId));
    final app = detail.asData?.value.app;
    return prism.PrismScaffold(
      // 返回键固定在 bar 里：头图收起时图标不会压到它。
      bar: PageBar(
        title: _showBarTitle ? (app?.name ?? '软件详情') : null,
        leading: PageBar.back(context),
      ),
      body: PageBody(
        child: CrossFadeAsync<AppDetail>(
          value: detail,
          loading: const SkeletonGroup(
            header: true,
            blockHeight: 220,
            rows: 3,
          ),
          onRetry: () => ref.invalidate(appDetailProvider(widget.appId)),
          error: (error, retry) =>
              ErrorState(message: messageOf(error), onRetry: retry),
          data: (data) => _DetailBody(
            detail: data,
            heroScope: widget.heroScope,
            controller: _scroll,
          ),
        ),
      ),
    );
  }
}

class _DetailBody extends ConsumerStatefulWidget {
  const _DetailBody({
    required this.detail,
    required this.heroScope,
    required this.controller,
  });

  final AppDetail detail;
  final String? heroScope;
  final ScrollController controller;

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody>
    with TickerProviderStateMixin {
  /// 内容比视口矮时补的空白：让头图能滚到完全收起，而不是停在半截。
  double _bottomFiller = 0;

  /// 0 = 详情，1 = 评论，2 = 推荐。
  int _tab = 0;

  /// 切 tab 的淡入；换内容那一帧从 0 起播。
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: AppMotion.enter,
    value: 1,
  );
  late final Animation<double> _fadeOpacity = _fade.drive(
    CurveTween(curve: AppMotion.fade),
  );

  /// 进页面时内容错峰上浮淡入（图标由 Hero 落位，这里只管文字与卡片）。
  /// 路由本身的弹簧只有 ~200ms，撑不满「图标落位→内容跟上」的节奏，所以
  /// 用一条独立的 340ms 时间线；返回时跟着路由反向。
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (identical(animation, _routeAnimation)) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _routeAnimation = animation?..addStatusListener(_onRouteStatus);
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse && _enter.isAnimating) {
      _enter.reverse();
    }
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    if (!disableAnimationsOf(context)) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _enter.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.detail.app;
    final meta = [
      if ((app.categoryName ?? '').isNotEmpty) app.categoryName!,
      if (app.downloadCount > 0) '${app.downloadCount} 次下载',
      if (app.rating > 0) '评分 ${app.rating.toStringAsFixed(1)}',
    ].join(' · ');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bottomFiller > 0) return;
      final position = widget.controller.hasClients
          ? widget.controller.position
          : null;
      if (position == null || !position.hasContentDimensions) return;
      final need = CollapsingHeader.defaultHeight - position.maxScrollExtent;
      if (need > 0) setState(() => _bottomFiller = need + 1);
    });
    return CustomScrollView(
      controller: widget.controller,
      slivers: [
        CollapsingHeader(
          image: _HeaderBackdrop(app: app),
          icon: AppHero(
            scope: widget.heroScope ?? '',
            appId: app.id,
            enabled: widget.heroScope != null,
            child: _AppIcon(app: app),
          ),
          title: app.name,
          subtitle: meta.isEmpty ? null : meta,
          badge: app.version.isEmpty ? null : 'v${app.version}',
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.xs,
              AppSpacing.page,
              0,
            ),
            child: _Enter(
              animation: _enter,
              begin: 0.16,
              end: 0.52,
              rise: 10,
              child: _TabStrip(index: _tab, onChanged: _selectTab),
            ),
          ),
        ),
        SliverFadeTransition(
          opacity: _fadeOpacity,
          sliver: SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.md,
              AppSpacing.page,
              96,
            ),
            // 滚动位置留在同一个 controller 上，切回来不会跳回顶部。
            sliver: SliverList.list(
              children: [
                // 逐块错峰：图标落位的同时，下面的卡片依次上浮淡入，不是同帧全出。
                for (final (i, child)
                    in switch (_tab) {
                      1 => [CommentSection(appId: app.id)],
                      2 => [_recommendTab(app)],
                      _ => _detailChildren(app),
                    }.indexed)
                  _Enter(
                    animation: _enter,
                    begin: (0.24 + i * 0.05).clamp(0.0, 0.9),
                    end: (0.62 + i * 0.05).clamp(0.1, 1.0),
                    rise: 16,
                    child: child,
                  ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: _bottomFiller)),
      ],
    );
  }

  /// 详情 tab：介绍、截图、整合包、下载链接、和谐反馈。
  List<Widget> _detailChildren(AppItem app) {
    final scheme = prism.Theme.of(context).colorScheme;
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '介绍',
              style: prism.AppTextStyle.headline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              (app.description ?? '').trim().isEmpty
                  ? '这个软件还没有写介绍。'
                  : app.description!.trim(),
              style: prism.AppTextStyle.callout
                  .of(context)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Text(
                  '下载 ',
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                CountUpText(
                  value: app.downloadCount,
                  style: prism.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                Text(
                  ' 次',
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                if (app.updatedAt.isNotEmpty) ...[
                  Text(
                    ' · ',
                    style: prism.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Expanded(
                    child: Text(
                      '更新于 ${app.updatedAt}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      if (app.screenshots.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.card),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle('截图', trailing: '${app.screenshots.length} 张'),
              SizedBox(
                height: 220,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: app.screenshots.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (context, index) => FadeInImageBox(
                    url: app.screenshots[index],
                    width: 124,
                    height: 220,
                    radius: AppRadii.md,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      if (widget.detail.parentPack != null) ...[
        const SizedBox(height: AppSpacing.card),
        AppCard(
          padding: EdgeInsets.zero,
          onTap: () => prism.BaseNavigator.push(
            context,
            AppDetailPage(appId: widget.detail.parentPack!.id),
          ),
          child: ContentListRow(
            leading: SizedBox.square(
              dimension: 44,
              child: FadeInImageBox(
                url: widget.detail.parentPack!.icon,
                radius: AppRadii.small,
              ),
            ),
            title: widget.detail.parentPack!.name,
            subtitle: '整合包 · 这里是其中的一个子项',
            badge: '整合包',
          ),
        ),
      ],
      if (widget.detail.packItems.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.section),
        SectionTitle('整合包子项', trailing: '${widget.detail.packItems.length} 个'),
        StaggerList(
          children: [
            for (final item in widget.detail.packItems)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.card),
                child: _PackItemRow(item: item),
              ),
          ],
        ),
      ],
      const SizedBox(height: AppSpacing.section),
      SectionTitle('下载', trailing: '${widget.detail.panLinks.length} 个链接'),
      if (widget.detail.panLinks.isEmpty)
        Text(
          '暂时没有可用的下载链接，可以用下面的「反馈和谐」告诉我们。',
          style: prism.AppTextStyle.footnote
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        )
      else
        StaggerList(
          children: [
            for (final link in widget.detail.panLinks)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.card),
                child: _PanLinkCard(link: link, appName: app.name),
              ),
          ],
        ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: Text(
              '下载次数来自链接点击统计；链接失效请反馈。',
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          prism.TonalButton(
            label: '反馈和谐',
            size: prism.TonalButtonSize.compact,
            onPressed: () =>
                _reportHarm(context, appId: app.id, appName: app.name),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.section),
    ];
  }

  /// 推荐 tab：后端没有 related/recommend 类 action（试过 app_related /
  /// related / recommend / app_similar 均 404），退化成「同分类的其他软件」，
  /// 按下载量把热门的排前面。
  Widget _recommendTab(AppItem app) {
    final categoryId = app.categoryId ?? 0;
    if (categoryId <= 0) {
      return const SizedBox(
        height: 260,
        child: EmptyState(label: '暂时没有相关推荐', description: '这个软件还没有分类，先看详情吧。'),
      );
    }
    final query = AppsQuery(categoryId: categoryId);
    return ref
        .watch(appsProvider(query))
        .when(
          loading: () => Column(
            children: [
              for (var i = 0; i < 3; i++)
                const Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.card),
                  child: prism.SkeletonPill(width: double.infinity, height: 64),
                ),
            ],
          ),
          error: (error, _) => SizedBox(
            height: 220,
            child: ErrorState(
              message: messageOf(error),
              onRetry: () => ref.invalidate(appsProvider(query)),
            ),
          ),
          data: (list) {
            final others = [
              for (final item in list)
                if (item.id != app.id) item,
            ]..sort((a, b) => b.downloadCount.compareTo(a.downloadCount));
            // 只挑前 20 个：整个库一个分类最多几十个，再多也没人翻到底。
            final top = others.take(20).toList();
            if (top.isEmpty) {
              return const SizedBox(
                height: 260,
                child: EmptyState(label: '同类里还没有别的软件', description: '过几天再来看看。'),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle('同类热门', trailing: '${top.length} 个'),
                for (final item in top)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.card),
                    child: _RecommendRow(item: item),
                  ),
              ],
            );
          },
        );
  }
}

/// 进页面时的入场：按 [begin]..[end] 在时间线上错峰淡入 + 轻微上浮。
///
/// 只改 opacity/transform，不动布局；`reduce motion` 时直接给内容。
class _Enter extends StatelessWidget {
  const _Enter({
    required this.animation,
    required this.begin,
    required this.end,
    required this.child,
    this.rise = 14,
  });

  final Animation<double> animation;
  final double begin;
  final double end;
  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (disableAnimationsOf(context)) return child;
    // 直接用 Interval 算值，不建 CurvedAnimation：后者每次 build 都会往
    // 控制器上加监听，切 tab 反复重建会越积越多。
    final curve = Interval(begin, end, curve: AppMotion.fade);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final value = curve.transform(animation.value).clamp(0.0, 1.0);
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, rise * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 「详情 | 评论 | 推荐」：选中项文字变重，下划线滑过去。
class _TabStrip extends StatelessWidget {  const _TabStrip({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const _labels = ['详情', '评论', '推荐'];

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / _labels.length;
        return SizedBox(
          height: 44,
          child: Stack(
            children: [
              Row(
                children: [
                  for (var i = 0; i < _labels.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(i),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: AppMotion.enter,
                              curve: AppMotion.fade,
                              style: prism.AppTextStyle.subheadline
                                  .of(context, emphasized: i == index)
                                  .copyWith(
                                    color: i == index
                                        ? scheme.onSurface
                                        : scheme.onSurfaceVariant,
                                  ),
                              child: Text(_labels[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              AnimatedPositioned(
                duration: AppMotion.enter,
                curve: AppMotion.fade,
                bottom: 0,
                left: width * index + width * 0.3,
                width: width * 0.4,
                height: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 推荐条目：同分类的另一个软件，点开是它自己的详情页。
class _RecommendRow extends StatelessWidget {
  const _RecommendRow({required this.item});

  final AppItem item;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.version.isNotEmpty) 'v${item.version}',
      if (item.downloadCount > 0) '${item.downloadCount} 次下载',
    ].join(' · ');
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () =>
          prism.BaseNavigator.push(context, AppDetailPage(appId: item.id)),
      child: ContentListRow(
        leading: SizedBox.square(
          dimension: 44,
          child: FadeInImageBox(url: item.icon, radius: AppRadii.small),
        ),
        title: item.name,
        subtitle: meta.isEmpty ? null : meta,
      ),
    );
  }
}

/// 头图背景：冷暖渐变打底，再叠一层铺满整个头图的大幅模糊图标（iOS 专辑封面式）。
///
/// 之前的做法是把图标缩成 200dp 卡片贴在右上角：图标里的文字被放大成半透明巨字，
/// 还带硬边，一眼就是「贴上去的」。模糊 + 铺满后只剩一团同色系的色光。
class _HeaderBackdrop extends StatelessWidget {
  const _HeaderBackdrop({required this.app});

  final AppItem app;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                scheme.primaryContainer,
                scheme.secondaryContainer,
                scheme.surfaceContainerHigh,
              ],
            ),
          ),
        ),
        if (app.icon.isNotEmpty)
          Opacity(
            opacity: 0.55,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
              child: FadeInImageBox(
                url: app.icon,
                radius: 0,
                fallback: const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.app});

  final AppItem app;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppElevation.overlay,
      ),
      child: FadeInImageBox(
        url: app.icon,
        width: 76,
        height: 76,
        radius: AppRadii.card,
        fallback: _IconFallback(name: app.name),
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
    return Container(
      alignment: Alignment.center,
      color: scheme.surfaceContainerHigh,
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
        style: prism.AppTextStyle.title2
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

class _PackItemRow extends StatelessWidget {
  const _PackItemRow({required this.item});

  final PackItem item;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.version.isNotEmpty) 'v${item.version}',
      if (item.downloadCount > 0) '${item.downloadCount} 次下载',
    ].join(' · ');
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () =>
          prism.BaseNavigator.push(context, AppDetailPage(appId: item.id)),
      child: ContentListRow(
        leading: SizedBox.square(
          dimension: 44,
          child: FadeInImageBox(url: item.icon, radius: AppRadii.small),
        ),
        title: item.name,
        subtitle: meta.isEmpty ? null : meta,
        badge: '子项',
      ),
    );
  }
}

/// 一条网盘链接：点整行走 link_click → 内置浏览器；右侧复制提取码。
class _PanLinkCard extends ConsumerStatefulWidget {
  const _PanLinkCard({required this.link, required this.appName});

  final PanLink link;
  final String appName;

  @override
  ConsumerState<_PanLinkCard> createState() => _PanLinkCardState();
}

class _PanLinkCardState extends ConsumerState<_PanLinkCard> {
  bool _busy = false;
  bool _copied = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final target = await ref
          .read(fenglingApiProvider)
          .linkClick(widget.link.id);
      if (!mounted) return;
      final url = target.url.isNotEmpty ? target.url : widget.link.url;
      if (isApkLink(url)) {
        await _downloadApk(url);
        return;
      }
      // UC 网盘分享页会强推 uclink://，没装就先引导下载，别让用户点进去只看到一张空页。
      final guide = installGuideForPanType(widget.link.panType);
      if (guide != null && !await _installed(guide)) {
        if (!mounted) return;
        await _guideInstall(guide);
        return;
      }
      await prism.BaseNavigator.push(
        context,
        WebPage(
          url: url,
          password: target.password.isNotEmpty
              ? target.password
              : widget.link.password,
          title: panDisplayName(widget.link.panType, widget.link.label),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '打不开链接', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _installed(ExternalAppInstall guide) async {
    try {
      return await ref
          .read(downloadPlatformProvider)
          .isInstalled(guide.packages);
    } catch (_) {
      // 查不到就当装了：宁可交给系统报「没有应用」，也不要误弹下载引导。
      return true;
    }
  }

  /// 没装 UC：主按钮把官方安装包丢进下载中心，次按钮用系统浏览器打开网盘页。
  Future<void> _guideInstall(ExternalAppInstall guide) async {
    final choice = await missingAppDialog(context, guide);
    if (!mounted) return;
    if (choice == 2) {
      try {
        await ref
            .read(downloadControllerProvider)
            .enqueue(
              url: guide.apkUrl,
              fileName: guide.fileName,
              mimeType: 'application/vnd.android.package-archive',
              title: guide.title,
            );
        if (!mounted) return;
        await prism.BaseNavigator.push(context, const DownloadCenterPage());
      } catch (error) {
        if (!mounted) return;
        await showMessage(context, title: '下载失败', message: messageOf(error));
      }
    } else if (choice == 1) {
      final uri = Uri.tryParse(widget.link.url);
      if (uri == null) return;
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        // 没有浏览器就算了，取消即可。
      }
    }
  }

  /// APK 直链进下载中心；确认一次，避免点一下链接就偷偷开始下载。
  Future<void> _downloadApk(String url) async {
    final ok = await confirmDialog(
      context,
      title: '下载安装包？',
      message: '这个链接是 APK 直链，将加入下载中心。\n\n$url',
      confirmLabel: '下载',
    );
    if (!ok || !mounted) return;
    try {
      final name = apkFileNameFromUrl(url, fallback: '${widget.appName}.apk');
      await ref
          .read(downloadControllerProvider)
          .enqueue(
            url: url,
            fileName: name,
            mimeType: 'application/vnd.android.package-archive',
            title: widget.appName,
          );
      if (!mounted) return;
      await showMessage(
        context,
        title: '已加入下载中心',
        message: '安装包在后台下载，完成后在下载中心点「安装」。',
      );
      if (!mounted) return;
      await prism.BaseNavigator.push(context, const DownloadCenterPage());
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.link.password));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final link = widget.link;
    final name = panDisplayName(link.panType, link.label);
    final accent = panAccent(scheme, link.panType);
    final password = link.password.trim();
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: _busy ? null : _open,
      child: ContentListRow(
        leading: _PanTypeIcon(panType: link.panType, accent: accent),
        title: name,
        subtitle: password.isEmpty ? '点击打开网盘链接' : '提取码 $password',
        trailing: _busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: Center(child: prism.ActivityIndicator(size: 18)),
              )
            : password.isEmpty
            ? null
            : prism.TonalButton(
                label: _copied ? '已复制' : '复制',
                size: prism.TonalButtonSize.compact,
                glyph: Glyphs.copy,
                onPressed: _copy,
              ),
      ),
    );
  }
}

/// 网盘图标：没有品牌图资源，用 pan_type 的类型字 + 品牌色块。
class _PanTypeIcon extends StatelessWidget {
  const _PanTypeIcon({required this.panType, required this.accent});

  final String panType;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
      child: Text(
        panBadge(panType),
        style: prism.AppTextStyle.caption1
            .of(context, emphasized: true)
            .copyWith(color: accent),
      ),
    );
  }
}

Future<void> _reportHarm(
  BuildContext context, {
  required int appId,
  required String appName,
}) async {
  final content = await prism.showFloatingDialog<String>(
    context: context,
    child: const _HarmReportDialog(),
  );
  if (content == null || !context.mounted) return;
  if (content.isEmpty) {
    await showMessage(context, title: '还没写内容', message: '写一句哪里被和谐了再提交。');
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await container
        .read(fenglingApiProvider)
        .harmReport(content: content, appId: appId, appName: appName);
    if (!context.mounted) return;
    await showMessage(context, title: '已提交', message: '谢谢反馈，管理员会尽快处理。');
  } catch (error) {
    if (!context.mounted) return;
    await showMessage(context, title: '提交失败', message: messageOf(error));
  }
}

class _HarmReportDialog extends StatefulWidget {
  const _HarmReportDialog();

  @override
  State<_HarmReportDialog> createState() => _HarmReportDialogState();
}

class _HarmReportDialogState extends State<_HarmReportDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return prism.AlertDialog(
      title: '反馈和谐',
      hasFields: true,
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        prism.TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('提交'),
        ),
      ],
      child: prism.TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        maxLength: 500,
        decoration: const prism.InputDecoration(hintText: '哪里被和谐了？比如链接失效、内容不符'),
      ),
    );
  }
}
