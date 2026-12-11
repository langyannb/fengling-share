import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/download_channel.dart';
import 'package:fengling_share/src/download/download_controller.dart';
import 'package:fengling_share/src/download/download_task.dart';
import 'package:fengling_share/src/download/install_gate.dart';

DownloadTask _task({
  int id = 1,
  DownloadStatus status = DownloadStatus.done,
  String filePath = '/tmp/a.apk',
}) => DownloadTask(
  id: id,
  fileName: 'a.apk',
  url: 'https://example.test/a.apk',
  mimeType: 'application/vnd.android.package-archive',
  totalBytes: 100,
  downloadedBytes: status == DownloadStatus.done ? 100 : 40,
  status: status,
  error: '',
  filePath: filePath,
  createdAt: 0,
  legacy: false,
);

class _FakePlatform implements DownloadPlatform {
  List<DownloadTask> next = const [];
  Object? listError;
  Object? enqueueError;
  bool canInstallValue = true;
  InstallOutcome installOutcome = const InstallOutcome(InstallStatus.ok);
  final calls = <String>[];
  final enqueued = <Map<String, Object?>>[];
  final opened = <({int id, String mimeType, String path})>[];
  void Function(int id)? complete;

  @override
  Future<List<DownloadTask>> list() async {
    calls.add('list');
    if (listError != null) throw listError!;
    return next;
  }

  @override
  Future<int> enqueue({
    required String url,
    required String fileName,
    String mimeType = '',
    String title = '',
    String referer = '',
    String cookie = '',
    String userAgent = '',
  }) async {
    calls.add('enqueue');
    if (enqueueError != null) throw enqueueError!;
    enqueued.add({'url': url, 'fileName': fileName, 'title': title});
    return 7;
  }

  @override
  Future<void> cancel(int id) async => calls.add('cancel:$id');

  @override
  Future<void> remove(int id) async => calls.add('remove:$id');

  @override
  Future<InstallOutcome> install(int id) async {
    calls.add('install:$id');
    return installOutcome;
  }

  bool openResult = true;

  @override
  Future<bool> open(int id, {String mimeType = '', String path = ''}) async {
    calls.add('open:$id');
    opened.add((id: id, mimeType: mimeType, path: path));
    return openResult;
  }

  @override
  Future<bool> canInstall() async => canInstallValue;

  @override
  Future<bool> isInstalled(List<String> packages) async {
    calls.add('isInstalled:${packages.join('|')}');
    return true;
  }

  @override
  Future<void> openInstallSettings() async => calls.add('settings');

  @override
  Future<StorageUsage> storage() async =>
      const StorageUsage(cacheBytes: 10, downloadBytes: 20);

  @override
  void onComplete(void Function(int id)? listener) => complete = listener;

  @override
  void dispose() {}
}

void main() {
  late _FakePlatform platform;
  late DownloadController controller;

  setUp(() {
    platform = _FakePlatform();
    controller = DownloadController(platform);
  });

  tearDown(() => controller.dispose());

  test('refresh 拉取任务并清掉旧错误', () async {
    platform.next = [
      _task(id: 1, status: DownloadStatus.running),
      _task(id: 2),
    ];
    await controller.refresh();
    expect(controller.tasks.map((task) => task.id), [1, 2]);
    expect(controller.loading, isFalse);
    expect(controller.error, isNull);
  });

  test('refresh 失败时保留旧列表并给出可读文案', () async {
    platform.next = [_task()];
    await controller.refresh();
    platform.listError = const DownloadException('系统下载服务不可用');
    await controller.refresh(silent: true);
    expect(controller.tasks, hasLength(1));
    expect(controller.error, '系统下载服务不可用');
  });

  test('非 DownloadException 也折成人话', () async {
    platform.listError = StateError('boom');
    await controller.refresh();
    expect(controller.error, '下载列表加载失败');
  });

  test('enqueue 传参、刷新并返回 id', () async {
    final id = await controller.enqueue(
      url: 'https://example.test/a.apk',
      fileName: 'a.apk',
      title: '风铃',
    );
    expect(id, 7);
    expect(platform.enqueued.single['fileName'], 'a.apk');
    expect(platform.calls, containsAllInOrder(['enqueue', 'list']));
  });

  test('enqueue 失败把原生文案原样抛出', () async {
    platform.enqueueError = const DownloadException('只支持 http(s) 直链');
    await expectLater(
      controller.enqueue(url: 'x', fileName: 'a.apk'),
      throwsA(
        isA<DownloadException>().having(
          (error) => error.message,
          'message',
          '只支持 http(s) 直链',
        ),
      ),
    );
  });

  test('暂停：移除系统任务，本地留一条暂停记录', () async {
    final running = _task(status: DownloadStatus.running);
    platform.next = [running];
    await controller.refresh();
    platform.next = const [];
    await controller.pause(running);
    expect(platform.calls, contains('remove:1'));
    expect(controller.tasks.single.status, DownloadStatus.paused);
    expect(controller.tasks.single.id, 1);
  });

  test('继续：用同一 URL 重新入队，暂停记录消失', () async {
    final running = _task(status: DownloadStatus.running);
    platform.next = [running];
    await controller.refresh();
    platform.next = const [];
    await controller.pause(running);
    await controller.resume(controller.tasks.single);
    expect(platform.enqueued.single['url'], 'https://example.test/a.apk');
    expect(
      controller.tasks.any((task) => task.status == DownloadStatus.paused),
      isFalse,
    );
  });

  test('继续失败时暂停记录放回去，不会凭空少一条', () async {
    final running = _task(status: DownloadStatus.running);
    platform.next = [running];
    await controller.refresh();
    platform.next = const [];
    await controller.pause(running);
    platform.enqueueError = const DownloadException('网络中断');
    await expectLater(
      controller.resume(controller.tasks.single),
      throwsA(isA<DownloadException>()),
    );
    expect(controller.tasks.single.status, DownloadStatus.paused);
  });

  test('取消暂停中的任务只删本地记录，不再调平台', () async {
    final running = _task(status: DownloadStatus.running);
    platform.next = [running];
    await controller.refresh();
    platform.next = const [];
    await controller.pause(running);
    final callsBefore = List<String>.from(platform.calls);
    await controller.cancel(controller.tasks.single);
    expect(platform.calls, callsBefore);
    expect(controller.tasks, isEmpty);
  });

  test('取消/删除系统任务会落到平台并刷新', () async {
    final task = _task(status: DownloadStatus.running);
    await controller.cancel(task);
    await controller.remove(task);
    expect(platform.calls, ['cancel:1', 'list', 'remove:1', 'list']);
  });

  test('installGate 需要权限时要求去设置', () async {
    platform.canInstallValue = false;
    expect(await controller.installGate(_task()), InstallGate.needPermission);
  });

  test('installGate 对未完成任务直接 notReady，不查权限', () async {
    expect(
      await controller.installGate(_task(status: DownloadStatus.running)),
      InstallGate.notReady,
    );
    expect(platform.calls, isEmpty);
  });

  test('install 透传原生结果', () async {
    platform.installOutcome = const InstallOutcome(
      InstallStatus.error,
      '安装包不存在',
    );
    final outcome = await controller.install(_task());
    expect(outcome.status, InstallStatus.error);
    expect(outcome.message, '安装包不存在');
  });

  test('原生完成回调会触发刷新', () async {
    platform.complete?.call(3);
    await Future<void>.delayed(Duration.zero);
    expect(platform.calls, contains('list'));
  });

  test('open 按记录里的 Content-Type 交给系统', () async {
    final task = DownloadTask(
      id: 5,
      fileName: 'a.bin',
      url: 'https://example.test/a.bin',
      mimeType: 'application/x-7z-compressed',
      totalBytes: 100,
      downloadedBytes: 100,
      status: DownloadStatus.done,
      error: '',
      filePath: '/tmp/a.bin',
      createdAt: 0,
      legacy: false,
    );
    expect(await controller.open(task), isTrue);
    final call = platform.opened.single;
    expect(call.id, 5);
    expect(call.mimeType, 'application/x-7z-compressed');
    expect(call.path, '/tmp/a.bin');
  });

  test('open 没有 Content-Type 时按后缀推 MIME', () async {
    final task = DownloadTask(
      id: 6,
      fileName: '照片.JPG',
      url: '',
      mimeType: 'application/octet-stream',
      totalBytes: 1,
      downloadedBytes: 1,
      status: DownloadStatus.done,
      error: '',
      filePath: '/tmp/照片.JPG',
      createdAt: 0,
      legacy: true,
    );
    await controller.open(task);
    expect(platform.opened.single.mimeType, 'image/jpeg');
  });

  test('storage 透传占用', () async {
    final usage = await controller.storage();
    expect(usage.totalBytes, 30);
  });
}
