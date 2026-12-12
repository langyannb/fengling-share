import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../network/json_convert.dart';
import '../storage/auth_store.dart';
import '../update/version_check.dart';
import 'app_info.dart';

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
    this.siteName = '',
    this.register = const RegisterOptions(),
    this.features = const FeatureOptions(),
    this.upload = const UploadOptions(),
    this.payment = const PaymentOptions(),
    this.links = const LinkOptions(),
    this.notice,
  });

  /// 形如 `http://host:port`（也可带路径前缀），不带 `/api.php`。
  final String apiBase;
  final String? minAppVersion;
  final String message;
  final DateTime? updatedAt;

  /// 本地拉取成功的时间；只有缓存里有，远程 JSON 不提供。
  final DateTime? fetchedAt;
  final String siteName;
  final RegisterOptions register;
  final FeatureOptions features;
  final UploadOptions upload;
  final PaymentOptions payment;
  final LinkOptions links;

  /// 启动公告；null 表示服务端还是旧配置，回退 `notice_get` 接口。
  final NoticeOptions? notice;

  factory AppConfig.defaults() =>
      AppConfig(apiBase: ServerConfig.defaultApiBase);

  /// 宽松解析：任何一段坏掉都退回兜底值，不因一份配置让客户端起不来。
  factory AppConfig.fromJson(
    Map<String, Object?> json, {
    DateTime? fetchedAt,
    String? fallbackApiBase,
  }) {
    final apiBase =
        ServerConfig.normalizeApiBase(JsonConvert.asString(json['api_base'])) ??
        fallbackApiBase ??
        ServerConfig.defaultApiBase;

    final minVersion = JsonConvert.asString(json['min_app_version']).trim();
    final validMinVersion =
        minVersion.isNotEmpty && ServerConfig.versionPattern.hasMatch(minVersion)
        ? minVersion
        : null;

    final message = _text(json['message']);
    final maintenance = _text(json['maintenance_message']);
    final updatedRaw = _text(json['updated_at']);
    return AppConfig(
      apiBase: apiBase,
      minAppVersion: validMinVersion,
      message: maintenance.isNotEmpty ? maintenance : message,
      updatedAt: updatedRaw.isEmpty ? null : DateTime.tryParse(updatedRaw),
      fetchedAt: fetchedAt,
      siteName: _text(json['site_name']),
      register: RegisterOptions.fromJson(_section(json['register'])),
      features: FeatureOptions.fromJson(_section(json['feature'])),
      upload: UploadOptions.fromJson(_section(json['upload'])),
      payment: PaymentOptions.fromJson(_section(json['payment'])),
      links: LinkOptions.fromJson(_section(json['links'])),
      notice: _noticeFromJson(json['notice']),
    );
  }

  Map<String, Object?> toJson() => {
    'api_base': apiBase,
    if (minAppVersion != null) 'min_app_version': minAppVersion,
    'message': message,
    if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    if (fetchedAt != null) 'fetched_at': fetchedAt!.toIso8601String(),
    'site_name': siteName,
    'register': register.toJson(),
    'feature': features.toJson(),
    'upload': upload.toJson(),
    'payment': payment.toJson(),
    'links': links.toJson(),
    if (notice != null) 'notice': notice!.toJson(),
  };
}

/// `notice`：启动公告。字段缺失时 [AppConfig.notice] 为 null，客户端回退
/// `notice_get`；存在但 `enabled=false` 就是明确关闭，不再回退。
class NoticeOptions {
  const NoticeOptions({
    this.enabled = false,
    this.mode = 'daily',
    this.content = '',
  });

  final bool enabled;

  /// `every` / `daily` / `once`；未知值由 [noticeModeOf] 归到每天一次。
  final String mode;
  final String content;

  factory NoticeOptions.fromJson(Map<String, Object?> json) {
    final mode = _text(json['mode']);
    return NoticeOptions(
      enabled: _flag(json['enabled'], false),
      mode: mode.isEmpty ? 'daily' : mode,
      content: JsonConvert.asString(json['content']),
    );
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'mode': mode,
    'content': content,
  };
}

NoticeOptions? _noticeFromJson(Object? value) {
  final map = JsonConvert.asMap(value);
  return map == null ? null : NoticeOptions.fromJson(map);
}


/// 支付公开配置：关闭时不显示充值；methods 决定支付方式。
class PaymentOptions {
  const PaymentOptions({
    this.enabled = false,
    this.mode = 'api',
    this.methods = const ['alipay', 'wxpay'],
    this.allowCustomAmount = true,
    this.minAmountCents = 100,
    this.maxAmountCents = 100000,
  });

  final bool enabled;
  final String mode;
  final List<String> methods;
  final bool allowCustomAmount;
  final int minAmountCents;
  final int maxAmountCents;

  factory PaymentOptions.fromJson(Map<String, Object?> json) {
    final methods = JsonConvert.asStringList(json['methods']);
    return PaymentOptions(
      enabled: _flag(json['enabled'], false),
      mode: _text(json['mode']).isEmpty ? 'api' : _text(json['mode']),
      methods: methods.isEmpty ? const ['alipay', 'wxpay'] : methods,
      allowCustomAmount: _flag(json['allow_custom_amount'], true),
      minAmountCents: _positive(json['min_amount_cents'], 100),
      maxAmountCents: _positive(json['max_amount_cents'], 100000),
    );
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'mode': mode,
    'methods': methods,
    'allow_custom_amount': allowCustomAmount,
    'min_amount_cents': minAmountCents,
    'max_amount_cents': maxAmountCents,
  };
}

/// `register`：开关缺失时按服务端历史行为（开放、要邮箱验证码与图形码）。
class RegisterOptions {
  const RegisterOptions({
    this.enabled = true,
    this.requireEmail = true,
    this.requireCaptcha = true,
    this.invitePolicy = 'optional',
  });

  final bool enabled;
  final bool requireEmail;
  final bool requireCaptcha;

  /// none / optional / required。
  final String invitePolicy;

  factory RegisterOptions.fromJson(Map<String, Object?> json) {
    final policy = _text(json['invite_policy']).toLowerCase();
    return RegisterOptions(
      enabled: _flag(json['enabled'], true),
      requireEmail: _flag(json['require_email'], true),
      requireCaptcha: _flag(json['require_captcha'], true),
      invitePolicy: const {'none', 'optional', 'required'}.contains(policy)
          ? policy
          : 'optional',
    );
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'require_email': requireEmail,
    'require_captcha': requireCaptcha,
    'invite_policy': invitePolicy,
  };
}

class FeatureOptions {
  const FeatureOptions({
    this.videoEnabled = true,
    this.commentsEnabled = true,
    this.commentsNeedReview = false,
    this.lotteryEnabled = true,
    this.socialEnabled = true,
    this.harmReportEnabled = true,
    this.downloadRequiresLogin = false,
  });

  final bool videoEnabled;
  final bool commentsEnabled;
  final bool commentsNeedReview;
  final bool lotteryEnabled;
  final bool socialEnabled;
  final bool harmReportEnabled;
  final bool downloadRequiresLogin;

  factory FeatureOptions.fromJson(Map<String, Object?> json) => FeatureOptions(
    videoEnabled: _flag(json['video_enabled'], true),
    commentsEnabled: _flag(json['comments_enabled'], true),
    commentsNeedReview: _flag(json['comments_need_review'], false),
    lotteryEnabled: _flag(json['lottery_enabled'], true),
    socialEnabled: _flag(json['social_enabled'], true),
    harmReportEnabled: _flag(json['harm_report_enabled'], true),
    downloadRequiresLogin: _flag(json['download_requires_login'], false),
  );

  Map<String, Object?> toJson() => {
    'video_enabled': videoEnabled,
    'comments_enabled': commentsEnabled,
    'comments_need_review': commentsNeedReview,
    'lottery_enabled': lotteryEnabled,
    'social_enabled': socialEnabled,
    'harm_report_enabled': harmReportEnabled,
    'download_requires_login': downloadRequiresLogin,
  };
}

/// 上传/评论限制；0 或缺失一律用客户端现有常量。
class UploadOptions {
  const UploadOptions({
    this.imageMaxMb = 10,
    this.apkMaxMb = 150,
    this.videoMaxMb = 100,
    this.videoTotalMb = 600,
    this.videoKeepDays = 0,
    this.commentMaxLength = 1000,
  });

  final int imageMaxMb;
  final int apkMaxMb;
  final int videoMaxMb;
  final int videoTotalMb;
  final int videoKeepDays;
  final int commentMaxLength;

  factory UploadOptions.fromJson(Map<String, Object?> json) => UploadOptions(
    imageMaxMb: _positive(json['image_max_mb'], 10),
    apkMaxMb: _positive(json['apk_max_mb'], 150),
    videoMaxMb: _positive(json['video_max_mb'], 100),
    videoTotalMb: _positive(json['video_total_mb'], 600),
    videoKeepDays: JsonConvert.asInt(json['video_keep_days']) ?? 0,
    // 服务端暂未下发评论长度，字段在就先读；缺了继续用 1000。
    commentMaxLength: _positive(json['comment_max_length'], 1000),
  );

  Map<String, Object?> toJson() => {
    'image_max_mb': imageMaxMb,
    'apk_max_mb': apkMaxMb,
    'video_max_mb': videoMaxMb,
    'video_total_mb': videoTotalMb,
    'video_keep_days': videoKeepDays,
    'comment_max_length': commentMaxLength,
  };
}

/// `links`：关于页/站点文案入口；空串表示没配置，UI 自己隐藏。
class LinkOptions {
  const LinkOptions({
    this.qqGroup = '',
    this.qqChannel = '',
    this.qqUrl = '',
    this.website = '',
    this.github = '',
    this.feedback = '',
    this.donate = '',
    this.bannerText = '',
    this.bannerSub = '',
    this.appName = '',
    this.intro = '',
  });

  final String qqGroup;
  final String qqChannel;
  final String qqUrl;
  final String website;
  final String github;
  final String feedback;
  final String donate;
  final String bannerText;
  final String bannerSub;
  final String appName;
  final String intro;

  factory LinkOptions.fromJson(Map<String, Object?> json) => LinkOptions(
    qqGroup: _text(json['qq_group']),
    qqChannel: _text(json['qq_channel']),
    qqUrl: _text(json['qq_url']),
    website: _text(json['website']),
    github: _text(json['github']),
    feedback: _text(json['feedback']),
    donate: _text(json['donate']),
    bannerText: _text(json['banner_text']),
    bannerSub: _text(json['banner_sub']),
    appName: _text(json['app_name']),
    intro: _text(json['intro']),
  );

  Map<String, Object?> toJson() => {
    'qq_group': qqGroup,
    'qq_channel': qqChannel,
    'qq_url': qqUrl,
    'website': website,
    'github': github,
    'feedback': feedback,
    'donate': donate,
    'banner_text': bannerText,
    'banner_sub': bannerSub,
    'app_name': appName,
    'intro': intro,
  };
}

Map<String, Object?> _section(Object? value) =>
    JsonConvert.asMap(value) ?? const <String, Object?>{};

String _text(Object? value) => JsonConvert.asString(value).trim();

bool _flag(Object? value, bool fallback) =>
    value == null ? fallback : JsonConvert.asBool(value);

int _positive(Object? value, int fallback) {
  final number = JsonConvert.asInt(value);
  return number != null && number > 0 ? number : fallback;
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
  ///
  /// 与旧 Kotlin 版相同：字节数组运行时反转 + XOR 0x5A，APK 里不留明文
  /// 地址。改地址时用脚本重算数组，不要直接写回字符串。
  static final defaultApiBase = _decodeServer(const [
    111, 110, 98, 99, 96, 107, 105, 107, 116, 110, 98, 107, 116, 98, 110, 104,
    116, 105, 110, 117, 117, 96, 42, 46, 46, 50,
  ]);

  static String _decodeServer(List<int> data) {
    final bytes = List<int>.generate(
      data.length,
      (i) => data[data.length - 1 - i] ^ 0x5A,
      growable: false,
    );
    return String.fromCharCodes(bytes);
  }

  static const cacheTtl = Duration(hours: 24);
  static const fetchTimeout = Duration(seconds: 8);
  static const _maxApiBaseLength = 200;

  /// `1.2.3`，允许 `1.2.3-beta.1` / `1.2.3+167`。
  static final RegExp versionPattern = RegExp(
    r'^\d+(\.\d+){1,3}([-+][0-9A-Za-z.-]+)?$',
  );

  /// 服务端没配 `site_name`/`app_name` 时的应用名。
  static const fallbackName = '风铃分享';

  static SharedPreferences? _prefs;
  static AppConfig _config = AppConfig.defaults();

  /// 拉配置的固定入口：不随 `api_base` 走，否则换成坏地址后永远拉不回来。
  /// 换服务器/域名时，旧入口继续提供 `config.json` 指向新 `api_base` 即可。
  static String _configBase = defaultApiBase;
  static String? _notice;
  static final StreamController<void> _changes =
      StreamController<void>.broadcast();

  /// 每次远程配置成功落地都发一次，供强更闸门等非网络组件刷新。
  static final StreamController<void> _updates =
      StreamController<void>.broadcast();

  static AppConfig get config => _config;

  /// `app_name` 优先，其次 `site_name`，都没有用内置名。
  static String get displayName {
    final appName = _config.links.appName;
    if (appName.isNotEmpty) return appName;
    return _config.siteName.isEmpty ? fallbackName : _config.siteName;
  }

  /// `min_app_version` 高于当前客户端版本时必须先更新。
  static bool get updateRequired {
    final min = _config.minAppVersion;
    return min != null && compareVersions(min, appVersionName) > 0;
  }

  static int get commentMaxLength => _config.upload.commentMaxLength;
  static int get imageMaxMb => _config.upload.imageMaxMb;
  static int get videoMaxMb => _config.upload.videoMaxMb;
  static int get apkMaxMb => _config.upload.apkMaxMb;

  static ServerEndpoints get endpoints =>
      ServerEndpoints.fromApiBase(_config.apiBase);

  /// 缓存是否还新鲜（24h 内）；新鲜就不在启动时拉远端。
  static bool get isFresh {
    final fetchedAt = _config.fetchedAt;
    return fetchedAt != null && DateTime.now().difference(fetchedAt) < cacheTtl;
  }

  /// 基址变化时发出事件，让登录态/实时连接立即停掉。
  static Stream<void> get changes => _changes.stream;

  /// 远程配置每次成功落地都会发；不含初始缓存。
  static Stream<void> get updates => _updates.stream;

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

      final remote = AppConfig.fromJson(
        map,
        fetchedAt: DateTime.now(),
        fallbackApiBase: current.apiBase,
      );
      final changed = remote.apiBase != current.apiBase;

      _config = remote;
      await _prefs?.setString(
        prefsKey,
        jsonEncode({...remote.toJson(), 'config_base': _configBase}),
      );
      _updates.add(null);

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
