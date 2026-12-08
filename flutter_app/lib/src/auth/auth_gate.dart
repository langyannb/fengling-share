import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../pages/shell_page.dart';
import '../pages/splash_page.dart';
import '../pages/notification_tap_host.dart';
import '../realtime/notification_permission.dart';
import '../realtime/realtime_providers.dart';
import '../theme/theme_controller.dart';
import 'auth_session.dart';

/// 根路由：启动先校验 token（user_me）；**没 token 也直接进主界面（游客模式）**，
/// 需要身份的操作在用到时才提示登录。401 时 AuthSession 切到未登录，这里清栈回外壳。
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key, required this.controller});

  final ThemeController controller;

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  late final AuthSession _session;
  late AuthStatus _lastStatus;

  @override
  void initState() {
    super.initState();
    // 页面被压栈时 home 不一定重建，所以直接监听会话，401 时可靠地清栈。
    _session = ref.read(authSessionProvider);
    _lastStatus = _session.status;
    _session.addListener(_onAuthChanged);
    if (_lastStatus == AuthStatus.signedIn) {
      ref.read(realtimeConnectionProvider).start();
      unawaited(ensureNotificationPermission(ref));
    }
    // 不能直接 await：首帧要先画出 splash。
    Future.microtask(_restore);
  }

  @override
  void dispose() {
    _session.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    final status = _session.status;
    if (status == _lastStatus) return;
    _lastStatus = status;
    if (status == AuthStatus.signedIn) {
      ref.read(realtimeConnectionProvider).start();
      // 首次登录问一次通知权限；拒绝也能收，只是不显示通知（M4-2）
      unawaited(ensureNotificationPermission(ref));
    } else if (status == AuthStatus.signedOut) {
      unawaited(ref.read(realtimeConnectionProvider).stop());
    }
    if (status != AuthStatus.signedIn && status != AuthStatus.signedOut) {
      return;
    }
    // 登录成功不清栈：登录页是「去登录」push 出来的，pop 后要回到原来的详情页。
    // 退出/过期才清栈：压在上面的页面都属于旧账号，留着会显示别人/失效的数据。
    if (status == AuthStatus.signedOut) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        prism.rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      });
    }
    if (mounted) setState(() {});
  }

  Future<void> _restore() async {
    final session = ref.read(authSessionProvider);
    final api = ref.read(fenglingApiProvider);
    await session.restore(api.me);
  }

  @override
  Widget build(BuildContext context) {
    // 前后台绑定：进后台断开、回前台重连。只在根节点 watch 一次。
    ref.watch(realtimeLifecycleProvider);
    final session = ref.watch(authSessionProvider);

    switch (session.status) {
      case AuthStatus.checking:
        return const SplashPage();
      case AuthStatus.signedOut:
        // 游客模式：没有 token 也能进外壳浏览公开内容，登录入口在「我的」。
        return ShellPage(controller: widget.controller);
      case AuthStatus.signedIn:
        return NotificationTapHost(
          child: ShellPage(controller: widget.controller),
        );
    }
  }
}
