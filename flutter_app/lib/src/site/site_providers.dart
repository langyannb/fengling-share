import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/auth.dart';
import '../models/contributor.dart';
import '../models/version_info.dart';

/// 「关于」一次要的三块公开配置；任一块失败整页进错误态。
typedef SiteInfo = ({
  VersionInfo version,
  NoticeConfig notice,
  AboutConfig about,
});

final siteInfoProvider = FutureProvider<SiteInfo>(retry: noProviderRetry, (
  ref,
) async {
  final api = ref.watch(fenglingApiProvider);
  // 顺序请求：并发失败会变成 ParallelWaitError，拿不到 ApiException 文案。
  final version = await api.version();
  final notice = await api.notice();
  final about = await api.aboutConfig();
  return (version: version, notice: notice, about: about);
});

/// 关于页的投稿人列表；接口失败时页面回退到静态致谢，不重试。
final contributorsProvider = FutureProvider<List<Contributor>>(
  retry: noProviderRetry,
  (ref) => ref.watch(fenglingApiProvider).contributors(),
);
