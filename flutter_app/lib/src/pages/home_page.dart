import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart' hide Banner;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/paging.dart';
import '../browse/widgets/app_card.dart' show StoreAppRow;
import '../browse/widgets/browse_states.dart' show SectionTitle;
import '../browse/widgets/dialogs.dart' show messageOf;
import '../design/components/app_card.dart' as design;
import '../design/components/app_dock.dart';
import '../design/components/states.dart';
import '../design/motion/cross_fade_async.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/app_item.dart';
import '../models/banner.dart';
import '../nav/detail_route.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';
import 'search_page.dart';
import 'web_page.dart';

/// 首页（商店式）：分段 tab（全部 / 精选 / 新游）+ 搜索入口 + 轮播 + 列表。
///
/// 只留三块，每块做满：tab、banner、列表。分类不再在首页出现——底栏已经是
/// 「分类」，首页再摆一排图标既重复又占掉一屏最贵的位置；精选/新游也不单开
/// 横排栏，改成 tab 的另外两个视图（同一批数据按 `is_featured` / `is_new` 过滤）。
///
/// banners/categories/apps 的 data 都是顶层数组；任一失败整页进错误态。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

/// 首页分段：三个视图都是同一批 `apps` 的不同过滤，不做服务端分组。
enum _HomeTab {
  all('全部软件'),
  featured('精选'),
  fresh('新上架');

  const _HomeTab(this.sectionTitle);

  final String sectionTitle;
}

class _HomePageState extends ConsumerState<HomePage> {
  static const _pageSize = 20;

  /// Hero tag 的列表维度：首页与分类页在 IndexedStack 里同时存在，
  /// 同一个 app 必须区分来源，否则 HeroController 会撞 tag。
  static const _heroScope = 'home';

  _HomeTab _tab = _HomeTab.all;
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

  void _selectTab(_HomeTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _shown = _pageSize;
    });
  }

  void _openApp(int id) =>
      openAppDetail(context, appId: id, heroScope: _heroScope);

  void _openUrl(String url) {
    if (url.isEmpty) return;
    prism.BaseNavigator.push(context, WebPage(url: url));
  }

  void _openSearch() => Navigator.of(
    context,
  ).push<void>(prism.FadePageRoute<void>(builder: (_) => const SearchPage()));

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
    final listed = switch (_tab) {
      _HomeTab.all => feed.apps,
      _HomeTab.featured => [
        for (final item in feed.apps)
          if (item.isFeatured == 1) item,
      ],
      _HomeTab.fresh => [
        for (final item in feed.apps)
          if (item.isNew == 1) item,
      ],
    };
    final apps = revealedPage(listed, _shown);
    final hasMore = apps.length < listed.length;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _refresh),
        SliverList.list(
          children: [
            // 首屏内容直接出现，不做错峰入场。
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.xs),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: prism.SegmentedControl<_HomeTab>(
                    segments: const [
                      (_HomeTab.all, '全部'),
                      (_HomeTab.featured, '精选'),
                      (_HomeTab.fresh, '新游'),
                    ],
                    value: _tab,
                    onChanged: _selectTab,
                    size: prism.TonalButtonSize.section,
                    stretches: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                  ),
                  child: _SearchEntry(onTap: _openSearch),
                ),
                if (feed.banners.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _BannerCarousel(
                    banners: feed.banners,
                    onOpenApp: _openApp,
                    onOpenUrl: _openUrl,
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                _tabBody(listed, apps, hasMore),
                SizedBox(height: AppDock.insetOf(context) + AppSpacing.sm),
              ],
            ),
          ],
        ),
      ],
    );
  }

  /// tab 切换只换这一块：淡入 + 2% 上浮，旧内容立刻让位（不叠着撑高度）。
  Widget _tabBody(List<AppItem> listed, List<AppItem> apps, bool hasMore) {
    return AnimatedSwitcher(
      duration: AppMotion.enter,
      switchInCurve: AppMotion.fade,
      switchOutCurve: AppMotion.fade,
      layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(_tab),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: SectionTitle(
                _tab.sectionTitle,
                trailing: '${listed.length} 个',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: apps.isEmpty
                  // 空态在 260 的框里居中，框本身贴着内容流；不给底栏留出
                  // 高度，短屏上这段文字会落在玻璃底栏下面。
                  ? Padding(
                      padding: EdgeInsets.only(
                        bottom: AppDock.insetOf(context),
                      ),
                      child: SizedBox(
                        height: 260,
                        child: EmptyState(
                          label: _emptyLabel,
                          description: '管理员上架后会出现在这里，下拉可以刷新。',
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final item in apps)
                          StoreAppRow(
                            item: item,
                            heroScope: _heroScope,
                            onPressed: () => _openApp(item.id),
                          ),
                        if (hasMore)
                          Center(
                            child: prism.TonalButton(
                              label:
                                  '加载更多 · 还有 ${listed.length - apps.length} 个',
                              onPressed: () => setState(
                                () => _shown = nextRevealCount(
                                  listed.length,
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
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String get _emptyLabel => switch (_tab) {
    _HomeTab.all => '还没有软件',
    _HomeTab.featured => '还没有精选软件',
    _HomeTab.fresh => '还没有新上架',
  };
}

/// 搜索入口：进真正的搜索页（自己的输入框、历史、结果），不再借道「分类」tab。
class _SearchEntry extends StatelessWidget {
  const _SearchEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    // 真搜索页用的是 prism.SearchField（可编辑框）。首页这个只要一个「点开搜索页」
    // 的入口，就用同一套胶囊形状和面色画成卡片：AppShape.full 超椭圆 + raisedSurface
    // 面 + Card 自带的按压高亮，和真搜索框看起来一致。
    return prism.Card(
      onPressed: onTap,
      shape: prism.AppShape.full,
      fill: prism.SurfaceLevel.floatingOf(scheme).colorOf(scheme),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          GlyphIcon(Glyphs.search, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              '搜索软件',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: prism.AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// 首页骨架：与真实首屏同结构（分段 tab、搜索、轮播、列表行），数据回来不跳。
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final titleStyle = prism.AppTextStyle.headline.of(context);
    final rowStyle = prism.AppTextStyle.footnote.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xs,
        AppSpacing.page,
        AppSpacing.lg,
      ),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const prism.SkeletonPill(width: double.infinity, height: 36),
        const SizedBox(height: AppSpacing.md),
        const prism.SkeletonPill(width: double.infinity, height: 44),
        const SizedBox(height: AppSpacing.lg),
        const prism.SkeletonPill(width: double.infinity, height: 190),
        const SizedBox(height: AppSpacing.xl),
        prism.SkeletonText(width: 80, style: titleStyle),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < 5; i++)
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
