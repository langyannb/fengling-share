import 'package:flutter/services.dart';

import 'download_task.dart';

/// 原生下载通道的错误，[message] 已经是可以直接展示的中文。
class DownloadException implements Exception {
  const DownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum InstallStatus { ok, needPermission, error }

class InstallOutcome {
  const InstallOutcome(this.status, [this.message = '']);

  final InstallStatus status;
  final String message;

  bool get ok => status == InstallStatus.ok;
}

/// 缓存 + 下载目录占用（字节）。
class StorageUsage {
  const StorageUsage({required this.cacheBytes, required this.downloadBytes});

  static const empty = StorageUsage(cacheBytes: 0, downloadBytes: 0);

  final int cacheBytes;
  final int downloadBytes;

  int get totalBytes => cacheBytes + downloadBytes;
}

/// 下载中心的平台能力。页面只依赖这个接口，测试与桌面端可换成假实现。
abstract class DownloadPlatform {
  Future<List<DownloadTask>> list();

  /// 返回原生任务 id。
  Future<int> enqueue({
    required String url,
    required String fileName,
    String mimeType = '',
    String title = '',
    String referer = '',
    String cookie = '',
    String userAgent = '',
  });

  Future<void> cancel(int id);

  Future<void> remove(int id);

  Future<InstallOutcome> install(int id);

  /// 用系统「打开方式」打开已完成的任务（图片/视频/压缩包/文档等）。
  /// [mimeType] 传下载时记下的 Content-Type 或按后缀推出的值，
  /// [path] 用于旧版记录（它的 id 不在系统 DownloadManager 里）。
  /// 返回 false 表示系统里没有能打开它的应用。
  Future<bool> open(int id, {String mimeType = '', String path = ''});

  Future<bool> canInstall();

  /// 这些包名里装了任意一个就返回 true。原生层不在（桌面 / 单测）时按已安装处理，
  /// 免得误弹「去下载」引导。
  Future<bool> isInstalled(List<String> packages);

  Future<void> openInstallSettings();

  Future<StorageUsage> storage();

  /// 系统 DownloadManager 完成回调（M4 再做自己的通知渠道）。
  void onComplete(void Function(int id)? listener);

  void dispose();
}

class MethodChannelDownloadPlatform implements DownloadPlatform {
  MethodChannelDownloadPlatform({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const channelName = 'fengling/download';

  final MethodChannel _channel;
  void Function(int id)? _onComplete;

  @override
  Future<List<DownloadTask>> list() async =>
      DownloadTask.parseList(await _invoke('list'));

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
    final id = await _invoke('enqueue', {
      'url': url,
      'fileName': fileName,
      'mimeType': mimeType,
      'title': title,
      'referer': referer,
      'cookie': cookie,
      'userAgent': userAgent,
    });
    final value = id is int ? id : int.tryParse('$id') ?? 0;
    if (value <= 0) throw const DownloadException('下载任务没有创建成功');
    return value;
  }

  @override
  Future<void> cancel(int id) async {
    await _invoke('cancel', {'id': id});
  }

  @override
  Future<void> remove(int id) async {
    await _invoke('remove', {'id': id});
  }

  @override
  Future<InstallOutcome> install(int id) async {
    final raw = await _invoke('install', {'id': id});
    final map = raw is Map ? raw : const {};
    final status = switch ('${map['status'] ?? ''}') {
      'ok' => InstallStatus.ok,
      'need_permission' => InstallStatus.needPermission,
      _ => InstallStatus.error,
    };
    return InstallOutcome(
      status,
      '${map['message'] ?? (status == InstallStatus.error ? '安装失败' : '')}',
    );
  }

  @override
  Future<bool> open(int id, {String mimeType = '', String path = ''}) async =>
      await _invoke('open', {
        'id': id,
        'mimeType': mimeType,
        'path': path,
      }) ==
      true;

  @override
  Future<bool> canInstall() async => await _invoke('canInstall') == true;

  @override
  Future<bool> isInstalled(List<String> packages) async {
    try {
      return await _invoke('isInstalled', {'packages': packages}) == true;
    } on DownloadException {
      return true;
    }
  }

  @override
  Future<void> openInstallSettings() async {
    await _invoke('openInstallSettings');
  }

  @override
  Future<StorageUsage> storage() async => _toUsage(await _invoke('storage'));

  @override
  void onComplete(void Function(int id)? listener) => _onComplete = listener;

  @override
  void dispose() {
    _onComplete = null;
    _channel.setMethodCallHandler(null);
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method != 'downloadComplete') return;
    final args = call.arguments;
    final id = args is Map ? int.tryParse('${args['id']}') ?? 0 : 0;
    if (id > 0) _onComplete?.call(id);
  }

  /// 统一出口：平台侧的错误在这里翻成中文，调用方只需要处理
  /// [DownloadException]，不会拿到 PlatformException。
  Future<Object?> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      throw const DownloadException('当前平台不支持下载中心（仅 Android）');
    } on PlatformException catch (error) {
      throw DownloadException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : '下载操作失败',
      );
    } catch (_) {
      throw const DownloadException('下载操作失败');
    }
  }

  static StorageUsage _toUsage(Object? raw) {
    if (raw is! Map) return StorageUsage.empty;
    int read(Object? value) {
      if (value is int) return value;
      return int.tryParse('$value') ?? 0;
    }

    return StorageUsage(
      cacheBytes: read(raw['cacheBytes']),
      downloadBytes: read(raw['downloadBytes']),
    );
  }
}
