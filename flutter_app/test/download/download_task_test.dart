import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/download_task.dart';

DownloadTask _task({
  int id = 1,
  String fileName = 'app.apk',
  String mimeType = 'application/vnd.android.package-archive',
  int totalBytes = 0,
  int downloadedBytes = 0,
  DownloadStatus status = DownloadStatus.running,
  String error = '',
  String filePath = '',
  int createdAt = 0,
  bool legacy = false,
}) => DownloadTask(
  id: id,
  fileName: fileName,
  url: 'https://example.test/app.apk',
  mimeType: mimeType,
  totalBytes: totalBytes,
  downloadedBytes: downloadedBytes,
  status: status,
  error: error,
  filePath: filePath,
  createdAt: createdAt,
  legacy: legacy,
);

void main() {
  group('状态映射', () {
    test('原生五个状态逐一对上', () {
      expect(downloadStatusOf('pending'), DownloadStatus.pending);
      expect(downloadStatusOf('running'), DownloadStatus.running);
      expect(downloadStatusOf('paused'), DownloadStatus.paused);
      expect(downloadStatusOf('done'), DownloadStatus.done);
      expect(downloadStatusOf('failed'), DownloadStatus.failed);
    });

    test('大小写与空格不敏感', () {
      expect(downloadStatusOf(' RUNNING '), DownloadStatus.running);
      expect(downloadStatusOf('Done'), DownloadStatus.done);
    });

    test('未知/空/null 一律按失败，不会假装在下载', () {
      expect(downloadStatusOf('unknown'), DownloadStatus.failed);
      expect(downloadStatusOf(''), DownloadStatus.failed);
      expect(downloadStatusOf(null), DownloadStatus.failed);
    });
  });

  group('解析', () {
    test('字段完整时逐项还原', () {
      final task = DownloadTask.tryParse({
        'id': 42,
        'fileName': 'a.apk',
        'url': 'https://example.test/a.apk',
        'mimeType': 'application/vnd.android.package-archive',
        'totalBytes': 100,
        'downloadedBytes': 25,
        'status': 'paused',
        'error': '',
        'filePath': '',
        'createdAt': 1700000000000,
        'legacy': false,
      });
      expect(task, isNotNull);
      expect(task!.id, 42);
      expect(task.progress, 0.25);
      expect(task.status, DownloadStatus.paused);
      expect(task.isApk, isTrue);
    });

    test('缺 id 或文件名的坏记录被丢弃', () {
      expect(DownloadTask.tryParse({'fileName': 'a.apk'}), isNull);
      expect(DownloadTask.tryParse({'id': 1}), isNull);
      expect(DownloadTask.tryParse('not a map'), isNull);
    });

    test('列表按进行中优先、再按时间倒序', () {
      final tasks = DownloadTask.parseList([
        {'id': 1, 'fileName': 'done.apk', 'status': 'done', 'createdAt': 100},
        {'id': 2, 'fileName': 'run.apk', 'status': 'running', 'createdAt': 50},
        {
          'id': 3,
          'fileName': 'paused.apk',
          'status': 'paused',
          'createdAt': 300,
        },
        {
          'id': 4,
          'fileName': 'run2.apk',
          'status': 'running',
          'createdAt': 200,
        },
        {'fileName': 'no-id.apk'},
      ]);
      expect(tasks.map((task) => task.id), [4, 2, 3, 1]);
    });

    test('非列表输入返回空列表', () {
      expect(DownloadTask.parseList(null), isEmpty);
      expect(DownloadTask.parseList('oops'), isEmpty);
    });
  });

  test('进度：总大小未知为 0，超出范围被夹住', () {
    expect(_task(totalBytes: 0, downloadedBytes: 10).progress, 0);
    expect(_task(totalBytes: 100, downloadedBytes: 200).progress, 1);
    expect(_task(totalBytes: 100, downloadedBytes: -5).progress, 0);
  });

  test('isApk 认 mime 也认后缀', () {
    expect(_task(fileName: 'x.apk', mimeType: '').isApk, isTrue);
    expect(_task(fileName: 'x.APK', mimeType: '').isApk, isTrue);
    expect(
      _task(fileName: 'x.zip', mimeType: 'application/zip').isApk,
      isFalse,
    );
  });

  group('速度', () {
    test('按两次采样差值折算每秒字节', () {
      expect(
        speedBytesPerSecond(
          previousBytes: 0,
          currentBytes: 2048,
          elapsedMs: 1000,
        ),
        2048,
      );
      expect(
        speedBytesPerSecond(
          previousBytes: 1000,
          currentBytes: 1500,
          elapsedMs: 500,
        ),
        1000,
      );
    });

    test('没有增量或时间间隔非法时为 0', () {
      expect(
        speedBytesPerSecond(
          previousBytes: 100,
          currentBytes: 100,
          elapsedMs: 1000,
        ),
        0,
      );
      expect(
        speedBytesPerSecond(
          previousBytes: 200,
          currentBytes: 100,
          elapsedMs: 1000,
        ),
        0,
      );
      expect(
        speedBytesPerSecond(previousBytes: 0, currentBytes: 100, elapsedMs: 0),
        0,
      );
    });
  });
}
