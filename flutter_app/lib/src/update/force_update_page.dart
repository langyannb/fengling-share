import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart' show messageOf;
import '../config/app_info.dart';
import '../config/server_config.dart';
import '../design/components/app_card.dart';
import '../design/tokens.dart';
import '../download/download_channel.dart';
import '../download/download_format.dart';
import '../download/download_providers.dart';
import '../download/download_task.dart';
import '../download/install_gate.dart';
import '../models/version_info.dart';
import '../pages/page_bar.dart';
import 'update_download.dart';
import 'update_package.dart';
import 'version_check.dart';

/// 强制更新阻断页：只有「立即更新 / 安装」可用，返回键被 PopScope 拦下。
///
/// 首页、深链与通知跳转在闸门层已经清栈；安装完成后新版本不再触发阻断。
class ForceUpdatePage extends ConsumerStatefulWidget {
  const ForceUpdatePage({super.key, this.initial});

  /// 启动检查已经拿到的版本信息；null 时进页面自己再请求一次。
  final VersionInfo? initial;

  @override
  ConsumerState<ForceUpdatePage> createState() => _ForceUpdatePageState();
}

class _ForceUpdatePageState extends ConsumerState<ForceUpdatePage> {
  VersionInfo? _info;
  UpdateChoice? _choice;
  DownloadTask? _task;
  int? _taskId;
  Timer? _timer;
  bool _checking = false;
  bool _busy = false;
  bool _verifying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    // 服务端版本比当前新才直接用；旧数据不拿来下载，进页面重新取。
    if (initial != null &&
        isNewerVersion(latest: initial.version, current: appVersionName)) {
      _setInfo(initial);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _setInfo(VersionInfo info) {
    _info = info;
    _choice = chooseUpdatePackage(info);
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final info = await ref.read(fenglingApiProvider).version();
      if (!mounted) return;
      setState(() {
        _setInfo(info);
        if (!isNewerVersion(latest: info.version, current: appVersionName)) {
          _error = '服务端还没有可用的更新包。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = messageOf(error));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _update() async {
    final task = _task;
    if (task != null && task.status == DownloadStatus.done) {
      await _install(task);
      return;
    }
    if (_busy || (task?.isActive ?? false)) return;

    var info = _info;
    if (info == null) {
      await _check();
      info = _info;
    }
    if (info == null || !mounted) return;
    final choice = _choice ?? chooseUpdatePackage(info);
    if (!choice.hasUrl) {
      setState(
        () => _error = choice.unsupported
            ? '$unsupportedAbiTitle，请到 GitHub Releases 手动下载。'
            : '服务端还没有配置安装包地址。',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await enqueueUpdateDownload(ref, info, choice);
      if (!mounted) return;
      setState(() => _taskId = id);
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
      await _poll();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = messageOf(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _poll() async {
    final id = _taskId;
    if (id == null) return;
    final controller = ref.read(downloadControllerProvider);
    await controller.refresh(silent: true);
    if (!mounted) return;
    DownloadTask? task;
    for (final item in controller.tasks) {
      if (item.id == id) {
        task = item;
        break;
      }
    }
    if (task == null) return;
    setState(() => _task = task);
    if (task.status == DownloadStatus.done && !_verifying) {
      _timer?.cancel();
      await _verify(task);
    } else if (task.status == DownloadStatus.failed) {
      _timer?.cancel();
      final reason = task.error.trim();
      setState(() => _error = reason.isEmpty ? '下载失败，请重试。' : reason);
    }
  }

  Future<void> _verify(DownloadTask task) async {
    final expected = _choice?.sha256;
    if (expected == null) {
      await _install(task);
      return;
    }
    setState(() => _verifying = true);
    String actual;
    try {
      actual = await sha256OfFile(task.filePath);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _task = null;
        _taskId = null;
        _error = '无法读取下载的安装包，请重试。';
      });
      return;
    }
    if (!mounted) return;
    if (!sha256Matches(actual: actual, expected: expected)) {
      await ref.read(downloadControllerProvider).remove(task);
      await deleteDownloadedFile(task.filePath);
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _task = null;
        _taskId = null;
        _error = checksumMismatchMessage;
      });
      return;
    }
    setState(() => _verifying = false);
    await _install(task);
  }

  Future<void> _install(DownloadTask task) async {
    final controller = ref.read(downloadControllerProvider);
    try {
      final gate = await controller.installGate(task);
      if (!mounted) return;
      switch (gate) {
        case InstallGate.notReady:
          setState(() => _error = '下载还没有完成。');
          return;
        case InstallGate.needPermission:
          setState(() => _error = '需要允许「安装未知应用」。开启后回到这里再点一次。');
          await controller.openInstallSettings();
          return;
        case InstallGate.ready:
          break;
      }
      final outcome = await controller.install(task);
      if (!mounted) return;
      if (outcome.status == InstallStatus.needPermission) {
        setState(() => _error = '需要允许「安装未知应用」。开启后回到这里再点一次。');
        await controller.openInstallSettings();
        return;
      }
      if (!outcome.ok) {
        setState(
          () => _error = outcome.message.isEmpty
              ? '系统没有打开安装界面。'
              : outcome.message,
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = messageOf(error));
    }
  }

  String get _buttonLabel {
    if (_checking) return '正在获取更新…';
    if (_verifying) return '正在校验安装包…';
    final task = _task;
    if (task != null) {
      switch (task.status) {
        case DownloadStatus.pending:
        case DownloadStatus.running:
          return task.totalBytes > 0
              ? '下载中 ${(task.progress * 100).round()}%'
              : '下载中…';
        case DownloadStatus.paused:
          return '继续更新';
        case DownloadStatus.done:
          return '安装更新';
        case DownloadStatus.failed:
          return '重新下载';
      }
    }
    return _busy ? '正在准备…' : '立即更新';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final info = _info;
    final choice = _choice;
    final task = _task;
    final taskActive = task?.isActive ?? false;
    final downloaded = task != null && task.status == DownloadStatus.done;
    final canPress = !_checking && !_busy && !taskActive && !_verifying;
    final progressValue = task == null
        ? null
        : task.status == DownloadStatus.pending
        ? null
        : task.totalBytes > 0
        ? task.progress
        : task.status == DownloadStatus.running
        ? null
        : 0.0;
    VoidCallback? action;
    if (canPress) {
      action = downloaded ? () => _install(task!) : _update;
    }
    return PopScope(
      // 强更页不接受任何返回：系统返回键在这里被吞掉，只能更新或退到桌面。
      canPop: false,
      child: prism.PrismScaffold(
        bar: PageBar(title: ServerConfig.displayName),
        body: PageBody(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            children: [
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  padding: const EdgeInsets.all(12),
                  decoration: ShapeDecoration(
                    color: prism.SurfaceScope.of(context).next.colorOf(scheme),
                    shape: prism.AppShape.xl.copyWith(
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: Image.asset('assets/app_icon.webp'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                '需要更新后才能继续使用',
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.title1
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '当前版本 v$appVersionName',
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info == null ? '正在获取最新版本…' : '新版本 v${info.version}',
                      style: prism.AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                    if (info != null && choice != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        updateSummaryOf(info, choice),
                        style: prism.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (info != null && info.updateLog.trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        info.updateLog.trim(),
                        style: prism.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ],
                ),
              ),
              if (task != null) ...[
                const SizedBox(height: AppSpacing.lg),
                prism.LinearProgressIndicator(
                  value: progressValue,
                  minHeight: 6,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _progressLine(task),
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: prism.FilledButton(
                  onPressed: action,
                  child: Text(_buttonLabel),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '更新完成并重新打开后即可继续使用。',
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _progressLine(DownloadTask task) {
    final speed = ref
        .read(downloadControllerProvider)
        .speedOf(task.id);
    final rate = formatSpeed(speed);
    switch (task.status) {
      case DownloadStatus.pending:
        return '等待下载…';
      case DownloadStatus.running:
        return rate.isEmpty
            ? progressLabel(task)
            : '${progressLabel(task)} · $rate';
      case DownloadStatus.paused:
        return '已暂停，继续会重新下载';
      case DownloadStatus.done:
        return '下载完成，正在安装…';
      case DownloadStatus.failed:
        return '下载失败';
    }
  }
}
