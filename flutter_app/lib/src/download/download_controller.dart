import 'dart:async';

import 'package:flutter/foundation.dart';

import 'download_channel.dart';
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

  List<DownloadTask> tasks = const [];
  bool loading = false;
  String? error;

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
        tasks = next;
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
  }) async {
    final id = await _platform.enqueue(
      url: url,
      fileName: fileName,
      mimeType: mimeType,
      title: title,
      referer: referer,
    );
    await refresh(silent: true);
    return id;
  }

  Future<void> pause(DownloadTask task) async {
    await _platform.pause(task.id);
    await refresh(silent: true);
  }

  Future<void> resume(DownloadTask task) async {
    await _platform.resume(task.id);
    await refresh(silent: true);
  }

  Future<void> cancel(DownloadTask task) async {
    await _platform.cancel(task.id);
    await refresh(silent: true);
  }

  Future<void> remove(DownloadTask task) async {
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
