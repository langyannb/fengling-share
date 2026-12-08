import 'dart:async';

import 'package:flutter/services.dart';

/// 视频首帧封面：原生用 `MediaMetadataRetriever` 抽一帧、落磁盘缓存，
/// 这里只负责去重与限流。
///
/// 服务端没有 cover/thumb 字段，Flutter 的 video_player 也拿不到静帧；
/// 抽帧是拿着整个视频做 I/O，旧机上一个视频气泡一次就够重了，所以同一
/// 地址只抽一次（失败也算一次，滚动重建不反复打原生），并且全局排队，
/// 列表里同时出现的多个视频不会并行解码。
class VideoCoverLoader {
  VideoCoverLoader({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('fengling/media');

  /// App 内共用一份：缓存与队列都按进程算。
  static final VideoCoverLoader instance = VideoCoverLoader();

  final MethodChannel _channel;
  final Map<String, Future<String?>> _requests = {};
  Future<void> _queue = Future.value();

  /// 返回本地 JPEG 路径；抽不出来返回 null，调用方继续画主题占位。
  Future<String?> cover(String src) =>
      _requests[src] ??= _enqueue(src);

  Future<String?> _enqueue(String src) {
    final done = Completer<String?>();
    _queue = _queue.then((_) async {
      try {
        final path = await _channel
            .invokeMethod<String>('videoThumb', {
              'src': src,
              // 气泡最宽 200dp，高密度屏也就 ~600px；固定 640 只抽一次。
              'maxWidth': 640,
            })
            .timeout(const Duration(seconds: 25));
        done.complete(path != null && path.isNotEmpty ? path : null);
      } catch (_) {
        // 桌面 / 单测没有原生通道，或远端视频不可达：停在占位，不重试。
        done.complete(null);
      }
    });
    return done.future;
  }
}
