import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/fengling_api.dart';
import '../models/app_detail.dart';
import '../models/app_item.dart';
import '../models/banner.dart';
import '../models/category.dart';
import '../models/version_info.dart';
import '../network/api_exception.dart';
import '../realtime/realtime_providers.dart';

/// 真机验证错误态：`flutter build apk --dart-define=DEBUG_FORCE_ERROR=true`。
/// 打开后所有浏览接口直接抛错，页面走错误态分支，方便截图取证。
const bool debugForceBrowseError = bool.fromEnvironment('DEBUG_FORCE_ERROR');

/// 运行期开关（「我的」页里的调试开关），初值来自上面那个 dart-define。
class ForceErrorNotifier extends Notifier<bool> {
  @override
  bool build() => debugForceBrowseError;

  set enabled(bool value) => state = value;
}

final forceErrorProvider =
    NotifierProvider<ForceErrorNotifier, bool>(ForceErrorNotifier.new);

/// 浏览页的错误态要立刻可见。riverpod 3 默认对失败的 provider 指数退避重试，
/// 重试期间状态是 AsyncLoading（带着上一次的 error），`isLoading` 仍为 true，
/// 页面就会一直停在骨架屏，永远看不到错误态和重试按钮，所以这里全部关掉。
Duration? noProviderRetry(int retryCount, Object error) => null;

Never _forcedError() => throw const ApiException(
      kind: ApiErrorKind.server,
      message: '调试开关 DEBUG_FORCE_ERROR 已开启：这是强制错误态',
    );

final fenglingApiProvider = Provider<FenglingApi>(
  (ref) => FenglingApi(ref.watch(apiClientProvider)),
);

/// 首页一次要的三块数据；任一块失败整页进错误态（下拉刷新会一起重试）。
typedef HomeFeed = ({
  List<Banner> banners,
  List<Category> categories,
  List<AppItem> apps,
});

final homeFeedProvider =
    FutureProvider<HomeFeed>(retry: noProviderRetry, (ref) async {
  if (ref.watch(forceErrorProvider)) _forcedError();
  final api = ref.watch(fenglingApiProvider);
  // 顺序请求而不是 Future.wait：并发时 `.wait` 抛的是 ParallelWaitError，
  // 页面拿不到 ApiException 的文案，错误态只会显示一个聚合异常。
  final banners = await api.banners();
  final categories = await api.categories();
  final apps = await api.apps();
  return (banners: banners, categories: categories, apps: apps);
});

final categoriesProvider = FutureProvider<List<Category>>(
  retry: noProviderRetry,
  (ref) async {
    if (ref.watch(forceErrorProvider)) _forcedError();
    return ref.watch(fenglingApiProvider).categories();
  },
);

/// apps 的查询条件。family 的 key 必须有值相等语义，否则每次 rebuild 都重新请求。
class AppsQuery {
  const AppsQuery({this.categoryId = 0, this.keyword = ''});

  final int categoryId;
  final String keyword;

  Map<String, Object?> toParams() {
    final text = keyword.trim();
    return {
      if (categoryId > 0) 'category_id': categoryId,
      if (text.isNotEmpty) 'keyword': text,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is AppsQuery &&
      other.categoryId == categoryId &&
      other.keyword == keyword;

  @override
  int get hashCode => Object.hash(categoryId, keyword);
}

final appsProvider = FutureProvider.family<List<AppItem>, AppsQuery>(
  retry: noProviderRetry,
  (ref, query) async {
    if (ref.watch(forceErrorProvider)) _forcedError();
    return ref.watch(fenglingApiProvider).apps(params: query.toParams());
  },
);

final appDetailProvider = FutureProvider.family<AppDetail, int>(
  retry: noProviderRetry,
  (ref, id) async {
    if (ref.watch(forceErrorProvider)) _forcedError();
    return ref.watch(fenglingApiProvider).appDetail(id);
  },
);

/// 版本检测（M1a 已有 service，这里补一个 provider 供后续更新提示用）。
final versionProvider = FutureProvider<VersionInfo>(
  retry: noProviderRetry,
  (ref) async {
    if (ref.watch(forceErrorProvider)) _forcedError();
    return ref.watch(fenglingApiProvider).version();
  },
);

/// 分类树：顶级分类 + 某分类下的直接子分类（数据只有一层，旧版也是这样用）。
List<Category> topCategories(List<Category> all) =>
    [for (final c in all) if (c.parentId == 0) c];

List<Category> childrenOf(List<Category> all, int parentId) =>
    [for (final c in all) if (c.parentId == parentId) c];
