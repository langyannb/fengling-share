import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../network/json_convert.dart';
import '../storage/auth_store.dart';

/// 服务端公开配置（`GET /config.json`）。
///
/// 只放客户端启动必须知道的字段，不做万能开关中心。服务端私密的
/// `config.php` 与本文件无关，别混用。
class AppConfig {
  const AppConfig({
    required this.apiBase,
    this.minAppVersion,
    this.message = '',
    this.updatedAt,
    this.fetchedAt,
  });

  /// 形如 `http://host:port`（也可带路径前缀），不带 `/api.php`。
  final String apiBase;
  final String? minAppVersion;
  final String message;
  final DateTime? updatedAt;

  /// 本地拉取成功的时间；只有缓存里有，远程 JSON 不提供。
  final DateTime? fetchedAt;

  factory AppConfig.defaults() =>
      const AppConfig(apiBase: ServerConfig.defaultApiBase);

  factory AppConfig.fromJson(Map<String, Object?> json, {DateTime? fetchedAt}) {
    final apiBase = ServerConfig.normalizeApiBase(
      JsonConvert.asString(json['api_base']),
    );
    if (apiBase == null) throw const FormatException('api_base 非法');

    final minVersion = JsonConvert.asString(json['min_app_version']).trim();
    if (minVersion.isNotEmpty &&
        !ServerConfig.versionPattern.hasMatch(minVersion)) {
      throw const FormatException('min_app_version 非法');
    }

    final message = JsonConvert.asString(json['message']).trim();
    if (message.length > 200) throw const FormatException('message 过长');

    final updatedRaw = JsonConvert.asString(json['updated_at']).trim();
    return AppConfig(
      apiBase: apiBase,
      minAppVersion: minVersion.isEmpty ? null : minVersion,
      message: message,
      updatedAt: updatedRaw.isEmpty ? null : DateTime.tryParse(updatedRaw),
      fetchedAt: fetchedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'api_base': apiBase,
    if (minAppVersion != null) 'min_app_version': minAppVersion,
    'message': message,
    if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    if (fetchedAt != null) 'fetched_at': fetchedAt!.toIso8601String(),
  };
}

/// 运行期地址：全部由 [AppConfig.apiBase] 推导，代码里不再有第二个地址。
class ServerEndpoints {
  const ServerEndpoints({
    required this.api,
    required this.ws,
    required this.captcha,
  });

  final String api;
  final String ws;
  final String captcha;

  factory ServerEndpoints.fromApiBase(String apiBase) {
    final api = '$apiBase/api.php';
    return ServerEndpoints(
      api: api,
      ws: deriveWs(api),
      captcha: _sibling(api, 'captcha.php'),
    );
  }

  /// 旧版 WS_URL 的等价推导：`.../api.php` -> `.../ws`。
  static String deriveWs(String api) {
    final base = _sibling(api, '');
    final wsBase = base.startsWith('https://')
        ? 'wss://${base.substring('https://'.length)}'
        : base.startsWith('http://')
        ? 'ws://${base.substring('http://'.length)}'
        : base;
    return '${wsBase}ws';
  }
}

String _sibling(String api, String file) {
  final slash = api.lastIndexOf('/');
  return slash < 0 ? file : '${api.substring(0, slash + 1)}$file';
}

/// 远程配置 + 本地缓存。
///
/// 启动顺序：缓存（24h 内直接用）-> 无缓存/过期先用内置默认 -> 后台 [refresh]。
/// refresh 失败（离线 / 服务端没部署 `/config.json`）时保持当前值，不阻塞启动。
///
/// 换 `api_base` 会清登录态：旧 token 绑定旧服务器，拿它打新服务器只会 401。
class ServerConfig {
  ServerConfig._();

  static const prefsKey = 'server_config';

  /// 仅首次安装、且服务端 `/config.json` 拉不到时的兜底；不是唯一来源。
  static const defaultApiBase = 'http://43.248.184.131:9845';

  static const cacheTtl = Duration(hours: 24);
  static const fetchTimeout = Duration(seconds: 8);
  static const _maxApiBaseLength = 200;

  /// `1.2.3`，允许 `1.2.3-beta.1` / `1.2.3+167`。
  static final RegExp versionPattern = RegExp(
    r'^\d+(\.\d+){1,3}([-+][0-9A-Za-z.-]+)?$',
  );

  static SharedPreferences? _prefs;
  static AppConfig _config = AppConfig.defaults();

  /// 拉配置的固定入口：不随 `api_base` 走，否则换成坏地址后永远拉不回来。
  /// 换服务器/域名时，旧入口继续提供 `config.json` 指向新 `api_base` 即可。
  static String _configBase = defaultApiBase;
  static String? _notice;
  static final StreamController<void> _changes =
      StreamController<void>.broadcast();

  static AppConfig get config => _config;

  static ServerEndpoints get endpoints =>
      ServerEndpoints.fromApiBase(_config.apiBase);

  /// 缓存是否还新鲜（24h 内）；新鲜就不在启动时拉远端。
  static bool get isFresh {
    final fetchedAt = _config.fetchedAt;
    return fetchedAt != null && DateTime.now().difference(fetchedAt) < cacheTtl;
  }

  /// 基址变化时发出事件，让登录态/实时连接立即停掉。
  static Stream<void> get changes => _changes.stream;

  static String configUrlFor(String apiBase) => '$apiBase/config.json';

  /// 配置入口地址（固定），客户端只从这里拉 `config.json`。
  static String get configUrl => configUrlFor(_configBase);

  /// 去掉尾部 `/`，并容忍运维把 `/api.php` 一起写进 `api_base`。
  static String? normalizeApiBase(String raw) {
    var text = raw.trim();
    if (text.isEmpty ||
        text.length > _maxApiBaseLength ||
        RegExp(r'\s').hasMatch(text)) {
      return null;
    }
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    const apiSuffix = '/api.php';
    if (text.endsWith(apiSuffix)) {
      text = text.substring(0, text.length - apiSuffix.length);
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return text;
  }

  /// 读取缓存；无缓存或缓存损坏时用内置默认，绝不抛异常。
  static Future<void> init({SharedPreferences? prefs}) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _config = _readCache() ?? AppConfig.defaults();
  }

  /// 拉远端配置；成功写缓存。`api_base` 变化时清 token 并通知 UI。
  static Future<void> refresh({http.Client? client, AuthStore? store}) async {
    final current = _config;
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(Uri.parse(configUrl))
          .timeout(fetchTimeout);
      if (response.statusCode != 200) return;

      final map = JsonConvert.asMap(
        jsonDecode(utf8.decode(response.bodyBytes)),
      );
      if (map == null) return;

      final remote = AppConfig.fromJson(map, fetchedAt: DateTime.now());
      final changed = remote.apiBase != current.apiBase;

      _config = remote;
      await _prefs?.setString(
        prefsKey,
        jsonEncode({...remote.toJson(), 'config_base': _configBase}),
      );

      if (changed) {
        await store?.clear();
        _notice = '服务器地址已更新，请重新登录';
        _changes.add(null);
      }
    } catch (_) {
      // 离线 / 服务端未部署 / 配置非法：保留缓存或内置默认。
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// 登录页读一次就清掉，避免每次启动都提示。
  static String? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// 仅测试用：重置静态状态，避免用例之间互相污染。
  static void resetForTest() {
    _prefs = null;
    _config = AppConfig.defaults();
    _configBase = defaultApiBase;
    _notice = null;
  }

  static AppConfig? _readCache() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = JsonConvert.asMap(jsonDecode(raw));
      if (map == null) return null;
      final configBase = normalizeApiBase(
        JsonConvert.asString(map['config_base']),
      );
      if (configBase != null) _configBase = configBase;
      final fetchedRaw = JsonConvert.asString(map['fetched_at']).trim();
      return AppConfig.fromJson(
        map,
        fetchedAt: fetchedRaw.isEmpty ? null : DateTime.tryParse(fetchedRaw),
      );
    } catch (_) {
      return null;
    }
  }
}
