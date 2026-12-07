import 'download_task.dart';

/// 安装前置条件。页面只认这三个结果，按钮文案与提示由页面决定。
enum InstallGate { ready, needPermission, notReady }

/// 能安装 = 任务已完成且文件还在 + 已允许安装未知应用。
///
/// 旧版记录（[DownloadTask.legacy]）文件还在时同样可以安装：那是同一个包名的
/// 外部私有目录，FileProvider 能分享出去。
InstallGate installGateFor({
  required DownloadTask? task,
  required bool canInstall,
}) {
  if (task == null ||
      task.status != DownloadStatus.done ||
      task.filePath.isEmpty) {
    return InstallGate.notReady;
  }
  if (!canInstall) return InstallGate.needPermission;
  return InstallGate.ready;
}
