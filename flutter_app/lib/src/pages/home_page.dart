import 'package:flutter/cupertino.dart'
    show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/paging.dart';
import '../browse/widgets/app_card.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/remote_image.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../pages/detail_page.dart';
import '../pages/web_page.dart';
import '../theme/tokens.dart';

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
        AppDetailPage(appId: id),
      );

  void _openUrl(String url) {
    if (url.isEmpty) return;
    prism.BaseNavigator.push(context, WebPage(url: url));
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(homeFeedProvider);
    final body = feed.when(
      loading: () => const _HomeSkeleton(),
      error: (error, _) => BrowseErrorView(
        message: messageOf(error),
        onRetry: () => ref.invalidate(homeFeedProvider),
      ),
      data: _content,
    );
    // PrismScaffold 把 bar 的高度写进 body 的 MediaQuery top padding，
    // 滚动视图自己不消费它，这里显式让开。
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: body,
    );
  }

  Widget _content(HomeFeed feed) {
    final apps = revealedPage(feed.apps, _shown);
    final hasMore = apps.length < feed.apps.length;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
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
              const SizedBox(height: AppSpacing.lg),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (feed.categories.isNotEmpty) ...[
                    SectionTitle(
                      '分类',
                      trailing: '${topCategories(feed.categories).length} 个',
                    ),
                    _CategoryStrip(
                      categories: topCategories(feed.categories),
                      onSelected: widget.onOpenCategory,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  SectionTitle('软件', trailing: '${feed.apps.length} 个'),
                  if (apps.isEmpty)
                    const SizedBox(
                      height: 260,
                      child: BrowseEmptyView(
                        label: '还没有软件',
                        description: '管理员上架后会出现在这里，下拉可以刷新。',
                      ),
                    )
                  else ...[
                    for (final item in apps)
                      AppCard(item: item, onPressed: () => _openApp(item.id)),
                    if (hasMore)
                      Center(
                        child: prism.TonalButton(
                          label: '加载更多 · 还有 ${feed.apps.length - apps.length} 个',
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
                          style: prism.AppTextStyle.caption1.of(context).copyWith(
                                color: prism.Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 96),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        AppSpacing.lg,
      ),
      children: const [
        prism.SkeletonPill(width: double.infinity, height: 168),
        SizedBox(height: AppSpacing.lg),
        prism.SkeletonText(width: 80),
        SizedBox(height: AppSpacing.sm),
        BrowseSkeleton(rows: 4),
      ],
    );
  }
}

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

class _BannerCarouselState extends State<_BannerCarousel> {
  static const _height = 168.0;
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Column(
      children: [
        SizedBox(
          height: _height,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.banners.length,
            onPageChanged: (index) => setState(() => _index = index),
            itemBuilder: (context, index) {
              final banner = widget.banners[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: _BannerCard(
                  banner: banner,
                  onTap: () {
                    final appId = banner.appId;
                    if (appId != null) {
                      widget.onOpenApp(appId);
                    } else if (banner.url.isNotEmpty) {
                      widget.onOpenUrl(banner.url);
                    }
                  },
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.banners.length; i++)
              Container(
                width: i == _index ? 16 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: i == _index
                      ? scheme.primary
                      : scheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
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
    return prism.Card(
      padding: EdgeInsets.zero,
      radius: AppRadii.lg,
      onPressed: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RemoteImage(url: banner.image, radius: AppRadii.lg),
          if (title.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadii.lg),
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
