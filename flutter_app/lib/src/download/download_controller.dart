import 'dart:async';

import 'package:flutter/foundation.dart';

import 'download_channel.dart';
import 'download_file_kind.dart';
import 'download_task.dart';
import 'install_gate.dart';

/// 下载中心状态：列表轮询、速度、入队与任务操作。
///
/// 速度不进原生：每秒对比两次已下载字节即可，省一条原生接口。
/// 页面进入时 [startPolling]，离开时 [stopPolling]，后台不轮询。
class DownloadController extends ChangeNotifier {
  DownloadController(this._platform) {
    _platform.onComplete((_) => refresh(silent: true));
  }

  static const pollInterval = Duration(seconds: 1);

  final DownloadPlatform _platform;

  bool loading = false;
  String? error;

  /// 系统任务 + 本地暂停的任务（暂停记录只活在这个 controller 里，
  /// 进程重启后不保留：系统 DownloadManager 没有公开的 pause API）。
  final Map<int, DownloadTask> _paused = {};
  List<DownloadTask> _platformTasks = const [];

  List<DownloadTask> get tasks =>
      sortTasks([..._paused.values, ..._platformTasks]);

  final Map<int, int> _speeds = {};
  final Map<int, ({int bytes, int at})> _samples = {};

  Timer? _timer;
  bool _refreshing = false;
  bool _disposed = false;

  int speedOf(int id) => _speeds[id] ?? 0;

  void startPolling() {
    if (_disposed || _timer != null) return;
    _timer = Timer.periodic(pollInterval, (_) => refresh(silent: true));
    // 首次进入没有数据时先拉一次，页面立刻进骨架态而不是先闪一帧空态。
    if (tasks.isEmpty) refresh();
  }

  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed || _refreshing) return;
    _refreshing = true;
    if (!silent) {
      loading = true;
      error = null;
      _notify();
    }
    try {
      final next = await _platform.list();
      if (!_disposed) {
        _updateSpeeds(next);
        _platformTasks = next;
        // 系统里重新出现的 id 不再算本地暂停（正常不会发生）。
        final ids = {for (final task in next) task.id};
        _paused.removeWhere((id, _) => ids.contains(id));
        error = null;
      }
    } on DownloadException catch (failure) {
      if (!_disposed) error = failure.message;
    } catch (_) {
      if (!_disposed) error = '下载列表加载失败';
    } finally {
      _refreshing = false;
      if (!_disposed) {
        loading = false;
        _notify();
      }
    }
  }

  /// 入队并立刻刷新；失败抛 [DownloadException]，页面负责提示。
  Future<int> enqueue({
    required String url,
    required String fileName,
    String mimeType = '',
    String title = '',
    String referer = '',
    String cookie = '',
    String userAgent = '',
  }) async {
    final id = await _platform.enqueue(
      url: url,
      fileName: fileName,
      mimeType: mimeType,
      title: title,
      referer: referer,
      cookie: cookie,
      userAgent: userAgent,
    );
    await refresh(silent: true);
    return id;
  }

  /// 暂停 = 停掉系统任务 + 本地留一条记录。系统不提供断点，继续会从 0 开始。
  Future<void> pause(DownloadTask task) async {
    await _platform.remove(task.id);
    _paused[task.id] = task.asPaused();
    _notify();
    await refresh(silent: true);
  }

  /// 继续 = 用同一 URL 重新入队；失败时把暂停记录放回去，列表不会凭空少一条。
  Future<void> resume(DownloadTask task) async {
    final restored = _paused.remove(task.id);
    try {
      await _platform.remove(task.id);
      await enqueue(
        url: task.url,
        fileName: task.fileName,
        mimeType: task.mimeType,
      );
    } catch (_) {
      if (restored != null) _paused[task.id] = restored;
      rethrow;
    }
  }

  Future<void> cancel(DownloadTask task) async {
    if (_paused.remove(task.id) != null) {
      _notify();
      return;
    }
    await _platform.cancel(task.id);
    await refresh(silent: true);
  }

  Future<void> remove(DownloadTask task) async {
    if (_paused.remove(task.id) != null) {
      _notify();
      return;
    }
    await _platform.remove(task.id);
    await refresh(silent: true);
  }

  /// 安装前先查「未知来源」权限；缺权限时 [DownloadPlatform.openInstallSettings]
  /// 由页面调用，避免点一次安装就闪两次系统页。
  Future<InstallGate> installGate(DownloadTask? task) async {
    if (task == null ||
        task.status != DownloadStatus.done ||
        task.filePath.isEmpty) {
      return InstallGate.notReady;
    }
    return installGateFor(task: task, canInstall: await _platform.canInstall());
  }

  Future<InstallOutcome> install(DownloadTask task) =>
      _platform.install(task.id);

  /// 交给系统打开；解析 MIME 的顺序在 [openMimeTypeOf]。
  Future<bool> open(DownloadTask task) => _platform.open(
    task.id,
    mimeType: openMimeTypeOf(mimeType: task.mimeType, fileName: task.fileName),
    path: task.filePath,
  );

  Future<void> openInstallSettings() => _platform.openInstallSettings();

  Future<StorageUsage> storage() => _platform.storage();

  void _updateSpeeds(List<DownloadTask> next) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final running = {for (final task in next) task.id};
    _samples.removeWhere((id, _) => !running.contains(id));
    _speeds.removeWhere((id, _) => !running.contains(id));
    for (final task in next) {
      if (task.status != DownloadStatus.running) {
        _speeds.remove(task.id);
        _samples[task.id] = (bytes: task.downloadedBytes, at: now);
        continue;
      }
      final previous = _samples[task.id];
      if (previous != null) {
        _speeds[task.id] = speedBytesPerSecond(
          previousBytes: previous.bytes,
          currentBytes: task.downloadedBytes,
          elapsedMs: now - previous.at,
        );
      }
      _samples[task.id] = (bytes: task.downloadedBytes, at: now);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopPolling();
    _platform.onComplete(null);
    super.dispose();
  }
}
