import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/social/video_cover.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fengling/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => messenger.setMockMethodCallHandler(channel, null));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('同一地址只抽一次帧，重复构建直接用缓存结果', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      expect(call.method, 'videoThumb');
      expect(call.arguments['src'], 'http://x/a.mp4');
      return '/cache/a.jpg';
    });

    final loader = VideoCoverLoader(channel: channel);
    expect(await loader.cover('http://x/a.mp4'), '/cache/a.jpg');
    expect(await loader.cover('http://x/a.mp4'), '/cache/a.jpg');
    expect(calls, 1);
  });

  test('抽帧失败只返回 null，不抛也不重试', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return null;
    });

    final loader = VideoCoverLoader(channel: channel);
    expect(await loader.cover('http://x/b.mp4'), isNull);
    expect(await loader.cover('http://x/b.mp4'), isNull);
    expect(calls, 1);
  });

  test('没有原生通道（桌面/单测）返回 null', () async {
    final loader = VideoCoverLoader(
      channel: const MethodChannel('fengling/media-missing'),
    );
    expect(await loader.cover('http://x/c.mp4'), isNull);
  });
}
