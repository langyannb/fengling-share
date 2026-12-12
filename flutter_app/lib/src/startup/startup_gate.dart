import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../auth/auth_providers.dart';
import '../auth/auth_session.dart';
import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show messageOf, showMessage;
import '../config/app_info.dart';
import '../config/notice.dart';
import '../config/server_config.dart';
import '../design/tokens.dart';
import '../models/version_info.dart';
import '../pages/download_center_page.dart';
import '../pages/splash_page.dart';
import '../realtime/realtime_providers.dart' show sharedPreferencesProvider;
import '../startup/startup_lock.dart';
import '../update/force_update_page.dart';
import '../update/update_download.dart';
import '../update/update_package.dart';
import '../update/version_check.dart';

/// 启动闸门：更新检查 -> 强制更新阻断 / 普通更新提示 -> 公告。
///
/// 检查最多等 [_checkTimeout]；离线或超时就放行，不把用户卡在启动页。
/// 强制更新由 `force_update=1` 或 `min_app_version` 触发，进入后清掉
/// 首页之上的所有路由（深链、通知跳转），并由 [ForceUpdatePage] 拦返回键。
class StartupGate extends ConsumerStatefulWidget {
  const StartupGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends ConsumerState<StartupGate> {
  static const _checkTimeout = Duration(seconds: 4);

  VersionInfo? _latest;
  bool _checked = false;
  bool _force = false;
  StreamSubscription<void>? _subscription;

  @override
  void initState() {
    super.initState();
    // 缓存里的 min_app_version 已经够判强更：直接进阻断页，再让页面自己取包。
    _force = ServerConfig.updateRequired;
    _checked = _force;
    if (_force) _lock();
    _subscription = ServerConfig.updates.listen((_) => _onConfigUpdated());
    unawaited(_start());
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  /// 后台刷新配置后才拿到更高的 min_app_version：立即升级成阻断页。
  void _onConfigUpdated() {
    if (!mounted || _force || !ServerConfig.updateRequired) return;
    _setForce();
  }

  void _setForce() {
    if (!mounted || _force) return;
    setState(() => _force = true);
    _lock();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      prism.rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    });
  }

  void _lock() {
    ref.read(startupLockedProvider.notifier).state = true;
  }

  Future<void> _start() async {
    if (!_checked) {
      await _checkUpdate();
      if (!mounted) return;
      setState(() => _checked = true);
      // 等首页真正挂上 Navigator 再弹更新说明。
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || _force) return;
    await _waitForAuth();
    if (!mounted || _force) return;

    final latest = _latest;
    if (latest != null &&
        isNewerVersion(latest: latest.version, current: appVersionName)) {
      final choice = chooseUpdatePackage(latest);
      final download = await _promptUpdate(latest, choice);
      if (download == true && choice.hasUrl && mounted) {
        await _startDownload(latest, choice);
      }
      if (!mounted || _force) return;
    }
    await _showNotice();
  }

  /// 公告/更新弹窗必须等 AuthGate 的启动页退出后再弹，否则会叠在 splash 上。
  Future<void> _waitForAuth() async {
    final session = ref.read(authSessionProvider);
    if (session.status != AuthStatus.checking) return;
    final done = Completer<void>();
    void listener() {
      if (session.status != AuthStatus.checking && !done.isCompleted) {
        done.complete();
      }
    }

    session.addListener(listener);
    try {
      await done.future.timeout(const Duration(seconds: 4), onTimeout: () {});
    } finally {
      session.removeListener(listener);
    }
  }

  Future<void> _checkUpdate() async {
    try {
      final info = await ref
          .read(fenglingApiProvider)
          .version()
          .timeout(_checkTimeout);
      if (!mounted) return;
      _latest = info;
      if (isForceUpdate(info, minVersionExceeded: ServerConfig.updateRequired)) {
        _setForce();
      }
    } catch (_) {
      // 离线 / 超时 / 接口异常：按没有更新处理，不打扰用户。
    }
  }

  /// 返回 true 表示用户选了「立即更新」。
  Future<bool?> _promptUpdate(VersionInfo info, UpdateChoice choice) {
    final log = info.updateLog.trim();
    return prism.showFloatingDialog<bool>(
      context: context,
      child: prism.AlertDialog(
        title: '发现新版本 ${info.version}',
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('稍后'),
          ),
          if (choice.hasUrl)
            prism.TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('立即更新'),
            ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(updateSummaryOf(info, choice)),
            if (log.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(log),
            ],
            if (choice.unsupported) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(unsupportedAbiTitle),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _startDownload(VersionInfo info, UpdateChoice choice) async {
    try {
      await enqueueUpdateDownload(ref, info, choice);
      if (!mounted || _force) return;
      // 进度在下载中心看；不 await 页面，公告还要接着弹。
      unawaited(
        prism.BaseNavigator.push<void>(context, const DownloadCenterPage()),
      );
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    }
  }

  /// 优先 config.json 的 `notice`；字段缺失时回退 `notice_get`（去 HTML）。
  Future<StartupNotice?> _loadNotice() async {
    final configured = ServerConfig.config.notice;
    if (configured != null) {
      if (!configured.enabled) return null;
      final content = plainNoticeText(configured.content);
      if (content.isEmpty) return null;
      return StartupNotice(
        content: content,
        mode: noticeModeOf(configured.mode),
      );
    }
    try {
      final fallback = await ref
          .read(fenglingApiProvider)
          .notice()
          .timeout(const Duration(seconds: 6));
      if (fallback.enabled != 1) return null;
      final content = plainNoticeText(fallback.content);
      if (content.isEmpty) return null;
      return StartupNotice(
        content: content,
        mode: noticeModeOf(fallback.mode),
      );
    } catch (_) {
      // 公告拿不到就算了，启动流程不因它报错。
      return null;
    }
  }

  Future<void> _showNotice() async {
    final notice = await _loadNotice();
    if (!mounted || _force || notice == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (!await takeNoticeSlot(notice, prefs)) return;
    if (!mounted || _force) return;
    await prism.showFloatingDialog<void>(
      context: context,
      child: prism.AlertDialog(
        title: '公告',
        actions: [
          prism.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
        child: Text(notice.content),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_force) return ForceUpdatePage(initial: _latest);
    if (!_checked) return const SplashPage(label: '正在检查更新…');
    return widget.child;
  }
}
