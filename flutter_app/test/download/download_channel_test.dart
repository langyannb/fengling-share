import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/download/download_channel.dart';
import 'package:fengling_share/src/download/download_task.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MethodChannelDownloadPlatform.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => messenger.setMockMethodCallHandler(channel, null));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  MethodChannelDownloadPlatform platform() =>
      MethodChannelDownloadPlatform(channel: channel);

  test('list 解析原生任务并排序', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'list');
      return [
        {
          'id': 2,
          'fileName': 'b.apk',
          'status': 'running',
          'totalBytes': 100,
          'downloadedBytes': 50,
        },
        {'id': 1, 'fileName': 'a.apk', 'status': 'done'},
      ];
    });
    final tasks = await platform().list();
    expect(tasks.map((task) => task.id), [2, 1]);
    expect(tasks.first.status, DownloadStatus.running);
    expect(tasks.first.progress, 0.5);
  });

  test('PlatformException 的 message 直接成为可读文案', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'native_error', message: '存储空间不足');
    });
    await expectLater(
      platform().list(),
      throwsA(
        isA<DownloadException>().having(
          (error) => error.message,
          'message',
          '存储空间不足',
        ),
      ),
    );
  });

  test('没有 message 的 PlatformException 也有兜底文案', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'native_error');
    });
    await expectLater(
      platform().cancel(1),
      throwsA(
        isA<DownloadException>().having(
          (error) => error.message,
          'message',
          '下载操作失败',
        ),
      ),
    );
  });

  test('平台没实现通道时提示仅 Android', () async {
    await expectLater(
      platform().list(),
      throwsA(
        isA<DownloadException>().having(
          (error) => error.message,
          'message',
          '当前平台不支持下载中心（仅 Android）',
        ),
      ),
    );
  });

  test('enqueue 传参并返回 id', () async {
    late MethodCall captured;
    messenger.setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return 7;
    });
    final id = await platform().enqueue(
      url: 'https://example.test/a.apk',
      fileName: 'a.apk',
      mimeType: 'application/vnd.android.package-archive',
      title: '风铃',
      referer: 'https://example.test',
    );
    expect(id, 7);
    expect(captured.method, 'enqueue');
    expect(captured.arguments['url'], 'https://example.test/a.apk');
    expect(captured.arguments['fileName'], 'a.apk');
    expect(captured.arguments['referer'], 'https://example.test');
  });

  test('enqueue 没有拿到 id 时报错，不会静默返回 0', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    await expectLater(
      platform().enqueue(url: 'https://example.test/a.apk', fileName: 'a.apk'),
      throwsA(isA<DownloadException>()),
    );
  });

  test('install 的三种状态', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {'status': 'need_permission', 'message': '请先允许安装未知应用'};
    });
    final outcome = await platform().install(1);
    expect(outcome.status, InstallStatus.needPermission);
    expect(outcome.message, '请先允许安装未知应用');
  });

  test('open 传 MIME 与路径并返回是否打开', () async {
    late MethodCall captured;
    messenger.setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return true;
    });
    final opened = await platform().open(
      3,
      mimeType: 'application/zip',
      path: '/tmp/a.zip',
    );
    expect(opened, isTrue);
    expect(captured.method, 'open');
    expect(captured.arguments['id'], 3);
    expect(captured.arguments['mimeType'], 'application/zip');
    expect(captured.arguments['path'], '/tmp/a.zip');
  });

  test('open 系统没有应用时返回 false', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    expect(await platform().open(3), isFalse);
  });

  test('storage 解析两个目录占用', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {'cacheBytes': 1024, 'downloadBytes': 2048};
    });
    final usage = await platform().storage();
    expect(usage.cacheBytes, 1024);
    expect(usage.downloadBytes, 2048);
    expect(usage.totalBytes, 3072);
  });

  test('原生完成回调只转发有效 id', () async {
    final received = <int>[];
    final instance = platform()..onComplete(received.add);
    ServicesBinding.instance.channelBuffers.push(
      MethodChannelDownloadPlatform.channelName,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('downloadComplete', {'id': 9}),
      ),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(received, [9]);
    instance.dispose();
  });
}
