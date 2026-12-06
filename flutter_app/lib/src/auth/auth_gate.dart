import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browse/browse_providers.dart';
import '../pages/login_page.dart';
import '../pages/shell_page.dart';
import '../pages/splash_page.dart';
import '../theme/theme_controller.dart';
import 'auth_providers.dart';
import 'auth_session.dart';

/// 根路由：启动先校验 token（user_me），通过进首页，401 回登录页。
/// 任何页面收到 401 时 AuthSession 也会切到未登录，这里统一把压栈的页面清掉。
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key, required this.controller});

  final ThemeController controller;

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  @override
  void initState() {
    super.initState();
    // 不能直接 await：首帧要先画出 splash。
    Future.microtask(_restore);
  }

  Future<void> _restore() async {
    final session = ref.read(authSessionProvider);
    final api = ref.read(fenglingApiProvider);
    await session.restore(api.me);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authSessionProvider);
    ref.listen<AuthSession>(authSessionProvider, (previous, next) {
      final changed = previous?.status != next.status;
      if (!changed) return;
      if (next.status != AuthStatus.signedIn &&
          next.status != AuthStatus.signedOut) {
        return;
      }
      // 注册/登录成功后清掉压栈的表单页；401 时清掉当前浏览页回登录页。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
      });
    });

    switch (session.status) {
      case AuthStatus.checking:
        return const SplashPage();
      case AuthStatus.signedOut:
        return const LoginPage();
      case AuthStatus.signedIn:
        return ShellPage(controller: widget.controller);
    }
  }
}
