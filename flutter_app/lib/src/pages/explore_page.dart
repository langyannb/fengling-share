import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../design/components/app_dock.dart';
import '../browse/paging.dart';
import '../browse/widgets/app_card.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../models/app_item.dart';
import '../models/category.dart';
import 'detail_page.dart';
import 'page_bar.dart';
import '../theme/tokens.dart';

/// 分类 / 搜索：顶级分类 → 子分类 → 该分类下的软件；关键词走后端 `apps?keyword=`。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => ExplorePageState();
}

class ExplorePageState extends ConsumerState<ExplorePage> {
  static const _pageSize = 20;

  final _search = TextEditingController();
  Timer? _debounce;
  String _keyword = '';
  int _top = 0;
  int _child = 0;
  int _shown = _pageSize;

  /// 实际查询用 child 优先：选了子分类就只查子分类，否则查父分类（后端自动含子分类）。
  int get _categoryId => _child > 0 ? _child : _top;

  /// 首页的分类横排跳过来时用：只传顶级分类，清掉子分类与页数。
  void selectCategory(int id) {
    setState(() {
      _top = id;
      _child = 0;
      _shown = _pageSize;
    });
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
    setState(() {
      _keyword = _search.text.trim();
      _shown = _pageSize;
    });
    // 搜索栏按下「搜索」就收键盘：结果在下面，键盘挡着只剩两行。
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    final query = AppsQuery(categoryId: _categoryId, keyword: _keyword);
    final apps = ref.watch(appsProvider(query));
    return PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              0,
            ),
            child: prism.SearchField(
              controller: _search,
              hintText: '搜索软件',
              onChanged: _updateKeyword,
              onSubmitted: _submit,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _categoryTree(categories),
          Expanded(child: _appsArea(apps, query)),
        ],
      ),
    );
  }

  Widget _categoryTree(AsyncValue<List<Category>> categories) {
    final scheme = prism.Theme.of(context).colorScheme;
    return categories.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.page,
          vertical: AppSpacing.xs,
        ),
        child: prism.SkeletonPill(width: double.infinity, height: 32),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '分类加载失败：${messageOf(error)}',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.error),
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
        final tops = topCategories(all);
        // _top == 0 时 childrenOf 会把所有顶级分类当子分类，出现两行一样的 chips。
        final children = _top == 0 ? const <Category>[] : childrenOf(all, _top);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _chipRow([
              prism.Chip(
                label: '全部',
                selected: _top == 0,
                onPressed: () => _selectTop(0),
              ),
              for (final category in tops)
                prism.Chip(
                  label: category.name,
                  selected: _top == category.id,
                  onPressed: () => _selectTop(category.id),
                ),
            ]),
            if (children.isNotEmpty)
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
        );
      },
    );
  }

  Widget _chipRow(List<Widget> chips) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (_, index) => chips[index],
      ),
    );
  }

  void _selectTop(int id) => setState(() {
    _top = id;
    _child = 0;
    _shown = _pageSize;
  });

  void _selectChild(int id) => setState(() {
    _child = id;
    _shown = _pageSize;
  });

  Widget _appsArea(AsyncValue<List<AppItem>> apps, AppsQuery query) {
    final padding = EdgeInsets.fromLTRB(
      AppSpacing.page,
      AppSpacing.xs,
      AppSpacing.page,
      AppDock.insetOf(context),
    );
    return apps.when(
      loading: () =>
          ListView(padding: padding, children: const [BrowseSkeleton(rows: 6)]),
      error: (error, _) => BrowseErrorView(
        message: messageOf(error),
        onRetry: () => ref.invalidate(appsProvider(query)),
      ),
      data: (all) {
        if (all.isEmpty) {
          // 空态是居中的，body 一直延伸到导航栏下面，不垫一下文案会被导航栏盖住。
          return Padding(
            padding: EdgeInsets.only(bottom: AppDock.insetOf(context)),
            child: BrowseEmptyView(
              label: _keyword.isNotEmpty ? '没有搜索结果' : '这个分类还没有软件',
              description: _keyword.isNotEmpty
                  ? '换个关键词，或清空搜索看全部软件。'
                  : '换个分类，或者清空搜索看看全部。',
            ),
          );
        }
        final shown = revealedPage(all, _shown);
        return ListView(
          padding: padding,
          children: [
            SectionTitle(
              _keyword.isNotEmpty ? '「$_keyword」的结果' : '软件',
              trailing: '${all.length} 个',
            ),
            for (final item in shown)
              AppCard(
                item: item,
                onPressed: () => prism.BaseNavigator.push(
                  context,
                  AppDetailPage(appId: item.id),
                ),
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
              ),
          ],
        );
      },
    );
  }
}
