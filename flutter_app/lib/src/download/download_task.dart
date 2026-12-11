import '../network/json_convert.dart';

/// 下载状态。原生侧把 DownloadManager 的 STATUS_* 折成这五个字符串，
/// 旧版记录里的枚举名也映射到这里；未知状态一律按失败处理，不让列表卡在
/// 「看起来在下载」的假状态上。
enum DownloadStatus { pending, running, paused, done, failed }

DownloadStatus downloadStatusOf(Object? raw) {
  switch (JsonConvert.asString(raw).trim().toLowerCase()) {
    case 'pending':
      return DownloadStatus.pending;
    case 'running':
      return DownloadStatus.running;
    case 'paused':
      return DownloadStatus.paused;
    case 'done':
      return DownloadStatus.done;
    default:
      return DownloadStatus.failed;
  }
}

/// 一个下载任务，字段与原生 `fengling/download` 返回的 map 一一对应。
///
/// [legacy] 表示这条记录来自旧版 Kotlin 客户端的 `fengling_downloads`，
/// 只读展示：不能暂停/继续/删除，但文件还在时仍可安装。
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.fileName,
    required this.url,
    required this.mimeType,
    required this.totalBytes,
    required this.downloadedBytes,
    required this.status,
    required this.error,
    required this.filePath,
    required this.createdAt,
    required this.legacy,
  });

  final int id;
  final String fileName;
  final String url;
  final String mimeType;
  final int totalBytes;
  final int downloadedBytes;
  final DownloadStatus status;

  /// 失败原因（原生已翻成中文，不含 URL）。
  final String error;

  /// 完成后的绝对路径；未完成或文件被清理时为空。
  final String filePath;

  /// 毫秒时间戳；旧版记录用它排序。
  final int createdAt;

  final bool legacy;

  bool get isActive =>
      status == DownloadStatus.pending || status == DownloadStatus.running;

  bool get isApk =>
      mimeType.toLowerCase() == 'application/vnd.android.package-archive' ||
      fileName.toLowerCase().endsWith('.apk');

  /// 总大小未知时返回 0，进度条退化成不确定态。
  double get progress {
    if (totalBytes <= 0) return 0;
    final ratio = downloadedBytes / totalBytes;
    return ratio.isNaN ? 0 : ratio.clamp(0, 1).toDouble();
  }

  /// 暂停只是本地状态：系统 DownloadManager 没有公开的 pause API，
  /// 页面「暂停」= 停止任务并记住这一条，「继续」= 用同一 URL 重新入队。
  DownloadTask asPaused() => DownloadTask(
    id: id,
    fileName: fileName,
    url: url,
    mimeType: mimeType,
    totalBytes: totalBytes,
    downloadedBytes: downloadedBytes,
    status: DownloadStatus.paused,
    error: '',
    filePath: '',
    createdAt: createdAt,
    legacy: legacy,
  );

  /// 列表排序键：进行中在前，其余按时间倒序。
  int get sortRank => switch (status) {
    DownloadStatus.running => 0,
    DownloadStatus.pending => 1,
    DownloadStatus.paused => 2,
    DownloadStatus.failed => 3,
    DownloadStatus.done => 4,
  };

  /// 容错解析：单条坏数据只丢这一条，不影响整页。
  static DownloadTask? tryParse(Object? raw) {
    final map = JsonConvert.asMap(raw);
    if (map == null) return null;
    final id = JsonConvert.asInt(map['id']);
    final fileName = JsonConvert.asString(map['fileName']).trim();
    if (id == null || id == 0 || fileName.isEmpty) return null;
    return DownloadTask(
      id: id,
      fileName: fileName,
      url: JsonConvert.asString(map['url']),
      mimeType: JsonConvert.asString(map['mimeType']),
      totalBytes: JsonConvert.intOr(map['totalBytes']),
      downloadedBytes: JsonConvert.intOr(map['downloadedBytes']),
      status: downloadStatusOf(map['status']),
      error: JsonConvert.asString(map['error']),
      filePath: JsonConvert.asString(map['filePath']),
      createdAt: JsonConvert.intOr(map['createdAt']),
      legacy: JsonConvert.asBool(map['legacy']),
    );
  }

  /// 原生列表 -> 任务列表；按 [sortTasks] 排序。
  static List<DownloadTask> parseList(Object? raw) {
    if (raw is! List) return const [];
    final tasks = <DownloadTask>[];
    for (final item in raw) {
      final task = tryParse(item);
      if (task != null) tasks.add(task);
    }
    return sortTasks(tasks);
  }
}

/// 进行中在前，其余按时间倒序；列表与控制器共用同一套顺序。
List<DownloadTask> sortTasks(List<DownloadTask> tasks) {
  tasks.sort((a, b) {
    final rank = a.sortRank.compareTo(b.sortRank);
    if (rank != 0) return rank;
    return b.createdAt.compareTo(a.createdAt);
  });
  return tasks;
}

/// 同一秒内轮询两次也能算速度：负数差值与 0 间隔都返回 0。
int speedBytesPerSecond({
  required int previousBytes,
  required int currentBytes,
  required int elapsedMs,
}) {
  if (elapsedMs <= 0) return 0;
  final delta = currentBytes - previousBytes;
  if (delta <= 0) return 0;
  return (delta * 1000 / elapsedMs).round();
}
