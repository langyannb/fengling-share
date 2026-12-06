# M1 网络核心与数据模型

不含页面。所有验证都在 CI（本机 aarch64 chroot 装不了 Flutter SDK）：
`flutter analyze`、`flutter test`、`flutter build apk` 见
`.github/workflows/flutter-build.yml`。

## 目录

```
flutter_app/
├── assets/config.json                  # 唯一的默认服务器地址来源
└── lib/src/
    ├── api/fengling_api.dart           # 本批只读接口（categories/apps/banners/contributors/version/user_me）
    ├── bootstrap.dart                  # 启动点：配置 -> 旧登录态迁移 -> 后台刷新配置
    ├── config/
    │   ├── server_config.dart          # 远程配置 + SharedPreferences 缓存
    │   └── migration_bridge.dart       # native.legacyPrefs 接入点（原生实现留到 M4）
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

默认值全在 `assets/config.json`：

```json
{
  "configUrl": "http://43.248.184.131:9845/config.json",
  "api": "http://43.248.184.131:9845/api.php",
  "ws": "ws://43.248.184.131:9845/ws",
  "captcha": "http://43.248.184.131:9845/captcha.php"
}
```

- 启动时优先读 SharedPreferences 里的 `server_config` 缓存，没有才读这个文件。
- 然后后台请求 `configUrl`（静态 JSON，形状 `{api,ws,captcha}`，也接受
  `{code:0,msg:"",data:{...}}`）；成功写缓存，失败（离线 / 服务端尚未部署
  `/config.json`）静默保留缓存或内置默认，不阻塞首帧。
- 换服务器：改 `configUrl`、`api`、`ws`、`captcha` 四处（都在这一个文件），
  或让服务端在 `/config.json` 返回新值。代码里没有第二份地址。
- 只填 `api` 时，`ws` 由 `.../api.php` 推导为 `.../ws`，`captcha` 推导为
  `.../captcha.php`（与旧 Kotlin `ServerConfig` 的算法一致）。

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
原生侧在 M4 实现；未实现时 `MissingPluginException` 被吞掉，启动不受影响。

## 未验证项

- 本机没有 Flutter/Dart SDK，所有分析/测试/编译结论以 CI 输出为准。
- 远程配置接口 `/config.json` 当前线上不存在，`refresh()` 走的是失败回退路径；
  成功写缓存的逻辑只有单测层面的配置解析，没有端到端验证。
- `native.legacyPrefs` 只有 Dart 调用点和 Mock 测试，Android 原生实现留到 M4。
- 未接 SSE；WebSocket 传输层见 `docs/m1b-realtime.md`（M1b），未接登录流程（M2）。
