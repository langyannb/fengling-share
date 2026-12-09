import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../browse/widgets/dialogs.dart';
import '../design/components/app_card.dart';
import '../design/components/states.dart';
import '../design/tokens.dart';
import '../download/download_channel.dart';
import '../download/download_controller.dart';
import '../download/download_file_kind.dart';
import '../download/download_format.dart';
import '../download/download_providers.dart';
import '../download/download_task.dart';
import '../download/install_gate.dart';
import '../download/local_image_viewer.dart';
import 'page_bar.dart';
import 'video_player_page.dart';

/// 下载中心：系统 DownloadManager 的任务列表 + 打开文件 + 安装。
///
/// 任务由原生持有，页面只轮询；离开页面停止轮询，不常驻后台。
class DownloadCenterPage extends ConsumerStatefulWidget {
  const DownloadCenterPage({super.key});

  @override
  ConsumerState<DownloadCenterPage> createState() => _DownloadCenterPageState();
}

class _DownloadCenterPageState extends ConsumerState<DownloadCenterPage> {
  late final DownloadController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(downloadControllerProvider);
    _controller.startPolling();
  }

  @override
  void dispose() {
    _controller.stopPolling();
    super.dispose();
  }

  Future<void> _guard(
    Future<void> Function() action, {
    String title = '操作失败',
  }) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: title, message: messageOf(error));
    }
  }

  Future<void> _delete(DownloadTask task) async {
    final finished = task.status == DownloadStatus.done;
    if (finished) {
      final ok = await confirmDialog(
        context,
        title: '删除任务',
        message: '会同时删掉已下载的文件，之后要重新下载。',
        confirmLabel: '删除',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await _guard(() => _controller.remove(task), title: '删除失败');
  }

  Future<void> _cancel(DownloadTask task) =>
      _guard(() => _controller.cancel(task), title: '取消失败');

  /// 已完成的任务按类型分流：图片进内置看图，视频进内置播放器，
  /// 其余交给系统「打开方式」。APK 仍走安装流程。
  Future<void> _open(DownloadTask task) async {
    final kind = downloadFileKindOf(
      mimeType: task.mimeType,
      fileName: task.fileName,
    );
    switch (kind) {
      case DownloadFileKind.image:
        final images = [
          for (final other in _controller.tasks)
            if (other.status == DownloadStatus.done &&
                other.filePath.isNotEmpty &&
                downloadFileKindOf(
                      mimeType: other.mimeType,
                      fileName: other.fileName,
                    ) ==
                    DownloadFileKind.image)
              other.filePath,
        ];
        final index = images.indexOf(task.filePath);
        await LocalImageViewer.open(
          context,
          paths: index < 0 ? [task.filePath] : images,
          index: index < 0 ? 0 : index,
        );
      case DownloadFileKind.video:
        await prism.BaseNavigator.push(
          context,
          VideoPlayerPage(file: File(task.filePath), title: task.fileName),
        );
      case DownloadFileKind.apk:
        await _install(task);
      case DownloadFileKind.archive:
      case DownloadFileKind.document:
      case DownloadFileKind.other:
        await _openExternal(task);
    }
  }

  Future<void> _openExternal(DownloadTask task) => _guard(() async {
    final opened = await _controller.open(task);
    if (!opened) {
      throw const DownloadException('系统里没有能打开它的应用，可以装一个解压或阅读工具再试。');
    }
  }, title: '打不开这个文件');

  Future<void> _install(DownloadTask task) async {
    final InstallGate gate;
    try {
      gate = await _controller.installGate(task);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '安装失败', message: messageOf(error));
      return;
    }
    if (!mounted) return;
    switch (gate) {
      case InstallGate.notReady:
        await showMessage(context, title: '还不能安装', message: '下载完成后才能安装这个文件。');
        return;
      case InstallGate.needPermission:
        await _askInstallPermission();
        return;
      case InstallGate.ready:
        break;
    }
    final InstallOutcome outcome;
    try {
      outcome = await _controller.install(task);
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '安装失败', message: messageOf(error));
      return;
    }
    if (!mounted) return;
    if (outcome.status == InstallStatus.needPermission) {
      await _askInstallPermission();
      return;
    }
    if (!outcome.ok) {
      await showMessage(
        context,
        title: '安装失败',
        message: outcome.message.isEmpty ? '系统没有打开安装界面。' : outcome.message,
      );
    }
  }

  Future<void> _askInstallPermission() async {
    final ok = await confirmDialog(
      context,
      title: '需要安装权限',
      message: '系统要求先允许风铃分享「安装未知应用」。开启后回到这里再点一次安装。',
      confirmLabel: '去设置',
    );
    if (!ok || !mounted) return;
    await _guard(() => _controller.openInstallSettings(), title: '打不开设置');
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(downloadControllerProvider);
    final state = downloadListState(
      loading: controller.loading,
      error: controller.error,
      tasks: controller.tasks,
    );
    return prism.PrismScaffold(
      bar: PageBar(title: '下载中心', leading: PageBar.back(context)),
      body: PageBody(
        child: switch (state) {
          DownloadListState.loading => const _DownloadSkeleton(),
          DownloadListState.error => ErrorState(
            message: controller.error ?? '下载列表加载失败',
            onRetry: () => controller.refresh(),
          ),
          DownloadListState.empty => const EmptyState(
            label: '还没有下载任务',
            description: '详情页的 APK 直链与版本更新会出现在这里。',
          ),
          DownloadListState.list => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xl,
            ),
            children: [
              for (final task in controller.tasks)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.card),
                  child: _DownloadCard(
                    task: task,
                    speed: controller.speedOf(task.id),
                    onPause: () =>
                        _guard(() => controller.pause(task), title: '暂停失败'),
                    onResume: () =>
                        _guard(() => controller.resume(task), title: '继续失败'),
                    onCancel: () => _cancel(task),
                    onDelete: () => _delete(task),
                    onInstall: () => _install(task),
                    onOpen: () => _open(task),
                    onOpenExternal: () => _openExternal(task),
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '下载由系统 DownloadManager 完成；暂停会停掉任务，继续会从 0 重新下载'
                '（系统不提供断点续传）。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: prism.Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
              ),
            ],
          ),
        },
      ),
    );
  }
}

class _DownloadCard extends StatelessWidget {
  const _DownloadCard({
    required this.task,
    required this.speed,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onDelete,
    required this.onInstall,
    required this.onOpen,
    required this.onOpenExternal,
  });

  final DownloadTask task;
  final int speed;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onDelete;
  final VoidCallback onInstall;

  /// 查看/播放/安装，按类型由页面分流。
  final VoidCallback onOpen;

  /// 交给系统「打开方式」（压缩包、文档、图片/视频换一个应用看）。
  final VoidCallback onOpenExternal;

  DownloadFileKind get _kind =>
      downloadFileKindOf(mimeType: task.mimeType, fileName: task.fileName);

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final showProgress = task.status != DownloadStatus.done;
    final card = AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (task.status == DownloadStatus.done &&
                  task.filePath.isNotEmpty) ...[
                _leading(context),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Text(
                  task.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              if (task.legacy)
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.xs),
                  child: Text(
                    '旧版记录',
                    style: prism.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.primary),
                  ),
                ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: AppSpacing.sm),
            prism.LinearProgressIndicator(value: _progressValue, minHeight: 4),
          ],
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  _statusLine(task, speed),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              ..._actions(context),
            ],
          ),
        ],
      ),
    );
    // 长按菜单只给已完成的任务：进行中的操作（暂停/取消）已经在行尾。
    if (task.status != DownloadStatus.done) return card;
    return prism.ContextMenuRegion(
      menuBuilder: (context) => _menu(),
      child: card,
    );
  }

  /// 图片用实际缩略（按 2 倍宽解码，不解原图），其余类型用类型图标。
  Widget _leading(BuildContext context) {
    const side = 44.0;
    final scheme = prism.Theme.of(context).colorScheme;
    final icon = Container(
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(_iconOf(_kind), size: 22, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: AppRadii.circular(AppRadii.sm),
      child: SizedBox(
        width: side,
        height: side,
        child: _kind == DownloadFileKind.image
            ? Image.file(
                File(task.filePath),
                width: side,
                height: side,
                fit: BoxFit.cover,
                cacheWidth: (side * 2).round(),
                errorBuilder: (context, _, _) => icon,
              )
            : icon,
      ),
    );
  }

  static IconData _iconOf(DownloadFileKind kind) => switch (kind) {
    DownloadFileKind.image => CupertinoIcons.photo,
    DownloadFileKind.video => CupertinoIcons.play_rectangle_fill,
    DownloadFileKind.archive => CupertinoIcons.archivebox_fill,
    DownloadFileKind.document => CupertinoIcons.doc_text,
    DownloadFileKind.apk => CupertinoIcons.app_badge,
    DownloadFileKind.other => CupertinoIcons.doc,
  };

  static String _openLabel(DownloadFileKind kind) => switch (kind) {
    DownloadFileKind.image => '查看',
    DownloadFileKind.video => '播放',
    DownloadFileKind.apk => '安装',
    DownloadFileKind.archive ||
    DownloadFileKind.document ||
    DownloadFileKind.other => '用其他应用打开',
  };

  List<prism.PopupMenuItem> _menu() {
    final items = <prism.PopupMenuItem>[
      prism.PopupMenuItem(label: _openLabel(_kind), onPressed: onOpen),
    ];
    // 图片/视频的默认动作是内置查看/播放，长按里再给一条「用其他应用打开」。
    if (_kind == DownloadFileKind.image || _kind == DownloadFileKind.video) {
      items.add(
        prism.PopupMenuItem(label: '用其他应用打开', onPressed: onOpenExternal),
      );
    }
    if (!task.legacy) {
      items.add(
        prism.PopupMenuItem(label: '删除', danger: true, onPressed: onDelete),
      );
    }
    return items;
  }

  /// 排队中与「总大小未知的下载中」用不确定态；暂停/失败停在已知进度上。
  double? get _progressValue {
    if (task.status == DownloadStatus.pending) return null;
    if (task.totalBytes > 0) return task.progress;
    if (task.status == DownloadStatus.running) return null;
    return 0;
  }

  static String _statusLine(DownloadTask task, int speed) {
    final rate = formatSpeed(speed);
    switch (task.status) {
      case DownloadStatus.pending:
        return statusLabel(task);
      case DownloadStatus.running:
        return rate.isEmpty
            ? progressLabel(task)
            : '${progressLabel(task)} · $rate';
      case DownloadStatus.paused:
        return '${statusLabel(task)} · 继续会重新下载';
      case DownloadStatus.done:
        final bytes = task.totalBytes > 0
            ? task.totalBytes
            : task.downloadedBytes;
        return '${statusLabel(task)} · ${formatBytes(bytes)}';
      case DownloadStatus.failed:
        return statusLabel(task);
    }
  }

  List<Widget> _actions(BuildContext context) {
    if (task.legacy) {
      // 旧版记录只读：文件还在时允许打开/安装，其余操作留给旧数据自己。
      if (task.status != DownloadStatus.done) return const [];
      return [
        prism.TonalButton(
          label: _openLabel(_kind),
          size: prism.TonalButtonSize.compact,
          onPressed: _kind == DownloadFileKind.apk ? onInstall : onOpen,
        ),
      ];
    }
    final secondary = <Widget>[];
    final primary = <Widget>[];
    final status = task.status;
    if (status == DownloadStatus.pending) {
      secondary.add(_link(context, '取消', onCancel));
    } else if (status == DownloadStatus.running) {
      secondary.add(_link(context, '暂停', onPause));
      secondary.add(_link(context, '取消', onCancel));
    } else if (status == DownloadStatus.paused) {
      primary.add(
        prism.TonalButton(
          label: '继续',
          size: prism.TonalButtonSize.compact,
          onPressed: onResume,
        ),
      );
      secondary.add(_link(context, '取消', onCancel));
    } else if (status == DownloadStatus.failed) {
      primary.add(
        prism.TonalButton(
          label: '重试',
          size: prism.TonalButtonSize.compact,
          onPressed: onResume,
        ),
      );
      secondary.add(_link(context, '删除', onDelete, destructive: true));
    } else if (status == DownloadStatus.done) {
      primary.add(
        prism.TonalButton(
          label: _openLabel(_kind),
          size: prism.TonalButtonSize.compact,
          onPressed: _kind == DownloadFileKind.apk ? onInstall : onOpen,
        ),
      );
      secondary.add(_link(context, '删除', onDelete, destructive: true));
    }
    return [...primary, ...secondary];
  }

  Widget _link(
    BuildContext context,
    String label,
    VoidCallback onPressed, {
    bool destructive = false,
  }) {
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.TextButton(
      onPressed: onPressed,
      child: Text(
        label,
        style: prism.AppTextStyle.caption1
            .of(context)
            .copyWith(color: destructive ? scheme.error : scheme.primary),
      ),
    );
  }
}

class _DownloadSkeleton extends StatelessWidget {
  const _DownloadSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.page),
      children: const [
        prism.SkeletonPill(width: double.infinity, height: 88),
        SizedBox(height: AppSpacing.card),
        prism.SkeletonPill(width: double.infinity, height: 88),
        SizedBox(height: AppSpacing.card),
        prism.SkeletonText(width: 200),
      ],
    );
  }
}
