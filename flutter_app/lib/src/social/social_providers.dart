import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/social.dart';

/// 群列表（含未读）。进群已读上报成功后由页面 `invalidate` 重拉。
///
/// 和其它页面一样关掉 riverpod 3 的默认重试：否则失败后一直停在骨架屏。
final socialGroupsProvider = FutureProvider<List<SocialGroup>>(
  retry: noProviderRetry,
  (ref) => ref.watch(fenglingApiProvider).socialGroups(),
);
