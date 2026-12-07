import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart' hide Banner;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/components/app_dock.dart';
import '../browse/browse_providers.dart';
import '../browse/paging.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/content_list_row.dart';
import '../design/components/scroll_glass.dart';
import '../design/components/skeleton_group.dart';
import '../design/components/states.dart';
import '../design/motion/app_hero.dart';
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

/// 首页：轮播（banners）+ 分类横排（categories）+ 软件列表（apps，客户端分页）。
/// banners/categories/apps 的 data 都是顶层数组；任一失败整页进错误态。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, required this.onOpenCategory});

  /// 点分类横排：切到「分类」tab 并带上这个顶级分类。
  final ValueChanged<int> onOpenCategory;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const _pageSize = 20;

  /// Hero tag 的列表维度：首页与分类页在 IndexedStack 里同时存在，
  /// 同一个 app 必须区分来源，否则 HeroController 会撞 tag。
  static const _heroScope = 'home';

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

  void _openApp(int id) => prism.BaseNavigator.push(
    context,
    AppDetailPage(appId: id, heroScope: _heroScope),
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
        loading: const SkeletonGroup(bannerHeight: 176, rows: 4, chips: true),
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
    return ScrollGlassWatcher(
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: _refresh),
          SliverList.list(
            children: [
              const SizedBox(height: AppSpacing.sm),
              if (feed.banners.isNotEmpty) ...[
                _BannerCarousel(
                  banners: feed.banners,
                  onOpenApp: _openApp,
                  onOpenUrl: _openUrl,
                ),
                const SizedBox(height: AppSpacing.section),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (categories.isNotEmpty) ...[
                      SectionTitle('分类', trailing: '${categories.length} 个'),
                      _CategoryStrip(
                        categories: categories,
                        onSelected: widget.onOpenCategory,
                      ),
                      const SizedBox(height: AppSpacing.section),
                    ],
                    SectionTitle('软件', trailing: '${feed.apps.length} 个'),
                    if (apps.isEmpty)
                      const SizedBox(
                        height: 260,
                        child: EmptyState(
                          label: '还没有软件',
                          description: '管理员上架后会出现在这里，下拉可以刷新。',
                        ),
                      )
                    else ...[
                      StaggerList(
                        children: [
                          for (final item in apps)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.card,
                              ),
                              child: _AppRow(
                                item: item,
                                onTap: () => _openApp(item.id),
                              ),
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

/// 首页的一条软件：AppCard + ContentListRow，图标走 Hero 到详情头图。
class _AppRow extends StatelessWidget {
  const _AppRow({required this.item, required this.onTap});

  final AppItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.version.isNotEmpty) 'v${item.version}',
      if (item.downloadCount > 0) '${item.downloadCount} 次下载',
      if ((item.categoryName ?? '').isNotEmpty) item.categoryName!,
    ].join(' · ');
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: ContentListRow(
        leading: AppHero(
          scope: _HomePageState._heroScope,
          appId: item.id,
          child: SizedBox.square(
            dimension: 48,
            child: FadeInImageBox(
              url: item.icon,
              radius: AppRadii.small,
              fallback: _IconFallback(name: item.name),
            ),
          ),
        ),
        title: item.name,
        subtitle: meta.isEmpty ? null : meta,
        badge: item.isNew == 1 ? '新' : null,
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
        style: prism.AppTextStyle.headline
            .of(context, emphasized: true)
            .copyWith(color: scheme.primary),
      ),
    );
  }
}

/// 轮播：全宽卡片 + 指示点 + 自动播放（被用户拖动/页面不在前台时暂停）。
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
  static const _height = 176.0;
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
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: Column(
        children: [
          SizedBox(
            height: _height,
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleScroll,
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
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.banners.length; i++)
                AnimatedContainer(
                  duration: AppMotion.exit,
                  curve: AppMotion.fade,
                  width: i == _index ? 16 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: i == _index
                        ? scheme.primary
                        : scheme.onSurfaceVariant.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
            ],
          ),
        ],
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
    return AppCard(
      glass: AppGlassLayer.flat,
      padding: EdgeInsets.zero,
      radius: AppRadii.card,
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FadeInImageBox(url: banner.image, radius: AppRadii.card),
          if (title.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadii.card),
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xB3000000)],
                    ),
                  ),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: const Color(0xFFFFFFFF)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({required this.categories, required this.onSelected});

  final List<Category> categories;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, index) {
          final category = categories[index];
          return prism.Chip(
            label: category.name,
            onPressed: () => onSelected(category.id),
          );
        },
      ),
    );
  }
}
