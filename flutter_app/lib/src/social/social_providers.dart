import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/social.dart';
import 'pm_conversations_controller.dart';

/// 群列表（含未读）。进群已读上报成功后由页面 `invalidate` 重拉。
///
/// 和其它页面一样关掉 riverpod 3 的默认重试：否则失败后一直停在骨架屏。
final socialGroupsProvider = FutureProvider<List<SocialGroup>>(
  retry: noProviderRetry,
  (ref) => ref.watch(fenglingApiProvider).socialGroups(),
);

/// 私聊会话列表 + 总未读。外壳（「我的」红点）与会话列表共用同一份状态，
/// 进会话已读后列表和红点立即扣减，返回时再刷新一次。
final pmConversationsProvider =
    ChangeNotifierProvider<PmConversationsController>((ref) {
      final controller = PmConversationsController(
        ref.watch(fenglingApiProvider),
      );
      ref.onDispose(controller.dispose);
      controller.refresh();
      return controller;
    });
