import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/download_format.dart';
import 'package:fengling_share/src/download/download_task.dart';
import 'package:fengling_share/src/download/install_gate.dart';

DownloadTask _task({
  DownloadStatus status = DownloadStatus.done,
  int totalBytes = 0,
  int downloadedBytes = 0,
  String filePath = '/tmp/a.apk',
  String error = '',
  bool legacy = false,
}) => DownloadTask(
  id: 1,
  fileName: 'a.apk',
  url: 'https://example.test/a.apk',
  mimeType: 'application/vnd.android.package-archive',
  totalBytes: totalBytes,
  downloadedBytes: downloadedBytes,
  status: status,
  error: error,
  filePath: filePath,
  createdAt: 0,
  legacy: legacy,
);

void main() {
  group('字节格式化', () {
    test('B/KB/MB/GB 三档与 1024 进制', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(1024 * 1024 * 12), '12.0 MB');
      expect(formatBytes(1024 * 1024 * 1024 * 2), '2.0 GB');
      expect(formatBytes(-1), '0 B');
    });

    test('速度为 0 时不显示', () {
      expect(formatSpeed(0), '');
      expect(formatSpeed(-5), '');
      expect(formatSpeed(2048), '2.0 KB/s');
    });
  });

  group('进度文案', () {
    test('总大小未知只报已下载，不显示 0%', () {
      final task = _task(
        status: DownloadStatus.running,
        totalBytes: 0,
        downloadedBytes: 2048,
      );
      expect(progressLabel(task), '2.0 KB');
    });

    test('已知总大小显示百分比与两段大小', () {
      final task = _task(
        status: DownloadStatus.running,
        totalBytes: 1000,
        downloadedBytes: 450,
      );
      expect(progressLabel(task), '45% · 450 B / 1000 B');
    });

    test('完成后只显示总大小', () {
      expect(
        progressLabel(_task(totalBytes: 2048, downloadedBytes: 2048)),
        '2.0 KB',
      );
    });
  });

  group('状态文案', () {
    test('五种状态', () {
      expect(statusLabel(_task(status: DownloadStatus.pending)), '等待中');
      expect(statusLabel(_task(status: DownloadStatus.running)), '下载中');
      expect(statusLabel(_task(status: DownloadStatus.paused)), '已暂停');
      expect(statusLabel(_task(status: DownloadStatus.done)), '已完成');
      expect(statusLabel(_task(status: DownloadStatus.failed)), '下载失败');
    });

    test('失败带原因，旧版记录有标记', () {
      expect(
        statusLabel(_task(status: DownloadStatus.failed, error: '网络中断')),
        '失败：网络中断',
      );
      expect(
        statusLabel(_task(status: DownloadStatus.done, legacy: true)),
        '已完成（旧版记录）',
      );
    });
  });

  group('页面态', () {
    test('有任务时永远是列表态', () {
      expect(
        downloadListState(
          loading: true,
          error: 'x',
          tasks: [_task(status: DownloadStatus.running)],
        ),
        DownloadListState.list,
      );
    });

    test('空列表按 错误 > 加载中 > 空态 的顺序', () {
      expect(
        downloadListState(loading: true, error: 'boom', tasks: const []),
        DownloadListState.error,
      );
      expect(
        downloadListState(loading: true, error: null, tasks: const []),
        DownloadListState.loading,
      );
      expect(
        downloadListState(loading: false, error: null, tasks: const []),
        DownloadListState.empty,
      );
    });
  });

  group('安装前置条件', () {
    test('没下完或没有文件都不能装', () {
      expect(
        installGateFor(
          task: _task(status: DownloadStatus.running),
          canInstall: true,
        ),
        InstallGate.notReady,
      );
      expect(
        installGateFor(
          task: _task(status: DownloadStatus.done, filePath: ''),
          canInstall: true,
        ),
        InstallGate.notReady,
      );
      expect(
        installGateFor(task: null, canInstall: true),
        InstallGate.notReady,
      );
    });

    test('缺「未知来源」权限时要求去设置', () {
      expect(
        installGateFor(task: _task(), canInstall: false),
        InstallGate.needPermission,
      );
    });

    test('完成 + 文件在 + 有权限才 ready', () {
      expect(
        installGateFor(task: _task(), canInstall: true),
        InstallGate.ready,
      );
    });

    test('旧版记录只要文件还在也能装', () {
      expect(
        installGateFor(task: _task(legacy: true), canInstall: true),
        InstallGate.ready,
      );
    });
  });
}
