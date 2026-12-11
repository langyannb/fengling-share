import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../models/pm.dart';
import '../realtime/native_bridge.dart';
import '../realtime/realtime_providers.dart';
import '../realtime/ws_protocol.dart';
import '../social/social_providers.dart';
import '../startup/startup_lock.dart';
import 'group_chat_page.dart';
import 'pm_chat_page.dart';

/// 点通知进来的导航入口（M4-2）。
///
/// 两条路径最后都落在这里：
/// - **冷启动**：进程不在，点通知起 Activity，`consumeLaunchIntent` 从启动 Intent 读目标；
/// - **热启动**：Activity 还在（singleTop + CLEAR_TOP），原生走 `onNewIntent` 并立刻推
///   `notify_tap` 帧，这里收到事件就跳。
///
/// 包在 `ShellPage` 外面，只有已登录的界面才会消费目标；未登录时目标留在原生，
/// 登录后重建 host 再取。
class NotificationTapHost extends ConsumerStatefulWidget {
  const NotificationTapHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationTapHost> createState() =>
      _NotificationTapHostState();
}

class _NotificationTapHostState extends ConsumerState<NotificationTapHost> {
  StreamSubscription<RealtimeEvent>? _events;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _events = ref.read(realtimeConnectionProvider).events.listen((event) {
      if (event is NotifyTapEvent) {
        unawaited(_open(pmConvId: event.pmConvId, groupId: event.groupId));
      }
    });
    // 首帧之后再取：保证 Navigator 已经挂在 context 上方
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_consumeLaunchIntent());
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  Future<void> _consumeLaunchIntent() async {
    if (!mounted || !ref.read(nativeTransportAvailableProvider)) return;
    final target = await PlatformNativeBridge().consumeLaunchIntent();
    if (target == null) return;
    await _open(pmConvId: target.pmConvId, groupId: target.groupId);
  }

  Future<void> _open({required int pmConvId, required int groupId}) async {
    if (_opening || !mounted) return;
    if (pmConvId <= 0 && groupId <= 0) return;
    _opening = true;
    try {
      await openConversation(context, ref, pmConvId: pmConvId, groupId: groupId);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 打开私聊 / 群聊：点通知与前台横幅共用。
///
/// 会话列表里没有这个私聊（刚被别的设备建了会话）时，用第一条消息把对方信息捞出来。
Future<void> openConversation(
  BuildContext context,
  WidgetRef ref, {
  required int pmConvId,
  required int groupId,
}) async {
  if (pmConvId <= 0 && groupId <= 0) return;
  // 强更阻断页期间不接受任何跳转（通知点击、前台横幅）。
  if (ref.read(startupLockedProvider)) return;
  try {
    if (groupId > 0) {
      final group = await ref.read(fenglingApiProvider).socialGroup(groupId);
      if (!context.mounted) return;
      await prism.BaseNavigator.push(context, GroupChatPage(group: group));
    } else {
      final peer = await _peerFor(ref, pmConvId);
      if (!context.mounted || peer == null) return;
      await prism.BaseNavigator.push(
        context,
        PmChatPage(convId: pmConvId, peer: peer),
      );
    }
  } catch (_) {
    // 群被解散 / 会话失效：静默放弃，别在启动时弹错误框
  }
}

Future<PmPeer?> _peerFor(WidgetRef ref, int convId) async {
  for (final conversation in ref.read(pmConversationsProvider).items) {
    if (conversation.convId == convId) return conversation.peer;
  }
  final page = await ref
      .read(fenglingApiProvider)
      .pmMessages(convId: convId, limit: 1);
  return page.other;
}

