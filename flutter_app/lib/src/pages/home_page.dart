import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart' hide Banner;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../core/tapdbg.dart';
import '../browse/catalog.dart';
import '../browse/paging.dart';
import '../browse/widgets/app_card.dart' show StoreAppRow, StoreAppTile;
import '../design/components/app_dock.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart' as design;
import '../design/components/scroll_glass.dart';
import '../design/components/states.dart';
import '../design/motion/cross_fade_async.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../models/app_item.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../theme/tokens.dart';
import 'detail_page.dart';
import 'page_bar.dart';
import 'web_page.dart';

/// 首页（商店式）：标题区 + 搜索入口 + 轮播 + 分类快捷入口 + 精选横排 + 全部软件。
///
/// banners/categories/apps 的 data 都是顶层数组；任一失败整页进错误态。
/// 分组只用真实字段：精选取 `is_featured`，新标取 `is_new`；接口没有热度，
/// 所以不做「热门」。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, required this.onOpenCategory});

  /// 点分类胶囊或搜索入口：切到「分类」tab 并带上顶级分类（0 = 全部）。
  final ValueChanged<int> onOpenCategory;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const _pageSize = 20;

  /// Hero tag 的列表维度：首页与分类页在 IndexedStack 里同时存在，
  /// 同一个 app 必须区分来源，否则 HeroController 会撞 tag。
  static const _heroScope = 'home';

  /// 精选栏来源的 Hero 维度：和主列表同时存在，tag 不能撞。
  static const _featuredHeroScope = 'home-featured';

  int _shown = _pageSize;

  Future<void> _refresh() async {
    ref.invalidate(homeFeedProvider);
    try {
      await ref.read(homeFeedProvider.future);
    } catch (_) {
      // 错误由页面的错误态呈现，这里只负责让下拉手势收回去。
    }
    if (mounted) setState(() => _shown = _pageSize);
  }

  void _openApp(int id) {
    tapdbg('NAV _openApp id=$id');
    prism.BaseNavigator.push(
      context,
      AppDetailPage(appId: id, heroScope: _heroScope),
    );
  }

  void _openFeaturedApp(int id) => prism.BaseNavigator.push(
    context,
    AppDetailPage(appId: id, heroScope: _featuredHeroScope),
  );

  void _openUrl(String url) {
    if (url.isEmpty) return;
    prism.BaseNavigator.push(context, WebPage(url: url));
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(homeFeedProvider);
    return PageBody(
      child: CrossFadeAsync<HomeFeed>(
        value: feed,
        loading: const _HomeSkeleton(),
        onRetry: () => ref.invalidate(homeFeedProvider),
        error: (error, retry) =>
            ErrorState(message: messageOf(error), onRetry: retry),
        data: _content,
      ),
    );
  }

  Widget _content(HomeFeed feed) {
    final apps = revealedPage(feed.apps, _shown);
    final hasMore = apps.length < feed.apps.length;
    final categories = topCategories(feed.categories);
    final featured = featuredApps(feed.apps);
    return ScrollGlassWatcher(
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: _refresh),
          SliverList.list(
            children: [
              const SizedBox(height: AppSpacing.xs),
              _Masthead(
                appCount: feed.apps.length,
                categoryCount: categories.length,
              ),
              const SizedBox(height: AppSpacing.md),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: _SearchEntry(
                  onTap: () => widget.onOpenCategory(0),
                ),
              ),
              if (feed.banners.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                _BannerCarousel(
                  banners: feed.banners,
                  onOpenApp: _openApp,
                  onOpenUrl: _openUrl,
                ),
              ],
              if (categories.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.section),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: SectionTitle('分类', trailing: '${categories.length} 个'),
                ),
                _CategoryRail(
                  categories: categories,
                  onSelected: widget.onOpenCategory,
                ),
              ],
              if (featured.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.section),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: SectionTitle('精选', trailing: '${featured.length} 个'),
                ),
                _FeaturedRail(
                  items: featured,
                  onOpen: _openFeaturedApp,
                  heroScope: _featuredHeroScope,
                ),
              ],
              const SizedBox(height: AppSpacing.section),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: SectionTitle('全部软件', trailing: '${feed.apps.length} 个'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: apps.isEmpty
                    ? const SizedBox(
                        height: 260,
                        child: EmptyState(
                          label: '还没有软件',
                          description: '管理员上架后会出现在这里，下拉可以刷新。',
                        ),
                      )
                    : Column(
                        children: [
                          StaggerList(
                            children: [
                              for (final item in apps)
                                StoreAppRow(
                                  item: item,
                                  heroScope: _heroScope,
                                  onPressed: () => _openApp(item.id),
                                ),
                            ],
                          ),
                          if (hasMore)
                            Center(
                              child: prism.TonalButton(
                                label:
                                    '加载更多 · 还有 ${feed.apps.length - apps.length} 个',
                                onPressed: () => setState(
                                  () => _shown = nextRevealCount(
                                    feed.apps.length,
                                    _shown,
                                    pageSize: _pageSize,
                                  ),
                                ),
                              ),
                            )
                          else
                            Center(
                              child: Text(
                                '已经到底了',
                                style: prism.AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color: prism.Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ),
                          SizedBox(height: AppDock.insetOf(context)),
                        ],
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 标题区：品牌图标 + 应用名 + 一行真实统计。上面的栏标题是外壳给的导航标题，
/// 这里承担商店首页的「主视觉 + 副标题」，不再只是一个孤零零的大字。
class _Masthead extends StatelessWidget {
  const _Masthead({required this.appCount, required this.categoryCount});

  final int appCount;
  final int categoryCount;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final subtitle = appCount == 0
        ? '发现好用的软件'
        : '已收录 $appCount 个软件 · $categoryCount 个分类';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.sm + 2),
            child: Image.asset(
              'assets/app_icon.webp',
              width: 42,
              height: 42,
              errorBuilder: (context, _, _) => Container(
                width: 42,
                height: 42,
                color: scheme.primaryContainer,
                alignment: Alignment.center,
                child: Text(
                  '风',
                  style: prism.AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onPrimaryContainer),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '风铃分享',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 搜索入口：点击切到「分类」tab（搜索栏在那里），不在首页重复一套搜索逻辑。
class _SearchEntry extends StatelessWidget {
  const _SearchEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return design.AppCard(
      padding: EdgeInsets.zero,
      radius: AppRadii.pill,
      glass: AppGlassLayer.flat,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            GlyphIcon(Glyphs.search, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                '搜索软件、分类',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首页骨架：与真实首屏同结构（标题区、搜索、轮播、分类卡、列表行），
/// 数据回来时版面不跳。
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final titleStyle = prism.AppTextStyle.headline.of(context);
    final rowStyle = prism.AppTextStyle.footnote.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        AppSpacing.lg,
      ),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        Row(
          children: [
            const prism.SkeletonPill(width: 42, height: 42),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  prism.SkeletonText(width: 96, style: titleStyle),
                  const SizedBox(height: AppSpacing.xs),
                  prism.SkeletonText(width: 170, style: rowStyle),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const prism.SkeletonPill(width: double.infinity, height: 44),
        const SizedBox(height: AppSpacing.lg),
        const prism.SkeletonPill(width: double.infinity, height: 190),
        const SizedBox(height: AppSpacing.section),
        prism.SkeletonText(width: 64, style: titleStyle),
        const SizedBox(height: AppSpacing.sm),
        Row(
          spacing: AppSpacing.xs,
          children: [
            for (var i = 0; i < 5; i++)
              const prism.SkeletonPill(width: 76, height: 84),
          ],
        ),
        const SizedBox(height: AppSpacing.section),
        prism.SkeletonText(width: 80, style: titleStyle),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.card),
            child: Row(
              children: [
                const prism.SkeletonPill(width: 58, height: 58),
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

/// 分类快捷入口：横向滑动的图标卡（13 个分类要能滑动且不挤）。
class _CategoryRail extends StatelessWidget {
  const _CategoryRail({required this.categories, required this.onSelected});

  final List<Category> categories;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return SizedBox(
      height: 56 + 32 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, index) {
          final category = categories[index];
          return _CategoryTile(
            category: category,
            onTap: () => onSelected(category.id),
          );
        },
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  final Category category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final tint = categoryColor(category.color, scheme.primary);
    return SizedBox(
      width: 76,
      child: Semantics(
        button: true,
        label: category.name,
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: FadeInImageBox(
                  url: category.icon,
                  radius: AppRadii.small,
                  fallback: Center(
                    child: Text(
                      category.name.isEmpty
                          ? '?'
                          : String.fromCharCode(category.name.runes.first),
                      style: prism.AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(color: tint),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Flexible(
                child: Text(
                  category.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 精选：`is_featured == 1` 的条目，横向卡片；点进去和列表里是同一批软件。
class _FeaturedRail extends StatelessWidget {
  const _FeaturedRail({
    required this.items,
    required this.onOpen,
    required this.heroScope,
  });

  final List<AppItem> items;
  final ValueChanged<int> onOpen;
  final String heroScope;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final item = items[index];
          return StoreAppTile(
            item: item,
            heroScope: heroScope,
            onPressed: () => onOpen(item.id),
          );
        },
      ),
    );
  }
}

/// 轮播：全宽卡片 + 圆角渐变遮罩 + 细长条指示器 + 自动播放
/// （被用户拖动 / 页面不在前台时暂停）。
class _BannerCarousel extends StatefulWidget {
  const _BannerCarousel({
    required this.banners,
    required this.onOpenApp,
    required this.onOpenUrl,
  });

  final List<Banner> banners;
  final ValueChanged<int> onOpenApp;
  final ValueChanged<String> onOpenUrl;

  @override
  State<_BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<_BannerCarousel>
    with WidgetsBindingObserver {
  static const _height = 190.0;
  static const _interval = Duration(seconds: 5);

  final _controller = PageController();
  Timer? _timer;
  int _index = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
    } else {
      _timer?.cancel();
    }
  }

  bool get _canAutoPlay => widget.banners.length > 1;

  void _schedule() {
    _timer?.cancel();
    if (!_canAutoPlay) return;
    _timer = Timer(_interval, _advance);
  }

  void _advance() {
    if (!mounted) return;
    if (_dragging) {
      _schedule();
      return;
    }
    // 详情页压在上面时不算「前台」，省得回来时轮播已经跑过好几张。
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _schedule();
      return;
    }
    if (!_controller.hasClients) {
      _schedule();
      return;
    }
    _controller.animateToPage(
      (_index + 1) % widget.banners.length,
      duration: AppMotion.enter,
      curve: AppMotion.fade,
    );
    _schedule();
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      _dragging = true;
      _timer?.cancel();
    } else if (notification is ScrollEndNotification) {
      _dragging = false;
      _schedule();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: SizedBox(
        height: _height,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleScroll,
          child: Stack(
            children: [
              Positioned.fill(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: widget.banners.length,
                  onPageChanged: (index) => setState(() => _index = index),
                  itemBuilder: (context, index) {
                    final banner = widget.banners[index];
                    return _BannerCard(
                      banner: banner,
                      onTap: () {
                        final appId = banner.appId;
                        if (appId != null) {
                          widget.onOpenApp(appId);
                        } else if (banner.url.isNotEmpty) {
                          widget.onOpenUrl(banner.url);
                        }
                      },
                    );
                  },
                ),
              ),
              // 指示器压在卡片上，不跟着页面滑：滑动时只有当前条在伸长。
              Positioned(
                right: AppSpacing.md,
                bottom: AppSpacing.sm,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < widget.banners.length; i++)
                        AnimatedContainer(
                          duration: AppMotion.exit,
                          curve: AppMotion.fade,
                          width: i == _index ? 18 : 6,
                          height: 3,
                          margin: const EdgeInsets.only(left: AppSpacing.xxs),
                          decoration: BoxDecoration(
                            color: i == _index
                                ? const Color(0xFFFFFFFF)
                                : const Color(0x66FFFFFF),
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner, required this.onTap});

  final Banner banner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = banner.title.isNotEmpty ? banner.title : banner.appName ?? '';
    final subtitle = banner.appName ?? '';
    return design.AppCard(
      glass: AppGlassLayer.flat,
      padding: EdgeInsets.zero,
      radius: AppRadii.card,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FadeInImageBox(url: banner.image, radius: AppRadii.card),
            // 圆角渐变遮罩：底部压暗让标题可读，顶部留一点也让状态栏区域稳。
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0x33000000),
                    const Color(0x00000000),
                    const Color(0x00000000),
                    const Color(0xB3000000),
                  ],
                  stops: const [0, 0.22, 0.55, 1],
                ),
              ),
            ),
            if (title.isNotEmpty)
              Positioned(
                left: AppSpacing.md,
                right: AppSpacing.sm + 60,
                bottom: AppSpacing.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: const Color(0xFFFFFFFF)),
                    ),
                    if (subtitle.isNotEmpty && subtitle != title) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: const Color(0xCCFFFFFF)),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
