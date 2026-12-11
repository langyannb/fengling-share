import 'download_task.dart';

/// 字节数 -> 人话（1024 进制）。列表里 `0 B`、`1.0 KB`、`12.3 MB` 三档足够。
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  if (unit == 0) return '$bytes B';
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

String formatSpeed(int bytesPerSecond) {
  if (bytesPerSecond <= 0) return '';
  return '${formatBytes(bytesPerSecond)}/s';
}

/// 进度文案：总大小未知时只报已下载，绝不显示 0%。
String progressLabel(DownloadTask task) {
  if (task.status == DownloadStatus.done) {
    return task.totalBytes > 0
        ? formatBytes(task.totalBytes)
        : formatBytes(task.downloadedBytes);
  }
  if (task.totalBytes <= 0) return formatBytes(task.downloadedBytes);
  final percent = (task.progress * 100).floor();
  return '$percent% · ${formatBytes(task.downloadedBytes)} / '
      '${formatBytes(task.totalBytes)}';
}

String statusLabel(DownloadTask task) => switch (task.status) {
  DownloadStatus.pending => '等待中',
  DownloadStatus.running => '下载中',
  DownloadStatus.paused => '已暂停',
  DownloadStatus.done => task.legacy ? '已完成（旧版记录）' : '已完成',
  DownloadStatus.failed => task.error.isEmpty ? '下载失败' : '失败：${task.error}',
};

/// 下载中心的四种页面态。抽成纯函数，空列表态不用起 widget 就能测。
enum DownloadListState { loading, error, empty, list }

DownloadListState downloadListState({
  required bool loading,
  required String? error,
  required List<DownloadTask> tasks,
}) {
  if (tasks.isNotEmpty) return DownloadListState.list;
  if (error != null) return DownloadListState.error;
  if (loading) return DownloadListState.loading;
  return DownloadListState.empty;
}
