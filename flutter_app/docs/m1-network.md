# M1 网络核心与数据模型

不含页面。所有验证都在 CI（本机 aarch64 chroot 装不了 Flutter SDK）：
`flutter analyze`、`flutter test`、`flutter build apk` 见
`.github/workflows/flutter-build.yml`。

## 目录

```
flutter_app/
└── lib/src/
    ├── api/fengling_api.dart           # 本批只读接口（categories/apps/banners/contributors/version/user_me）
    ├── bootstrap.dart                  # 启动点：配置 -> 旧登录态迁移 -> 后台刷新配置
    ├── config/
    │   ├── server_config.dart          # 内置兜底 defaultApiBase + 远程配置缓存
    │   └── migration_bridge.dart       # native.legacyPrefs 接入点（MainActivity 已实现）
    ├── models/                         # freezed 模型 + parsers.dart（手工映射）
    ├── network/
    │   ├── api_client.dart             # 信封 / GET-POST / Bearer / 超时 / 错误映射
    │   ├── api_exception.dart
    │   └── json_convert.dart           # [integer,string] 等歧义字段的唯一解析口径
    └── storage/auth_store.dart         # token/user/recent_accounts/account_vault
```

`*.freezed.dart` 不入库，CI 在 analyze/test/build 之前跑
`dart run build_runner build --delete-conflicting-outputs`。本地开发同样先跑这一句。

## 服务器配置与迁移期指向

唯一的内置兜底是 `ServerConfig.defaultApiBase`（仅首次安装、且远端拉不到时用），
运行期地址全部从配置对象推导：

```json
{
  "api_base": "http://43.248.184.131:9845",
  "min_app_version": "1.1.29",
  "message": "",
  "updated_at": "2026-12-07T00:00:00Z"
}
```

- 启动时优先读 SharedPreferences 里的 `server_config` 缓存；24h 内直接用，不再请求。
- 无缓存 / 过期时先用缓存或默认起 App，后台请求 `${api_base}/config.json`；
  成功写缓存并生效，失败（离线 / 404 / 非法配置）静默保留原值，不阻塞首帧。
- 校验：`api_base` 必须 http/https、非空、≤200 字符、不带账号/query/fragment；
  `min_app_version` 必须是合法版本号；任一失败整份配置作废。
- 换 `api_base` 会清 token 并提示重新登录：旧 token 绑定旧服务器，不能拿去打新地址。
- `api` / `ws` / `captcha` 由 `api_base` 推导（与旧 Kotlin `ServerConfig` 算法一致），
  网络层只读配置对象，不直接读常量。
- 远程配置是公开 HTTP，没有签名；能改到网络流量的人也能改 `api_base`。这是已知取舍，
  不代替 HTTPS。

## 信封与错误

- 成功只看 `code == 0`；成功 `msg` 是空串。
- `code != 0` 抛 `ApiException`，带 `kind/code/message/httpStatus`。
- HTTP 401、`code 401`、或 `msg` 含“登录已失效/未登录”都按未登录处理，
  并清本地 token，抛 `UnauthorizedException`（兼容服务端两种文案）。
- HTTP 400 + code 1 -> `badRequest`；HTTP 5xx 或 code -1 -> `server`；
  其余 -> `business`；网络/超时 -> `transport`；非信封 JSON -> `malformed`。
- 有参数 POST JSON，无参数 GET；有 token 就带 `Authorization: Bearer`。
- 超时：连接 10s（`send`），读响应 15s（`Response.fromStream`）。

## 旧登录态迁移

Flutter 的 shared_preferences 与旧 Kotlin 版不是同一个文件，key 也不同（Flutter
自动加 `flutter.` 前缀）。`AuthStore` 的 key 名与旧版一致，启动时
`LegacyPrefsMigration` 在“Flutter 侧没有 token”时调用 MethodChannel
`native.legacyPrefs` 的 `readLegacyPrefs`，参数为
`{prefs: "fengling_user", keys: ["token","user","recent_accounts","account_vault"]}`。
原生侧由 `MainActivity` 的 `configureFlutterEngine` 实现（`native.legacyPrefs` 通道）；
桌面 / 单测没有原生实现时 `MissingPluginException` 被吞掉，启动不受影响。

## 未验证项

- 本机没有 Flutter/Dart SDK，所有分析/测试/编译结论以 CI 输出为准。
- 生产 `/config.json` 尚未部署（2026-12-08 实测仍返回 404）；客户端会走内置默认
  `ServerConfig.defaultApiBase`，部署后才会远程切换。
- 真机（2026-12-07，本地假配置服务）已验证：`api_base` 改成无效地址后 App 正常启动、
  清登录态并提示「服务器地址已更新，请重新登录」；改回正确地址后恢复首页。
- `native.legacyPrefs` 的 Android 原生实现已由 `MainActivity` 提供；桌面 / 单测使用 Mock。
- 未接 SSE；WebSocket 传输层见 `docs/m1b-realtime.md`（M1b），登录流程见
  `docs/m3b-account.md`（M3b）。
