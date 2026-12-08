# 群聊图片 / 视频封面（feat/mediacover）

用户反馈：「群组里面发视频的话和图片的话封面是个黑的」。

## 现状与改动

- 图片：气泡本来就显示真图（`RemoteImage` → `cached_network_image`），但加载前的
  占位用 `surfaceContainerHigh`，深色 / 纯黑主题下看就是黑块。现在气泡里的图片
  改用主题色渐变骨架（`_MediaSkeleton`）；本地待发图片按显示尺寸解码
  （`cacheWidth`），不再整张 12MP 原图进内存。
- 视频：`chat_bubble.dart` 的 `_VideoThumb` 原来是硬编码 `Color(0xFF202124)` 的深色块
  + 播放图标，就是用户说的黑封面。服务端只有视频文件，没有
  cover/thumb 字段，所以由原生抽帧：
  - `MediaBridge.kt`（MethodChannel `fengling/media`）：`MediaMetadataRetriever`
    取**第 1.5 秒**的帧（0 帧常是黑帧 / 淡入，旧 Kotlin 版 coil-video 也取 1.5s），
    按 metadata 里的 rotation 转正，缩到 640px 宽存 JPEG 到
    `cacheDir/video_thumbs/<sha1(src)>.jpg`，超过 300 张删最旧的一半。
  - `video_cover.dart`：进程内按 src 去重（失败也算一次，滚动重建不反复打原生），
    **全局串行**抽帧，单个请求 25s 超时；列表里同时出现多个视频不会并行解码。
  - 气泡先画主题色渐变 + 播放图标，封面到了再换 `Image.file`；待发视频直接用
    本地文件出封面，不用等上传完成。
- 播放沿用现有 `video_player`（`VideoPlayerPage`），没有新增依赖。

## 验证

- CI：`flutter-build.yml`（analyze 闸门 + `flutter test` + APK）。
- 单测：`test/social/video_cover_test.dart`（去重、失败不重试、无原生通道返回 null）。
- 真机：群里发一条视频 + 一张图，看气泡是否直接显示首帧 / 真图；断网时点开视频
  应回落到主题色占位，不出现黑块。
