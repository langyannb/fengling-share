import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/catalog.dart';
import '../browse/paging.dart';
import '../browse/search_history.dart';
import '../design/components/app_dock.dart';
import '../browse/widgets/app_card.dart' show StoreAppRow;
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart' as design;
import '../design/components/scroll_glass.dart';
import '../design/motion/cross_fade_async.dart';
import '../design/motion/fade_in_image_box.dart';
import '../design/motion/stagger_list.dart';
import '../models/app_item.dart';
import '../models/category.dart';
import '../realtime/realtime_providers.dart' show sharedPreferencesProvider;
import '../theme/tokens.dart';
import 'detail_page.dart';
import 'page_bar.dart';

/// 分类 / 搜索（商店式）：
/// 顶级分类网格 → 该分类的标题 + 子分类胶囊 + 软件列表；关键词走后端 `apps?keyword=`。
///
/// 两级分类共用同一个 [ScrollController]，切换只有标题区换内容、列表走
/// [CrossFadeAsync]，不重建整页。搜索历史存在本机（最近 10 条，可清空）；
/// 服务端没有热门搜索接口，所以不做热词。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => ExplorePageState();
}

class ExplorePageState extends ConsumerState<ExplorePage> {
  static const _pageSize = 20;

  /// Hero 来源维度，避免和首页同时挂着的同名 tag 撞车。
  static const _heroScope = 'explore';

  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;

  late final SearchHistory _historyStore;
  List<String> _history = const [];
  bool _searchFocused = false;

  String _keyword = '';
  int _top = 0;
  int _child = 0;
  int _shown = _pageSize;

  bool get _searching => _keyword.isNotEmpty;

  /// 实际查询用 child 优先：选了子分类就只查子分类，否则查父分类（后端自动含子分类）。
  /// 搜索是全局的，不受当前分类限制。
  int get _categoryId => categoryQueryId(_top, _child);

  AppsQuery get _query => AppsQuery(
    categoryId: _searching ? 0 : _categoryId,
    keyword: _keyword,
  );

  @override
  void initState() {
    super.initState();
    _historyStore = SearchHistory(ref.read(sharedPreferencesProvider));
    _history = _historyStore.load();
    _focus.addListener(_handleFocus);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_handleFocus);
    _focus.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _handleFocus() {
    if (_focus.hasFocus == _searchFocused) return;
    setState(() => _searchFocused = _focus.hasFocus);
  }

  /// 外壳的返回键先问这里：搜索框还活着时只收键盘、失焦，不要退出 App。
  bool get searchFocused => _focus.hasFocus;

  void clearSearchFocus() => _focus.unfocus();

  /// 二级列表（某个顶级分类 / 搜索结果之外的分支）还有上一级：外壳的返回键
  /// 先退回顶级分类网格，而不是退出 App。
  bool get hasCategoryLevel => _top != 0;

  void backToTopCategories() => _selectTop(0);

  /// 首页的分类卡/搜索入口跳过来时用：只传顶级分类（0 = 全部分类），清掉子分类、搜索与页数。
  void selectCategory(int id) {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _top = id;
      _child = 0;
      _keyword = '';
      _shown = _pageSize;
    });
    _scrollToTop();
  }

  Future<void> _refresh() async {
    ref.invalidate(categoriesProvider);
    ref.invalidate(appsProvider(_query));
    try {
      await ref.read(categoriesProvider.future);
      await ref.read(appsProvider(_query).future);
    } catch (_) {
      // 错误由各自的错误态呈现，这里只负责让下拉手势收回去。
    }
  }

  void _updateKeyword(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _keyword = value.trim();
        _shown = _pageSize;
      });
    });
  }

  void _submit() {
    _debounce?.cancel();
    final term = _search.text.trim();
    setState(() {
      _keyword = term;
      _shown = _pageSize;
    });
    if (term.isNotEmpty) _remember(term);
    // 搜索栏按下「搜索」就收键盘：结果在下面，键盘挡着只剩两行。
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 点历史/建议词：直接按这个词搜，并把它提到历史最前。
  void _applySearch(String term) {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _search.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    setState(() {
      _keyword = trimmed;
      _shown = _pageSize;
    });
    _remember(trimmed);
    _focus.unfocus();
    _scrollToTop();
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _keyword = '';
      _shown = _pageSize;
    });
  }

  Future<void> _remember(String term) async {
    final next = await _historyStore.add(term);
    if (!mounted) return;
    setState(() => _history = next);
  }

  Future<void> _clearHistory() async {
    await _historyStore.clear();
    if (!mounted) return;
    setState(() => _history = const []);
  }

  void _selectTop(int id) {
    setState(() {
      _top = id;
      _child = 0;
      _shown = _pageSize;
    });
    _scrollToTop();
  }

  void _selectChild(int id) {
    setState(() {
      _child = id;
      _shown = _pageSize;
    });
  }

  /// 层级切换后回到顶部：新页面的标题/胶囊在最上面，停在旧偏移会看不到它们。
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: AppMotion.enter, curve: AppMotion.fade);
  }

  void _openApp(int id) => prism.BaseNavigator.push(
    context,
    AppDetailPage(appId: id, heroScope: _heroScope),
  );

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    final apps = ref.watch(appsProvider(_query));
    return PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xs,
            ),
            child: prism.SearchField(
              controller: _search,
              focusNode: _focus,
              hintText: '搜索软件',
              onChanged: _updateKeyword,
              onSubmitted: _submit,
            ),
          ),
          Expanded(
            child: ScrollGlassWatcher(
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  CupertinoSliverRefreshControl(onRefresh: _refresh),
                  SliverToBoxAdapter(child: _historyArea()),
                  SliverToBoxAdapter(
                    child: _levelArea(categories, apps),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyArea() {
    if (!_searchFocused || _searching || _history.isEmpty) {
      return const SizedBox.shrink();
    }
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '最近搜索',
                  style: prism.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              prism.TextButton(
                onPressed: _clearHistory,
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final term in _history)
                prism.Chip(
                  label: term,
                  onPressed: () => _applySearch(term),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ),
    );
  }

  Widget _levelArea(
    AsyncValue<List<Category>> categories,
    AsyncValue<List<AppItem>> apps,
  ) {
    final Widget content;
    if (_searching) {
      content = _results(apps, categories);
    } else {
      final all = categories.asData?.value ?? const <Category>[];
      final tops = topCategories(all);
      final header = _top == 0
          ? _categoryGrid(categories, tops, apps.asData?.value)
          : _categoryHeader(
              all,
              // 选了子分类时列表长度是子分类的，不能当父分类的数量显示。
              _child == 0 ? apps.asData?.value.length : null,
            );
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          // 顶级分类页只放网格：软件列表在选定分类之后出现，不把两件事叠在一屏。
          if (_top > 0) _results(apps, categories),
        ],
      );
    }
    // 层级/搜索切换：旧内容立刻让位，新内容淡入 + 2% 上浮；两个高矮悬殊的块
    // 不叠在一起，滚动位置也就不会先被旧内容撑住再缩回去。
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
        key: ValueKey(_searching ? 'search' : 'level-$_top'),
        child: content,
      ),
    );
  }

  Widget _categoryGrid(
    AsyncValue<List<Category>> categories,
    List<Category> tops,
    List<AppItem>? allApps,
  ) {
    return categories.when(
      loading: () => const _GridSkeleton(),
      error: (error, _) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.md,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '分类加载失败：${messageOf(error)}',
                style: prism.AppTextStyle.caption1.of(context).copyWith(
                  color: prism.Theme.of(context).colorScheme.error,
                ),
              ),
            ),
            prism.TonalButton(
              label: '重试',
              size: prism.TonalButtonSize.compact,
              onPressed: () => ref.invalidate(categoriesProvider),
            ),
          ],
        ),
      ),
      data: (all) {
        final counts = categoryAppCounts(allApps ?? const [], all);
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            0,
            AppSpacing.page,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle('全部分类', trailing: '${tops.length} 个'),
              GridView.builder(
                shrinkWrap: true,
                // 不挂 PrimaryScrollController，也不吃页面的 MediaQuery padding：
                // 之前默认 primary=true，把 body 的 bar 高度当内边距，标题下多出一大块空白。
                primary: false,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: AppSpacing.card,
                  crossAxisSpacing: AppSpacing.card,
                  mainAxisExtent: 76,
                ),
                itemCount: tops.length,
                itemBuilder: (context, index) {
                  final category = tops[index];
                  return _CategoryCard(
                    category: category,
                    count: counts[category.id],
                    onTap: () => _selectTop(category.id),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _categoryHeader(List<Category> all, int? appCount) {
    final top = _findCategory(all, _top);
    final children = childrenOf(all, _top);
    final scheme = prism.Theme.of(context).colorScheme;
    final tint = categoryColor(top?.color ?? '', scheme.primary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: prism.TonalButton(
              label: '全部分类',
              glyph: Glyphs.chevronBack,
              size: prism.TonalButtonSize.compact,
              onPressed: () => _selectTop(0),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: FadeInImageBox(
                  url: top?.icon ?? '',
                  radius: AppRadii.small,
                  fallback: Center(
                    child: Text(
                      (top?.name ?? '').isEmpty
                          ? '?'
                          : String.fromCharCode(top!.name.runes.first),
                      style: prism.AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(color: tint),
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
                      top?.name ?? '分类',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.title2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                    if (appCount != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$appCount 个软件',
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
          if (children.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _chipRow([
              prism.Chip(
                label: '全部',
                selected: _child == 0,
                onPressed: () => _selectChild(0),
              ),
              for (final category in children)
                prism.Chip(
                  label: category.name,
                  selected: _child == category.id,
                  onPressed: () => _selectChild(category.id),
                ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _chipRow(List<Widget> chips) {
    // 横向到头时右缘别硬切：最后 20dp 渐隐，滑到底不出现齐刷刷的断口。
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
        stops: [0, 1 - 20 / rect.width, 1],
      ).createShader(rect),
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
          itemBuilder: (_, index) => chips[index],
        ),
      ),
    );
  }

  Widget _results(
    AsyncValue<List<AppItem>> apps,
    AsyncValue<List<Category>> categories,
  ) {
    return CrossFadeAsync<List<AppItem>>(
      value: apps,
      loading: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.xs,
          AppSpacing.page,
          AppDock.insetOf(context),
        ),
        child: const BrowseSkeleton(rows: 6),
      ),
      onRetry: () => ref.invalidate(appsProvider(_query)),
      error: (error, retry) => Padding(
        padding: EdgeInsets.only(bottom: AppDock.insetOf(context)),
        child: SizedBox(
          height: 320,
          child: BrowseErrorView(
            message: messageOf(error),
            onRetry: retry ?? () => ref.invalidate(appsProvider(_query)),
          ),
        ),
      ),
      data: (all) {
        if (all.isEmpty) {
          return _emptyResults(categories.asData?.value ?? const []);
        }
        final shown = revealedPage(all, _shown);
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.xs,
            AppSpacing.page,
            120,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_searching)
                SectionTitle(
                  '「$_keyword」的结果',
                  trailing: '${all.length} 个',
                ),
              StaggerList(
                children: [
                  for (final item in shown)
                    StoreAppRow(
                      item: item,
                      heroScope: _heroScope,
                      onPressed: () => _openApp(item.id),
                    ),
                ],
              ),
              if (shown.length < all.length)
                Center(
                  child: prism.TonalButton(
                    label: '加载更多 · 还有 ${all.length - shown.length} 个',
                    onPressed: () => setState(
                      () => _shown = nextRevealCount(
                        all.length,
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
                      color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _emptyResults(List<Category> categories) {
    if (_searching) {
      final suggestions = searchSuggestions(categories, _keyword);
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.xxl,
          AppSpacing.page,
          120,
        ),
        child: Column(
          children: [
            // NullStatus 自带纵向滚动视图，必须给高度，否则在无界 sliver 里报错。
            SizedBox(
              height: 300,
              child: prism.NullStatus(
                label: '没有找到「$_keyword」',
                description: '换个关键词试试，或者清空搜索看全部软件。',
                illustration: prism.Illustration.search,
              ),
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                '按分类找找',
                style: prism.AppTextStyle.caption1.of(context).copyWith(
                  color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final term in suggestions)
                    prism.Chip(
                      label: term,
                      onPressed: () => _applySearch(term),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            prism.TonalButton(label: '清空搜索', onPressed: _clearSearch),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: AppDock.insetOf(context)),
      child: const SizedBox(
        height: 300,
        child: BrowseEmptyView(
          label: '这个分类还没有软件',
          description: '换个分类看看，或者回首页逛逛。',
        ),
      ),
    );
  }

  Category? _findCategory(List<Category> all, int id) {
    for (final category in all) {
      if (category.id == id) return category;
    }
    return null;
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.count,
    required this.onTap,
  });

  final Category category;

  /// 全量列表算出来的软件数；列表还没回来时是 null，不显示 0。
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final tint = categoryColor(category.color, scheme.primary);
    return design.AppCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(AppSpacing.xs),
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
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  count == null ? '　' : '$count 个软件',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption2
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

/// 分类网格的骨架：两列、与真实卡片同高，数据回来时不跳。
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          prism.SkeletonText(
            width: 80,
            style: prism.AppTextStyle.headline.of(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (var row = 0; row < 4; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.card),
              child: Row(
                spacing: AppSpacing.card,
                children: const [
                  Expanded(child: prism.SkeletonPill(width: 156, height: 76)),
                  Expanded(child: prism.SkeletonPill(width: 156, height: 76)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
