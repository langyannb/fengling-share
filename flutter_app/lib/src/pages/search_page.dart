import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs, GlyphIcon;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/catalog.dart' show searchSuggestions;
import '../browse/paging.dart';
import '../browse/search_history.dart';
import '../browse/widgets/app_card.dart' show StoreAppRow;
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../design/components/states.dart';
import '../design/motion/cross_fade_async.dart';
import '../design/motion/stagger_list.dart';
import '../models/app_item.dart';
import '../models/category.dart';
import '../nav/detail_route.dart';
import '../realtime/realtime_providers.dart' show sharedPreferencesProvider;
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 全局搜索页：自己的输入框（进来就聚焦）、最近搜索、结果列表与空态。
///
/// 首页的搜索胶囊进这里，不再借道「分类」tab；分类页的搜索保留（它按分类
/// 过滤，是另一种进入方式）。查询走同一个 `apps?keyword=`，`category_id` 为 0。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const _pageSize = 20;

  /// Hero 来源维度：搜索结果与首页/分类页同时存在，tag 不能撞。
  static const _heroScope = 'search';

  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  late final SearchHistory _historyStore;
  List<String> _history = const [];
  String _keyword = '';
  int _shown = _pageSize;

  AppsQuery get _query => AppsQuery(keyword: _keyword);

  @override
  void initState() {
    super.initState();
    _historyStore = SearchHistory(ref.read(sharedPreferencesProvider));
    _history = _historyStore.load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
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
    final term = _controller.text.trim();
    setState(() {
      _keyword = term;
      _shown = _pageSize;
    });
    if (term.isNotEmpty) _remember(term);
    _focus.unfocus();
  }

  /// 点历史/建议词：直接按这个词搜，并把它提到历史最前。
  void _applySearch(String term) {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _controller.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    setState(() {
      _keyword = trimmed;
      _shown = _pageSize;
    });
    _remember(trimmed);
    _focus.unfocus();
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() {
      _keyword = '';
      _shown = _pageSize;
    });
    _focus.requestFocus();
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

  void _open(int id) =>
      openAppDetail(context, appId: id, heroScope: _heroScope);

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        leading: PageBar.back(context),
        titleWidget: prism.SearchField(
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          hintText: '搜索软件',
          onChanged: _updateKeyword,
          onSubmitted: _submit,
          trailing: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox(width: 32, height: 32)
                : prism.IconButton(
                    onPressed: _clear,
                    icon: const GlyphIcon(Glyphs.close, size: 16),
                    tooltip: '清空',
                  ),
          ),
        ),
      ),
      body: PageBody(child: _body()),
    );
  }

  Widget _body() {
    if (_keyword.isEmpty) return _historyView();
    return CrossFadeAsync<List<AppItem>>(
      value: ref.watch(appsProvider(_query)),
      loading: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.sm,
          AppSpacing.page,
          AppSpacing.lg,
        ),
        child: const BrowseSkeleton(rows: 6),
      ),
      onRetry: () => ref.invalidate(appsProvider(_query)),
      error: (error, retry) => Padding(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: SizedBox(
          height: 320,
          child: BrowseErrorView(
            message: messageOf(error),
            onRetry: retry ?? () => ref.invalidate(appsProvider(_query)),
          ),
        ),
      ),
      data: (all) => all.isEmpty ? _emptyResults() : _results(all),
    );
  }

  /// 还没有关键词：最近搜索（有就列出来）+ 一句引导。
  Widget _historyView() {
    final scheme = prism.Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.md,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      children: [
        if (_history.isNotEmpty) ...[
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
          const SizedBox(height: AppSpacing.sm),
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
          const SizedBox(height: AppSpacing.section),
        ],
        const SizedBox(
          height: 260,
          child: EmptyState(
            label: '搜索软件',
            description: '输入软件名或关键词，不用先挑分类。',
          ),
        ),
      ],
    );
  }

  Widget _results(List<AppItem> all) {
    final shown = revealedPage(all, _shown);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xs,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      children: [
        SectionTitle('「$_keyword」的结果', trailing: '${all.length} 个'),
        StaggerList(
          children: [
            for (final item in shown)
              StoreAppRow(
                item: item,
                heroScope: _heroScope,
                onPressed: () => _open(item.id),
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
    );
  }

  Widget _emptyResults() {
    final categories =
        ref.watch(categoriesProvider).asData?.value ?? const <Category>[];
    final suggestions = searchSuggestions(categories, _keyword);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xl,
        AppSpacing.page,
        AppSpacing.xxl,
      ),
      children: [
        SizedBox(
          height: 300,
          child: prism.NullStatus(
            label: '没有找到「$_keyword」',
            description: '换个关键词试试；也可以回分类页按分类翻。',
            illustration: prism.Illustration.search,
          ),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            '按分类找找',
            textAlign: TextAlign.center,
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
      ],
    );
  }
}
