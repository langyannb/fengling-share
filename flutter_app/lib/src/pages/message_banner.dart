import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../realtime/native_bridge.dart';
import '../realtime/realtime_providers.dart';
import '../realtime/ws_protocol.dart';
import '../startup/startup_lock.dart';
import '../theme/tokens.dart';
import 'notification_tap_host.dart';

/// 当前正在看的会话（私聊 `convId` / 群 `groupId`，二选一，另一个是 0）。
/// 聊天页进出时写，前台横幅据此跳过「正在看的那条」。
final activeChatProvider = StateProvider<({int convId, int groupId})?>(
  (_) => null,
);

/// 前台消息横幅 + 提示音（iOS 的做法）。
///
/// 为什么要有它：SEA-AL00（EMUI 13 / Android 10）实测，应用位于前台时系统会把
/// 本应用的通知**整条吞掉**——`dumpsys notification` 里记录明明有
/// `notification_should_ringtone=true`、`isNoisy=true`，但 `mVisibleSinceMs=0`，
/// 下拉里看不到、也不响。原生那边照发不误（别的 ROM 正常显示），前台这一档只能
/// 由 App 自己弹横幅、自己出声。
class MessageBannerHost extends ConsumerStatefulWidget {
  const MessageBannerHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MessageBannerHost> createState() => _MessageBannerHostState();
}

class _MessageBannerHostState extends ConsumerState<MessageBannerHost>
    with WidgetsBindingObserver {
  StreamSubscription<RealtimeEvent>? _sub;
  Timer? _timer;
  _Banner? _banner;

  /// 只有 App 真在前台才弹横幅 / 出声：后台时原生服务会发系统通知，
  /// 这里再响一次就是双重提示。
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = ref.read(realtimeConnectionProvider).events.listen(_onEvent);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (!_resumed && _banner != null) {
      _timer?.cancel();
      setState(() => _banner = null);
    }
  }

  void _onEvent(RealtimeEvent event) {
    if (!_resumed) return;
    // 强制更新阻断期间不弹横幅，避免它成为绕过阻断页的入口。
    if (ref.read(startupLockedProvider)) return;
    final me = ref.read(authSessionProvider).user?.id ?? 0;
    final active = ref.read(activeChatProvider);
    final _Banner? banner;
    if (event is PmMessageEvent) {
      if (me > 0 && event.fromUser == me) return;
      if (active?.convId == event.convId) return;
      banner = _Banner(
        pmConvId: event.convId,
        title: event.nickname.isEmpty ? '新消息' : event.nickname,
        body: _summary(event.content, event.image, event.video),
      );
    } else if (event is GroupMessageEvent) {
      if (me > 0 && event.userId == me) return;
      if (event.muted || event.msgType == 'system') return;
      if (active?.groupId == event.groupId) return;
      final who = event.nickname.isEmpty ? '有人' : event.nickname;
      banner = _Banner(
        groupId: event.groupId,
        title: event.groupName.isEmpty ? '群消息' : event.groupName,
        body: '$who：${_summary(event.content, event.image, event.video)}',
      );
    } else {
      return;
    }
    if (!mounted) return;
    unawaited(PlatformNativeBridge().playAlert());
    _timer?.cancel();
    setState(() => _banner = banner);
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  static String _summary(String content, String image, String video) {
    final prefix = '${image.isEmpty ? '' : '[图片]'}${video.isEmpty ? '' : '[视频]'}';
    if (content.isEmpty) return prefix.isEmpty ? '新消息' : prefix;
    return prefix.isEmpty ? content : '$prefix $content';
  }

  @override
  Widget build(BuildContext context) {
    final banner = _banner;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: AnimatedSlide(
              offset: banner == null ? const Offset(0, -1) : Offset.zero,
              duration: AppMotion.enter,
              curve: AppMotion.settle,
              child: AnimatedOpacity(
                opacity: banner == null ? 0 : 1,
                duration: AppMotion.exit,
                child: banner == null
                    ? const SizedBox(width: double.infinity)
                    : _BannerCard(
                        banner: banner,
                        onTap: () {
                          final b = banner;
                          setState(() => _banner = null);
                          // 横幅挂在 Navigator 之上，导航要用根 Navigator 的 context
                          final nav = prism.rootNavigatorKey.currentContext;
                          if (nav == null) return;
                          unawaited(
                            openConversation(
                              nav,
                              ref,
                              pmConvId: b.pmConvId,
                              groupId: b.groupId,
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Banner {
  const _Banner({
    this.pmConvId = 0,
    this.groupId = 0,
    required this.title,
    required this.body,
  });

  final int pmConvId;
  final int groupId;
  final String title;
  final String body;
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner, required this.onTap});

  final _Banner banner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xs,
        AppSpacing.page,
        AppSpacing.xs,
      ),
      child: GestureDetector(
        onTap: onTap,
        child: prism.Surface(
          color: scheme.surfaceContainerHigh,
          shape: prism.AppShape.xl,
          elevation: 6,
          shadowColor: scheme.shadow,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Icon(
                  banner.groupId > 0
                      ? CupertinoIcons.person_2_fill
                      : CupertinoIcons.chat_bubble_2_fill,
                  size: 22,
                  color: scheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        banner.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.body
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        banner.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
