import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import '../auth/auth_providers.dart';
import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/social.dart';
import 'lottery_controller.dart';
import 'notification_controller.dart';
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
///
/// 游客不发请求（`pm_conversations` 要登录）：控制器保持空列表，红点为 0；
/// 登录/退出时 rebuild 出新控制器，登录后自动补拉。
final pmConversationsProvider =
    ChangeNotifierProvider<PmConversationsController>((ref) {
      final controller = PmConversationsController(
        ref.watch(fenglingApiProvider),
      );
      ref.onDispose(controller.dispose);
      if (ref.watch(authSessionProvider).isSignedIn) controller.refresh();
      return controller;
    });

/// 通知中心。外壳红点与页面共用同一份状态，标已读/删除立即反映到红点。
/// 游客同样不发请求（`notifications` 要登录）。
final notificationsProvider = ChangeNotifierProvider<NotificationsController>((
  ref,
) {
  final controller = NotificationsController(ref.watch(fenglingApiProvider));
  ref.onDispose(controller.dispose);
  if (ref.watch(authSessionProvider).isSignedIn) controller.refresh();
  return controller;
});

/// 抽奖页状态；进页面时才创建并加载，不拖慢 App 启动。
final lotteryProvider = ChangeNotifierProvider<LotteryController>((ref) {
  final controller = LotteryController(ref.watch(fenglingApiProvider));
  ref.onDispose(controller.dispose);
  return controller;
});

/// 两个未读来源相加并夹到非负；抽离出来便于单测。
int combinedUnread(int pm, int notifications) {
  final a = pm < 0 ? 0 : pm;
  final b = notifications < 0 ? 0 : notifications;
  return a + b;
}
