import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:url_launcher/url_launcher.dart';

import '../browse/browse_providers.dart';
import '../browse/widgets/dialogs.dart';
import '../config/app_info.dart';
import '../config/server_config.dart';
import '../design/components/app_card.dart';
import '../design/components/settings_group.dart';
import '../design/tokens.dart';
import '../download/download_channel.dart';
import '../download/download_format.dart';
import '../download/download_providers.dart';
import '../download/download_task.dart';
import '../models/version_info.dart';
import '../update/update_package.dart';
import '../update/version_check.dart';
import 'download_center_page.dart';

/// 设置页「版本」区块：当前版本 + 检查更新 + 新版本下载。
///
/// 更新包走同一个下载中心（系统 DownloadManager），不在设置页自己下。
class VersionSection extends ConsumerStatefulWidget {
  const VersionSection({super.key, this.initial, this.autoCheck = false});

  /// 关于页已经把服务端版本取回来了，作为初值直接显示有没有新版。
  final VersionInfo? initial;

  /// 强更页没有「检查更新」可点，进页面就自动请求一次。
  final bool autoCheck;

  @override
  ConsumerState<VersionSection> createState() => _VersionSectionState();
}

class _VersionSectionState extends ConsumerState<VersionSection> {
  bool _checking = false;
  bool _downloading = false;
  String? _error;
  VersionInfo? _latest;
  Timer? _checksumTimer;

  @override
  void initState() {
    super.initState();
    _latest = widget.initial;
    if (widget.autoCheck) {
      Future.microtask(() {
        if (mounted) _check();
      });
    }
  }

  @override
  void dispose() {
    _checksumTimer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final info = await ref.read(fenglingApiProvider).version();
      if (!mounted) return;
      setState(() => _latest = info);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = messageOf(error));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download(VersionInfo info) async {
    final choice = chooseUpdatePackage(info);
    if (choice.unsupported) {
      final open = await confirmDialog(
        context,
        title: unsupportedAbiTitle,
        message: unsupportedAbiMessage,
        confirmLabel: '去 GitHub',
      );
      if (open) await _openGithubReleases();
      return;
    }
    final uri = Uri.tryParse(choice.url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        choice.url.isEmpty) {
      await showMessage(
        context,
        title: '没有下载地址',
        message: '服务端还没有配置安装包地址，可以先到官网或 GitHub 下载。',
      );
      return;
    }
    setState(() => _downloading = true);
    try {
      final fileName = _fileNameFor(uri, info.version);
      final id = await ref
          .read(downloadControllerProvider)
          .enqueue(
            url: choice.url,
            fileName: fileName,
            mimeType: fileName.toLowerCase().endsWith('.apk')
                ? 'application/vnd.android.package-archive'
                : '',
            title: '${ServerConfig.displayName} ${info.version}',
          );
      if (choice.sha256 != null && mounted) {
        _watchChecksum(id, choice.sha256!);
      }
      if (!mounted) return;
      await showMessage(
        context,
        title: '已加入下载中心',
        message: '安装包在后台下载，完成后在下载中心点「安装」。',
      );
      if (!mounted) return;
      await prism.BaseNavigator.push(context, const DownloadCenterPage());
    } catch (error) {
      if (!mounted) return;
      await showMessage(context, title: '下载失败', message: messageOf(error));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _openGithubReleases() async {
    final uri = Uri.tryParse(githubReleasesUrl);
    if (uri != null) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
    if (!mounted) return;
    await showMessage(
      context,
      title: '没有应用能打开',
      message: '可以复制链接到浏览器打开：$githubReleasesUrl',
    );
  }

  /// 系统 DownloadManager 没有给 Dart 的完成数据，只能轮询任务列表；
  /// 30 分钟还没完成就放弃（下载中心仍会继续，安装前由用户自己判断）。
  void _watchChecksum(int id, String expected) {
    _checksumTimer?.cancel();
    final deadline = DateTime.now().add(const Duration(minutes: 30));
    _checksumTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final controller = ref.read(downloadControllerProvider);
      await controller.refresh(silent: true);
      if (!mounted) {
        timer.cancel();
        return;
      }
      DownloadTask? task;
      for (final item in controller.tasks) {
        if (item.id == id) {
          task = item;
          break;
        }
      }
      if (task == null) {
        if (DateTime.now().isAfter(deadline)) timer.cancel();
        return;
      }
      if (task.status == DownloadStatus.failed) {
        timer.cancel();
        return;
      }
      if (task.status != DownloadStatus.done) {
        if (DateTime.now().isAfter(deadline)) timer.cancel();
        return;
      }
      timer.cancel();
      await _verifyChecksum(task, expected);
    });
  }

  Future<void> _verifyChecksum(DownloadTask task, String expected) async {
    String actual;
    try {
      actual = await sha256OfFile(task.filePath);
    } catch (_) {
      if (!mounted) return;
      await showMessage(
        context,
        title: '安装包校验失败',
        message: '无法读取下载的安装包，请到下载中心重新下载。',
      );
      return;
    }
    if (sha256Matches(actual: actual, expected: expected)) return;
    if (!mounted) return;
    // remove() 删系统记录；再显式删文件，部分 ROM 的 remove 不会删已完成的文件。
    await ref.read(downloadControllerProvider).remove(task);
    await deleteDownloadedFile(task.filePath);
    if (!mounted) return;
    await showMessage(
      context,
      title: '安装包校验失败',
      message: checksumMismatchMessage,
    );
  }

  static String _fileNameFor(Uri uri, String version) {
    final last = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    if (last.toLowerCase().endsWith('.apk')) return last;
    return 'fengling-$version.apk';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final latest = _latest;
    final hasUpdate =
        latest != null &&
        isNewerVersion(latest: latest.version, current: appVersionName);
    final choice = latest == null ? null : chooseUpdatePackage(latest);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '检查更新',
                      style: prism.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: scheme.onSurface),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      '从服务端获取最新版本与更新日志',
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              prism.TonalButton(
                label: _checking ? '检查中…' : '检查更新',
                size: prism.TonalButtonSize.compact,
                onPressed: _checking ? null : _check,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              _error!,
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.error),
            ),
          ],
          if (latest != null && !hasUpdate) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '已是最新版本',
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (latest != null && hasUpdate) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              '发现新版本 ${latest.version}',
              style: prism.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              _summaryOf(latest, choice!),
              style: prism.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            if (choice.unsupported) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                unsupportedAbiTitle,
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.error),
              ),
            ],
            if (latest.updateLog.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                latest.updateLog.trim(),
                style: prism.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurface),
              ),
            ],
            if (latest.forceUpdate == 1) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '这个版本要求更新后继续使用。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (choice.unsupported)
              prism.TonalButton(
                label: '去 GitHub 下载',
                size: prism.TonalButtonSize.compact,
                onPressed: _openGithubReleases,
              )
            else
              prism.TonalButton(
                label: _downloading ? '正在加入…' : '下载',
                size: prism.TonalButtonSize.compact,
                onPressed: _downloading ? null : () => _download(latest),
              ),
          ],
        ],
      ),
    );
  }

  static String _summaryOf(VersionInfo info, UpdateChoice choice) {
    final parts = <String>[];
    final sizeBytes = choice.sizeBytes;
    final sizeMb = info.sizeMb;
    if (sizeBytes != null && sizeBytes > 0) {
      parts.add(formatBytes(sizeBytes));
    } else if (sizeMb != null && sizeMb > 0) {
      parts.add(formatBytes((sizeMb * 1024 * 1024).round()));
    }
    final date = info.releaseDate?.trim() ?? '';
    if (date.isNotEmpty) parts.add(date);
    return parts.isEmpty ? '有可用更新' : parts.join(' · ');
  }
}

/// 设置页「存储」行：只读展示图片缓存与下载文件占用，点一下重新计算；
/// 清空缓存是危险操作，入口在设置页的「危险操作」分区。
class StorageSection extends ConsumerStatefulWidget {
  const StorageSection({super.key});

  @override
  ConsumerState<StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends ConsumerState<StorageSection> {
  StorageUsage? _usage;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final usage = await ref.read(downloadControllerProvider).storage();
      if (!mounted) return;
      setState(() => _usage = usage);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = messageOf(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    // 一行说完：用量放右侧值位，不在行下面加说明。
    final value = _loading
        ? '计算中…'
        : _error != null
        ? '读取失败'
        : usage == null
        ? '点击计算'
        : '${formatBytes(usage.cacheBytes + usage.downloadBytes)}';
    return SettingsRow(
      icon: CupertinoIcons.folder,
      title: '存储占用',
      value: value,
      onTap: _loading ? null : _load,
    );
  }
}

/// 清空图片磁盘缓存：设置页的危险操作与存储行共用同一段确认文案。
Future<void> clearImageCache(BuildContext context) async {
  final ok = await confirmDialog(
    context,
    title: '清空缓存',
    message: '会清掉图片磁盘缓存并释放内存里的图片；下载的文件不受影响，'
        '请在下载中心单独删除。',
    confirmLabel: '清空',
  );
  if (!ok || !context.mounted) return;
  try {
    await DefaultCacheManager().emptyCache();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    if (!context.mounted) return;
    await showMessage(context, title: '已清空', message: '图片缓存已清空。');
  } catch (error) {
    if (!context.mounted) return;
    await showMessage(context, title: '清理失败', message: messageOf(error));
  }
}
