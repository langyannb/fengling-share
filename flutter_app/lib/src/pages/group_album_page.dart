import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/browse_states.dart';
import '../browse/widgets/dialogs.dart';
import '../browse/widgets/image_viewer.dart';
import '../browse/widgets/remote_image.dart';
import '../models/social.dart';
import '../social/group_rules.dart';
import '../theme/tokens.dart';
import 'page_bar.dart';

/// 群相册：群内未撤回的图片消息，网格展示，点开全屏。
class GroupAlbumPage extends ConsumerStatefulWidget {
  const GroupAlbumPage({
    super.key,
    required this.groupId,
    required this.groupName,
  });

  final int groupId;
  final String groupName;

  @override
  ConsumerState<GroupAlbumPage> createState() => _GroupAlbumPageState();
}

class _GroupAlbumPageState extends ConsumerState<GroupAlbumPage> {
  final _scroll = ScrollController();
  final List<GroupImage> _images = [];
  int _page = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _load(1);
  }

  @override
  void dispose() {
    _scroll.removeListener(_maybeLoadMore);
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients || _loadingMore || !_hasMore) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 240) {
      _load(_page + 1);
    }
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    _images.clear();
    _page = 0;
    await _load(1);
  }

  Future<void> _load(int page) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await ref
          .read(fenglingApiProvider)
          .socialGroupImages(
            groupId: widget.groupId,
            page: page,
            pageSize: 30,
          );
      if (!mounted) return;
      setState(() {
        if (page == 1) _images.clear();
        _images.addAll(result.list);
        _page = result.page;
        _hasMore = result.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = messageOf(error);
      });
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(
        title: widget.groupName.isEmpty ? '群相册' : '${widget.groupName} · 相册',
        leading: PageBar.back(context),
      ),
      body: PageBody(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _images.isEmpty) {
      return GridView.builder(
        padding: const EdgeInsets.all(AppSpacing.xs),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: AppSpacing.xxs,
          crossAxisSpacing: AppSpacing.xxs,
        ),
        itemCount: 9,
        itemBuilder: (context, _) => const Center(
          child: prism.SkeletonPill(width: 100, height: 100),
        ),
      );
    }
    if (_error != null && _images.isEmpty) {
      return BrowseErrorView(message: _error!, onRetry: _reload);
    }
    if (_images.isEmpty) {
      return BrowseEmptyView(
        label: albumEmptyLabel(),
        description: albumEmptyDescription(),
      );
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxs,
        AppSpacing.xxs,
        AppSpacing.xxs,
        AppSpacing.xxl,
      ),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: AppSpacing.xxs,
        crossAxisSpacing: AppSpacing.xxs,
      ),
      itemCount: _images.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _images.length) {
          return const Center(child: prism.ActivityIndicator(size: 18));
        }
        final image = _images[index];
        return GestureDetector(
          onTap: () => FullScreenImage.open(context, image.image),
          child: RemoteImage(
            url: image.image,
            radius: 0,
            fit: BoxFit.cover,
            fallback: Container(
              color: prism.Theme.of(context).colorScheme.surfaceContainerHigh,
            ),
          ),
        );
      },
    );
  }
}
