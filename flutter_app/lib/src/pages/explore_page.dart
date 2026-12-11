import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/catalog.dart';
import '../browse/paging.dart';
import '../browse/search_history.dart';
import '../design/components/app_dock.dart';
import '../browse/widgets/app_card.dart' show StoreAppGridCard;
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart' as design;
import '../design/components/prism_search.dart';
import '../design/motion/fade_in_image_box.dart';
import '../models/app_item.dart';
import '../models/category.dart';
import '../realtime/realtime_providers.dart' show sharedPreferencesProvider;
import '../theme/glass.dart';
import '../theme/tokens.dart';
import '../nav/detail_route.dart';
import 'page_bar.dart';

/// 分类 / 搜索（商店式，左右分栏）：
/// 左栏常驻顶级分类（可滚动，最下面钉住「全部」），右栏是选中分类的内容
/// （标题 + 子分类胶囊 + 软件列表；「全部」直接是全部软件）。
/// 关键词走后端 `apps?keyword=`，结果也在右栏，左栏仍可换分类（换分类会清掉搜索）。
///
/// 搜索历史存在本机（最近 10 条，可清空）；服务端没有热门搜索接口，所以不做热词。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => ExplorePageState();
}

class ExplorePageState extends ConsumerState<ExplorePage>
    with SingleTickerProviderStateMixin {
  static const _pageSize = 20;

  /// 左栏宽度（玻璃面板本身）：两字分类名一行放得下，三字可换行。
  static const _railWidth = 92.0;

  /// Hero 来源维度，避免和首页同时挂着的同名 tag 撞车。
  static const _heroScope = 'explore';

  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final AnimationController _enter;
  late final Animation<double> _enterFade;
  late final Animation<Offset> _enterSlide;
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

  AppsQuery get _query =>
      AppsQuery(categoryId: _searching ? 0 : _categoryId, keyword: _keyword);

  @override
  void initState() {
    super.initState();
    _historyStore = SearchHistory(ref.read(sharedPreferencesProvider));
    _history = _historyStore.load();
    _focus.addListener(_handleFocus);
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..forward();
    final curve = CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic);
    _enterFade = curve;
    _enterSlide = Tween<Offset>(
      begin: const Offset(0, 0.02),
      end: Offset.zero,
    ).animate(curve);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _enter.dispose();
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

  /// 选了某个分类（左栏）或停在「全部」之外：外壳的返回键先退回「全部」，
  /// 而不是退出 App。左栏一直在，所以退回后看到的是全部软件列表。
  /// 搜索词不动：返回只退分类层级，和以前一样。
  bool get hasCategoryLevel => _top != 0;

  void backToTopCategories() {
    setState(() {
      _top = 0;
      _child = 0;
      _shown = _pageSize;
    });
    _scrollToTop();
  }

  /// 外部带分类进分类页用（0 = 全部）：清掉子分类、搜索与页数。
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
      _scrollToTop();
    });
  }

  void _submit() {
    _debounce?.cancel();
    final term = _search.text.trim();
    setState(() {
      _keyword = term;
      _shown = _pageSize;
    });
    _scrollToTop();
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
    _scrollToTop();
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

  /// 左栏换分类：搜索词一起清掉，否则右栏还是旧关键词的结果。
  void _selectTop(int id) {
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

  void _selectChild(int id) {
    setState(() {
      _child = id;
      _shown = _pageSize;
    });
    _scrollToTop();
  }

  /// 层级切换后回到顶部：新页面的标题/胶囊在最上面，停在旧偏移会看不到它们。
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: AppMotion.enter, curve: AppMotion.fade);
  }

  void _openApp(int id) =>
      openAppDetail(context, appId: id, heroScope: _heroScope);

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
            child: PrismSearchField(
              controller: _search,
              focusNode: _focus,
              hintText: '搜索软件',
              onChanged: _updateKeyword,
              onSubmitted: _submit,
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                final content = Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _rail(categories),
                    Expanded(child: _pane(categories, apps)),
                  ],
                );
                if (disableAnimationsOf(context)) return content;
                return FadeTransition(
                  opacity: _enterFade,
                  child: SlideTransition(position: _enterSlide, child: content),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 左栏：顶级分类竖排，可滚动；「全部」钉在最下面，不跟着滚走。
  Widget _rail(AsyncValue<List<Category>> categories) {
    final tops = topCategories(categories.asData?.value ?? const <Category>[]);
    final Widget items;
    if (tops.isEmpty && categories.hasError) {
      items = Center(
        child: prism.TonalButton(
          label: '重试',
          size: prism.TonalButtonSize.compact,
          onPressed: () => ref.invalidate(categoriesProvider),
        ),
      );
    } else if (tops.isEmpty) {
      items = ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.xs,
          0,
          AppSpacing.xs,
        ),
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < 6; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.xxs),
              child: prism.SkeletonPill(width: 80, height: 36),
            ),
        ],
      );
    } else {
      items = ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.xs,
          0,
          AppSpacing.xs,
        ),
        itemCount: tops.length,
        itemBuilder: (context, index) {
          final category = tops[index];
          return _RailItem(
            label: category.name,
            selected: _top == category.id,
            onTap: () => _selectTop(category.id),
          );
        },
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        0,
        AppSpacing.xxs,
        0,
      ),
      child: SizedBox(
        width: _railWidth,
        // 左栏压在内容之上：用的是和底栏同一套 prism 液体玻璃。
        child: GlassSurface(
          layer: AppGlassLayer.glass,
          radius: AppRadii.lg,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: items),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, 0, AppSpacing.xxs, 0),
                child: _RailItem(
                  label: '全部',
                  selected: _top == 0,
                  onTap: () => _selectTop(0),
                ),
              ),
              SizedBox(height: AppDock.insetOf(context) - AppSpacing.md),
            ],
          ),
        ),
      ),
    );
  }

  /// 右栏：搜索历史 / 选中分类的标题 / 软件列表，共用同一个 ScrollController。
  Widget _pane(
    AsyncValue<List<Category>> categories,
    AsyncValue<List<AppItem>> apps,
  ) {
    final all = categories.asData?.value ?? const <Category>[];
    final count = apps.asData?.value.length;
    return CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _refresh),
        SliverToBoxAdapter(child: _historyArea()),
        SliverToBoxAdapter(child: _header(all, count)),
        ..._results(apps, categories),
      ],
    );
  }

  /// 右栏标题随分类/搜索词用 AnimatedSwitcher 交叉淡入，整体上移 2%。
  Widget _header(List<Category> all, int? count) {
    final Widget title;
    if (_searching) {
      title = _paneTitle('「$_keyword」的结果', count);
    } else if (_top == 0) {
      title = _paneTitle('全部软件', count);
    } else {
      // 选了子分类时列表长度是子分类的，不能当父分类的数量显示。
      title = _categoryHeader(all, _child == 0 ? count : null);
    }
    return AnimatedSwitcher(
      duration: AppMotion.enter,
      switchInCurve: AppMotion.fade,
      switchOutCurve: AppMotion.fade,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey('header:$_categoryId:$_keyword'),
        child: title,
      ),
    );
  }

  Widget _paneTitle(String title, int? count) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.sm,
      0,
      AppSpacing.page,
      AppSpacing.xs,
    ),
    child: SectionTitle(title, trailing: count == null ? null : '$count 个'),
  );

  Widget _historyArea() {
    if (!_searchFocused || _searching || _history.isEmpty) {
      return const SizedBox.shrink();
    }
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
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
                prism.Chip(label: term, onPressed: () => _applySearch(term)),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ),
    );
  }

  Widget _categoryHeader(List<Category> all, int? appCount) {
    final top = _findCategory(all, _top);
    final children = childrenOf(all, _top);
    final scheme = prism.Theme.of(context).colorScheme;
    final tint = categoryColor(top?.color ?? '', scheme.primary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        0,
        AppSpacing.page,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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

  /// 结果区按状态拆成 sliver：网格用 [SliverGrid] 懒构建，不再在
  /// `CustomScrollView` 里套 `shrinkWrap` 的第二个滚动视图。
  List<Widget> _results(
    AsyncValue<List<AppItem>> apps,
    AsyncValue<List<Category>> categories,
  ) {
    final bottom = AppDock.insetOf(context) + AppSpacing.sm;
    final error = apps.error;
    if (error != null && !apps.hasValue) {
      return [
        _switch(
          'error',
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: SizedBox(
                height: 320,
                child: BrowseErrorView(
                  message: messageOf(error),
                  onRetry: () => ref.invalidate(appsProvider(_query)),
                ),
              ),
            ),
          ),
        ),
      ];
    }
    if (!apps.hasValue) {
      return [
        _switch(
          'loading',
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.page,
                bottom,
              ),
              child: const BrowseSkeleton(rows: 6),
            ),
          ),
        ),
      ];
    }
    final all = apps.asData?.value ?? const <AppItem>[];
    if (all.isEmpty) {
      return [
        _switch(
          'empty',
          SliverToBoxAdapter(
            child: _emptyResults(categories.asData?.value ?? const []),
          ),
        ),
      ];
    }
    final shown = revealedPage(all, _shown);
    return [
      _switch(
        'data',
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xs,
            AppSpacing.page,
            0,
          ),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.crossAxisExtent >= 520 ? 2 : 1;
              // 卡片高度跟系统字号缩放，固定 152 在大字号下会截标题。
              final scale = MediaQuery.textScalerOf(
                context,
              ).scale(1).clamp(1.0, 1.35).toDouble();
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 152 * scale,
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisSpacing: AppSpacing.sm,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = shown[index];
                    return StoreAppGridCard(
                      item: item,
                      heroScope: _heroScope,
                      onPressed: () => _openApp(item.id),
                    );
                  },
                  childCount: shown.length,
                ),
              );
            },
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.page,
            bottom,
          ),
          child: Center(
            child: shown.length < all.length
                ? prism.TonalButton(
                    label: '加载更多 · 还有 ${all.length - shown.length} 个',
                    onPressed: () => setState(
                      () => _shown = nextRevealCount(
                        all.length,
                        _shown,
                        pageSize: _pageSize,
                      ),
                    ),
                  )
                : Text(
                    '已经到底了',
                    style: prism.AppTextStyle.caption1.of(context).copyWith(
                      color: prism.Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
          ),
        ),
      ),
    ];
  }

  /// 切换分类 / 搜索词 / 数据到达时，新的结果块 spring 淡入并上移归位。
  Widget _switch(String phase, Widget sliver) => _SwitchSliver(
    key: ValueKey('$phase:$_categoryId:$_keyword'),
    sliver: sliver,
  );

  Widget _emptyResults(List<Category> categories) {
    if (_searching) {
      final suggestions = searchSuggestions(categories, _keyword);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.xxl,
          AppSpacing.page,
          AppDock.insetOf(context),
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
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: prism.Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant,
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
    final all = _top == 0 && _child == 0;
    return Padding(
      padding: EdgeInsets.only(bottom: AppDock.insetOf(context)),
      child: SizedBox(
        height: 300,
        child: BrowseEmptyView(
          label: all ? '还没有软件' : '这个分类还没有软件',
          description: all ? '管理员上架后会出现在这里，下拉可以刷新。' : '换个分类看看，或者回首页逛逛。',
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

/// 左栏的一项：选中项主色填底 + 左侧竖条，未选中透明。
class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      // 选中是 spring：底色、竖条、文字色用同一条 AppMotion.settle 过渡。
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: selected ? 1 : 0),
        duration: disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.release,
        curve: AppMotion.settle,
        builder: (context, value, _) {
          final t = value.clamp(0.0, 1.0).toDouble();
          return design.AppCard(
            radius: AppRadii.md,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxs,
              vertical: AppSpacing.sm,
            ),
            fill: Color.lerp(
              const Color(0x00000000),
              scheme.primaryContainer,
              t,
            )!,
            onTap: onTap,
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 18 * t,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: t),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.footnote
                        .of(context, emphasized: selected)
                        .copyWith(
                          color: Color.lerp(
                            scheme.onSurfaceVariant,
                            scheme.onPrimaryContainer,
                            t,
                          )!,
                        ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 切换分类/搜索词时结果块的「AnimatedSwitcher」：key 一换就新建，
/// 240ms 淡入并向上归位 12dp（AppMotion.enter + AppMotion.fade）。
///
/// 用 sliver 版本而不是 box 版 AnimatedSwitcher，是为了不把整块结果
/// 塞进一个会 `shrinkWrap` 的第二层滚动视图里。
class _SwitchSliver extends StatefulWidget {
  const _SwitchSliver({super.key, required this.sliver});

  final Widget sliver;

  @override
  State<_SwitchSliver> createState() => _SwitchSliverState();
}

class _SwitchSliverState extends State<_SwitchSliver>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.enter,
  )..forward();
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.fade,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = disableAnimationsOf(context);
    final opacity = reduce ? const AlwaysStoppedAnimation<double>(1) : _opacity;
    return AnimatedBuilder(
      animation: opacity,
      builder: (context, _) => SliverPadding(
        padding: EdgeInsets.only(top: reduce ? 0 : 12 * (1 - opacity.value)),
        sliver: SliverFadeTransition(opacity: opacity, sliver: widget.sliver),
      ),
    );
  }
}
