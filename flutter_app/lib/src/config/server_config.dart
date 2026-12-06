import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../network/json_convert.dart';

/// 三个基址。旧版是 XOR + 反转的 IntArray，新实现改成“远程配置 + 本地缓存”，
/// 默认值只放在 `assets/config.json`，代码里不再散落地址。
class ServerEndpoints {
  const ServerEndpoints({
    required this.api,
    required this.ws,
    required this.captcha,
    this.configUrl,
  });

  final String api;
  final String ws;
  final String captcha;

  /// 完整配置的拉取地址；远程配置本身通常不带它。
  final String? configUrl;

  factory ServerEndpoints.fromJson(Map<String, Object?> json) {
    final api = JsonConvert.asString(json['api']).trim();
    if (api.isEmpty) {
      throw const FormatException('服务器配置缺少 api');
    }
    final ws = JsonConvert.asString(json['ws']).trim();
    final captcha = JsonConvert.asString(json['captcha']).trim();
    return ServerEndpoints(
      api: api,
      ws: ws.isNotEmpty ? ws : deriveWs(api),
      captcha: captcha.isNotEmpty ? captcha : _sibling(api, 'captcha.php'),
      configUrl: _nullIfEmpty(JsonConvert.asString(json['configUrl'])),
    );
  }

  Map<String, Object?> toJson() => {
        'api': api,
        'ws': ws,
        'captcha': captcha,
        if (configUrl != null) 'configUrl': configUrl,
      };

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

String? _nullIfEmpty(String value) {
  final text = value.trim();
  return text.isEmpty ? null : text;
}

/// 远程配置 + 本地缓存。
///
/// 启动顺序：缓存 ->（没有缓存）`assets/config.json` -> 后台 [refresh]。
/// refresh 失败（离线 / 服务端还没部署 `/config.json`）时保持当前值，不阻塞启动。
class ServerConfig {
  ServerConfig._();

  static const assetPath = 'assets/config.json';
  static const prefsKey = 'server_config';

  static SharedPreferences? _prefs;
  static ServerEndpoints? _endpoints;

  static ServerEndpoints get endpoints {
    final current = _endpoints;
    if (current == null) {
      throw StateError('ServerConfig.init() 尚未完成');
    }
    return current;
  }

  static Future<void> init({
    AssetBundle? bundle,
    SharedPreferences? prefs,
  }) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _endpoints = _readCache() ?? await _loadBootstrap(bundle ?? rootBundle);
  }

  /// 拉远程完整配置；成功才写缓存，失败静默保留缓存/默认值。
  static Future<void> refresh({http.Client? client}) async {
    final current = _endpoints;
    final configUrl = current?.configUrl;
    if (current == null || configUrl == null) return;

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response =
          await httpClient.get(Uri.parse(configUrl)).timeout(
                const Duration(seconds: 15),
              );
      if (response.statusCode != 200) return;

      var map = JsonConvert.asMap(jsonDecode(utf8.decode(response.bodyBytes)));
      if (map == null) return;
      // 允许配置服务直接返回 {api,ws,captcha}，也容忍包一层 {code,msg,data}。
      if (JsonConvert.asInt(map['code']) == 0 && map['data'] is Map) {
        map = JsonConvert.asMap(map['data']);
        if (map == null) return;
      }

      final remote = ServerEndpoints.fromJson(map);
      final merged = ServerEndpoints(
        api: remote.api,
        ws: remote.ws,
        captcha: remote.captcha,
        configUrl: remote.configUrl ?? current.configUrl,
      );
      _endpoints = merged;
      await _prefs?.setString(prefsKey, jsonEncode(merged.toJson()));
    } catch (_) {
      // 离线或配置服务未部署：继续用缓存/内置默认。
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  static ServerEndpoints? _readCache() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = JsonConvert.asMap(jsonDecode(raw));
      return map == null ? null : ServerEndpoints.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  static Future<ServerEndpoints> _loadBootstrap(AssetBundle bundle) async {
    final raw = await bundle.loadString(assetPath);
    final map = JsonConvert.asMap(jsonDecode(raw));
    if (map == null) {
      throw const FormatException('assets/config.json 必须是 JSON 对象');
    }
    return ServerEndpoints.fromJson(map);
  }
}
