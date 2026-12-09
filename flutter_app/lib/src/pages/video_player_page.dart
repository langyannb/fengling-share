import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:video_player/video_player.dart';

import '../theme/tokens.dart';

/// 全屏播放（网络地址或应用私有目录里的本地文件）。
class VideoPlayerPage extends StatefulWidget {
  // 非 const：断言要比较运行时传入的 file，const 构造器只允许常量断言。
  VideoPlayerPage({
    super.key,
    this.url = '',
    this.file,
    this.title = '',
    this.width = 0,
    this.height = 0,
  }) : assert(
         url.isNotEmpty || file != null,
         'url 与 file 至少给一个',
       );

  final String url;

  /// 下载中心里的本地视频；给了它就不用 [url]。
  final File? file;
  final String title;
  final int width;
  final int height;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  /// 本地文件走 file 控制器；内置播放器打不开的格式（如 avi）由
  /// 调用方引导去「用其他应用打开」。
  late final VideoPlayerController _controller = widget.file != null
      ? VideoPlayerController.file(widget.file!)
      : VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _ready = false;
  String? _error;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      await _controller.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      await _controller.play();
      _ticker = Timer.periodic(const Duration(milliseconds: 300), (_) {
        if (mounted) setState(() {});
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = widget.file != null
            ? '这个格式内置播放器打不开，可在下载中心用其他应用打开。'
            : '视频加载失败，请检查网络后重试。',
      );
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      if (_controller.value.isPlaying) {
        _controller.pause();
      } else {
        _controller.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xCCFFFFFF)),
                        ),
                      )
                    : !_ready
                    ? const Center(child: prism.ActivityIndicator(size: 28))
                    : GestureDetector(
                        onTap: _toggle,
                        child: AspectRatio(
                          aspectRatio: _controller.value.aspectRatio <= 0
                              ? 16 / 9
                              : _controller.value.aspectRatio,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              VideoPlayer(_controller),
                              if (!_controller.value.isPlaying)
                                const Icon(
                                  CupertinoIcons.play_circle_fill,
                                  size: 56,
                                  color: Color(0xCCFFFFFF),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            Positioned(
              top: AppSpacing.xs,
              left: AppSpacing.xs,
              right: AppSpacing.xs,
              child: Row(
                children: [
                  prism.IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      CupertinoIcons.xmark_circle_fill,
                      color: Color(0xCCFFFFFF),
                      size: 30,
                    ),
                    tooltip: '关闭',
                  ),
                  const Spacer(),
                  if (widget.title.isNotEmpty)
                    Flexible(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xCCFFFFFF)),
                      ),
                    ),
                ],
              ),
            ),
            if (_ready)
              Positioned(
                left: AppSpacing.md,
                right: AppSpacing.md,
                bottom: AppSpacing.md,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VideoProgressIndicator(
                      _controller,
                      allowScrubbing: true,
                      colors: const VideoProgressColors(
                        playedColor: Color(0xFFFFFFFF),
                        bufferedColor: Color(0x66FFFFFF),
                        backgroundColor: Color(0x33FFFFFF),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        prism.IconButton(
                          onPressed: _toggle,
                          icon: Icon(
                            _controller.value.isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            color: const Color(0xCCFFFFFF),
                          ),
                          tooltip: _controller.value.isPlaying ? '暂停' : '播放',
                        ),
                        Text(
                          _timeText(_controller.value.position),
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _timeText(_controller.value.duration),
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _timeText(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
