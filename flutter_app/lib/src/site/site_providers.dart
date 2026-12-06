import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/fengling_api.dart';
import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/auth.dart';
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
