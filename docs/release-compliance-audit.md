# 风铃分享库 · 开源与发布合规审计

日期：2026-12-07 ｜ 范围：`/root/projects/MyComposeActivity`（`feat/m3-pages`）+ 工作区内独立 clone `fengling-server/`
性质：**只读**。未改代码、未改 git 历史、未删文件、未动生产。唯一的写入是本报告。

> 密钥类内容一律脱敏为「前 4 位 + 长度」。报告中不出现可直接使用的凭据。

## 0. 先说结论（与 brief 假设不同的一点）

brief 记录「`fengling-server/api.php` 里曾把 S3 密钥写死并被 git 跟踪」。**核对结果比 brief 更糟，但位置不同**：

- **本仓库 `fengling-share` 没有任何 S3 密钥**：`fengling-server/` 被根 `.gitignore` 排除，且 `git rev-list --all -- fengling-server` 为 0，历史里从未入库。本仓库历史也扫不到任何密钥模式（见附录 A）。
- 泄露点在**另一个公开仓库**：`github.com/langyannb/fengling-server`（`visibility=PUBLIC`）。那里的 `api.php`：
  - **当前 main 已清理**（commit `2912d99`，2026-12-06，"S3 配置收敛到 config.php, 仓库不再保存密钥"）✅
  - **但 `refs/heads/feat/deploy-new-host-9845`（= `93064c4`，2026-12-07）又把新桶密钥硬编码回去了**，且该分支已推送公网 ❌
  - 旧桶密钥仍在该公开仓库历史里（`a865e90` 引入）❌

也就是说：**「已移除」只对 main 成立，对已推送的部署分支不成立。**

---

## 1. 致命

### F1. 生产 S3 密钥硬编码在公开仓库的已推送分支 HEAD

| 项 | 内容 |
|---|---|
| 路径 | `fengling-server/api.php`（分支 `feat/deploy-new-host-9845`，commit `93064c4`，**已在 GitHub 公开**） |
| 行号 | 第 41–45 行（`S3_ENDPOINT` / `S3_ACCESS_KEY` / `S3_SECRET_KEY`），另 55 行 `S3_PUBLIC_URL` |
| 值性质 | Access Key `C415…`（20 字符，与 `S3_REGION=cn-nb2`、桶 `fengling` 同处）；Secret Key `XGAT…`（40 字符）。**AWS SigV4 形状的完整读写凭据**，`api.php` 里用于 PUT/DELETE 对象 |
| 影响 | 任何看过该公开仓库的人都能读写/覆盖/删除 `fengling` 桶内全部头像、聊天图片、视频；可刷爆存储与流量；泄露的聊天图片属用户隐私数据。这是发布前最严重的一处 |
| 建议动作 | ①**立即在对象存储控制台吊销这对 key 并换新**（只改代码无效，key 已在公网）；② 新 key 只进服务器 `config.php`（已 gitignore），`api.php` 保持 main 的 `if (!defined(...))` 形态；③ 删除远端分支 `feat/deploy-new-host-9845`（或至少 rebase 掉含密钥的提交）；④ 轮换前先确认桶的访问日志是否有异常 PUT/DELETE |
| 需用户决定 | **是**。吊销/换 key、删远端分支都是不可逆动作，必须你执行；我不动生产 |

### F2. 旧桶密钥永久留在公开仓库历史里（不可靠"删除提交"修复）

| 项 | 内容 |
|---|---|
| 路径 | `fengling-server` 仓库历史，`a865e90`（旧 `cn-nb1` / 桶 `fenglin`）引入；`2912d99` 删除 |
| 值性质 | 旧 Access Key `qLvi…`（16 字符）、旧 Secret Key `ENhW…`（30 字符） |
| 影响 | 历史不可改（brief 明确不做 history rewrite），等于长期公开。若旧桶/旧 key 仍可用，等于持续暴露 |
| 建议动作 | 确认旧桶已停用或旧 key 已吊销；若不确定，按 F1 同法吊销。之后新桶只走 `config.php`，并在 CI 加一条 `git grep` 兜底（见建议 S4） |
| 需用户决定 | **是**（同 F1） |

---

## 2. 高

### H1. 全链路明文 HTTP，release 包显式允许明文

| 项 | 内容 |
|---|---|
| 路径 | `flutter_app/android/app/src/main/AndroidManifest.xml:10`（`usesCleartextTraffic="true"`）；`app/src/main/AndroidManifest.xml:60`（旧版同样）；实际端点全为 `http://`：`flutter_app/assets/config.json:2-5`、`app/src/main/kotlin/.../ServerConfig.kt:28/40/51` |
| 影响 | 登录密码、邮箱验证码、`token`、卡密、私信内容、上传的图片/视频全部明文过网。公共 Wi-Fi / 运营商链路可被读取或篡改。发布后这是"合规 + 安全"双重问题（Google Play 对明文流量有明确政策，国内商店也会问） |
| 建议动作 | 上 TLS（`https`/`wss`，可用 Let's Encrypt + 现有 nginx），把 `config.json` 里所有 `http`/`ws` 改成 `https`/`wss`，然后**移除 `usesCleartextTraffic="true"`**（或改成 `networkSecurityConfig` 只对 `debug` 放行明文） |
| 需用户决定 | **是**。需要域名与证书；9845 端口 + 纯 IP 无法直接签证书，这决定"先上域名还是先发版" |

### H2. 远程配置通道本身是明文且无签名 → 可被中间人改写成任意服务器

| 项 | 内容 |
|---|---|
| 路径 | `flutter_app/lib/src/config/server_config.dart:96-135`（`refresh()`）；`flutter_app/lib/src/bootstrap.dart:56`；`flutter_app/assets/config.json:2`（`configUrl` 为 `http://…/config.json`） |
| 影响 | 客户端会把远端返回的 `api`/`ws`/`captcha` 直接写进缓存并采用，**不做 HTTPS 校验、不做签名**。中间人返回一份 `{api: http://attacker/…}` 就能把后续所有登录凭据引到攻击者服务器。比"硬编码地址"危险得多 |
| 建议动作 | 与 H1 一起修（HTTPS）；并给配置加签名（服务端用不在客户端的私钥签，客户端内置公钥验），或退一步只接受与 `configUrl` 同 origin 的地址 |
| 需用户决定 | 建议要与你确认签名方案的成本；最小可行是"先上 HTTPS" |

### H3. 完全没有隐私政策：无文件、无入口、无首次同意

| 项 | 内容 |
|---|---|
| 路径 | 全仓库检索 `隐私`/`privacy` 命中 **0** 处（`git grep -niE '隐私\|privacy'`），Flutter 与 Kotlin 都没有隐私页或同意弹窗 |
| 实际采集的数据（核对 `fengling-server/api.php` 与客户端） | ① 邮箱（注册/找回，`:252`/`:509`，含 SMTP 发信）② 用户名/昵称/头像/简介 ③ QQ 号（资料字段 `:3090`）④ 设备厂商+型号、Android 版本、ABI、崩溃堆栈（`CrashReporter.kt:65-91`）⑤ `token` 明文存 `SharedPreferences`（`flutter_app/lib/src/storage/auth_store.dart:18-61`、`UserStore.kt:135-196`）⑥ 用户上传的图片/视频与私信内容 |
| 影响 | 发布上架（Google Play / 国内商店）会被拒或要求整改；国内《个人信息保护法》要求"告知—同意"，缺隐私政策属实质违规。这是"发布即不合规"，不是"以后补" |
| 建议动作 | 写一份隐私政策（采集项、用途、存储位置、第三方：顺然 S3 / QQ 邮箱、删除与注销渠道），放进 App（设置页入口，与"开源许可"同级）+ 首次启动同意页 + 官网/商店文案。注销入口目前也未见（建议同批确认） |
| 需用户决定 | **是**。政策文本涉及主体信息、联系方式、是否境内外存储，需要你确认 |

### H4. brief 要求的「首次远程拉配置 + 本地缓存」：机制写了，落地没完成

| 项 | 内容 |
|---|---|
| 路径 | 已实现：`flutter_app/lib/src/config/server_config.dart`（缓存 → 内置默认 → 后台 `refresh`，失败不阻塞）、`bootstrap.dart:56`。**未完成的部分**：① `flutter_app/assets/config.json:2-5` 仍是生产地址明文，并作为 asset 打进 APK；② 服务端没有 `/config.json` |
| 实测 | `curl http://43.248.184.131:9845/config.json` → **HTTP 404**（`api.php` 正常 200）。`fengling-server/deploy/nginx-flfxk.conf` 里也没有该 location/静态文件 |
| 影响 | `refresh()` 每次都失败并静默忽略 → 所有客户端永远用编译进包里的生产地址。**换服务器仍必须重新发版**，brief 想要的能力等于没有。另外"藏地址"的收益也没了：地址就在 `assets/config.json` 里明文可读 |
| 建议动作 | ① 服务端部署一个静态 `config.json`（nginx `location = /config.json`，`Cache-Control: no-cache`）；② 把 `assets/config.json` 降级为"引导地址"（只留 `configUrl` 一项），运行地址靠远端；③ 旧版 Kotlin 的 XOR 代码（`app/.../ServerConfig.kt:17`，`0x5A` + 反转，且注释第 28/40/51 行直接把明文地址写在注释里）要么同步改为远程配置，要么在仓库里删除该混淆手法（它挡不住任何人，只增加误导） |
| 需用户决定 | **是**（是否现在改 Kotlin 旧版；它已装到用户手机上，改不改取决于它是否还会再发版） |

---

## 3. 中

### M1. `NOTICE` 只覆盖 `prism_ui`，没列本 App 的直接依赖
- 路径：`NOTICE`（92 行），第 1 节只写 `prism_ui` 0.1.3 及其内含 5 个第三方组件。
- 缺口：`libmonet`(MIT)、`liquidum`(MIT)、`liquid_glass_widgets`(MIT)、`flutter_riverpod`、`http`、`shared_preferences`、`cached_network_image`、`flutter_cache_manager`、`webview_flutter`、`video_player`、`url_launcher`、`image_picker`、`cupertino_icons` 等 MIT/BSD-3 组件一条未列；旧版 `app/` 的 AndroidX / okhttp / coil / media3 / miuix(Apache-2.0) 也未列。
- 影响：GPL-3.0 要求随分发保留第三方声明；虽然 APK 内 `LicenseRegistry` 会汇总各包 LICENSE（实际义务基本被满足），但仓库 `NOTICE` 作为"权威来源"名不副实，且旧版的 Apache-2.0 组件按 Apache-2.0 §4(d) 需要 NOTICE 保留。
- 建议：`NOTICE` 补一节"客户端直接依赖（15 项，见 `flutter_app/lib/src/pages/licenses_page.dart:18-32`）"和一节"旧版 Android 依赖（Apache-2.0）"。低工作量。

### M2. 没有 `pubspec.lock`，构建不可复现
- 路径：`flutter_app/pubspec.lock` 不存在且未跟踪（`git ls-files | grep pubspec.lock` 空）。依赖用 `^` 浮动 + 一个 git 依赖。
- 影响：GPL 的义务是"可重建的对应源码"。没有 lock，`flutter pub get` 在不同时间解析出不同传递依赖，等于源码不能精确重建。
- 建议：提交 `flutter_app/pubspec.lock`（应用类项目应当提交）。`prism_ui` 已锁 commit ✅，保持。

### M3. Flutter release 未开混淆 / 资源压缩
- 路径：`flutter_app/android/app/build.gradle.kts:51-58` 的 `release {}` 只有 `signingConfig`，无 `isMinifyEnabled` / `isShrinkResources`；CI `.github/workflows/flutter-build.yml` 的 `flutter build apk --release` 也没有 `--obfuscate --split-debug-info`。
- 对比：旧版 Kotlin `app/build.gradle.kts:56-57` 两者都开。
- 影响：Dart AOT 快照里的符号名、类名可读；再结合 H4（XOR 反混淆注释），逆向成本很低。不是合规硬伤，但与"藏地址"的意图自相矛盾。
- 建议：`flutter build apk --release --obfuscate --split-debug-info=<dir>`（debug 符号另存，别入库），或至少决定"接受可读符号"并写进文档。

### M4. 没有口令时 release 静默退回 debug 签名
- 路径：`flutter_app/android/app/build.gradle.kts:54-56`：`else signingConfigs.getByName("debug")`。
- 影响：任何人本地 `flutter build apk --release` 都能出一个"release"包，但签名是 debug key → 用户装不上（签名不一致），或误导真机验收。README 里也这么写，容易被当成正常行为。
- 建议：release 构建缺口令时直接 `throw GradleException`（CI 侧已有 `has_key` 判断，不受影响）。

### M5. `allowBackup` 未关闭，`token` 明文存 SharedPreferences
- 路径：Flutter manifest 未声明 `android:allowBackup`（默认 `true`，targetSdk 37）；旧版显式 `app/src/main/AndroidManifest.xml:53` 为 `true`；`auth_store.dart:18/61`、`UserStore.kt:135-196` 明文存 `token`。
- 影响：`adb backup` / 云备份可带走登录态。虽非密钥，但属"数据泄露面"。
- 建议：Flutter 与旧版都设 `android:allowBackup="false"`（或 `dataExtractionRules` 排除）；`token` 若要长期保留，迁到 `EncryptedSharedPreferences`/Keystore。

### M6. CI 把 debug 与 release APK 一起上传为公共仓库 artifact
- 路径：`.github/workflows/flutter-build.yml`（"上传 APK" 与 "上传 release APK（精简）"两步），仓库为 public。
- 影响：artifact 需要登录才能下载，但任何 GitHub 账号都能下。debug 包带 `debuggable=true`、可调试，等于公开一个可挂调试器的构建。
- 建议：公共仓库只保留 release artifact；debug 包改为 workflow 内部临时用或缩短保留期。

### M7. 站内更新依赖 `REQUEST_INSTALL_PACKAGES`
- 路径：`flutter_app/android/app/src/main/AndroidManifest.xml:5`；配合 DownloadManager + FileProvider 安装 APK。
- 影响：Google Play 对该权限有单独审核（自更新用途通常不被接受）；国内商店需要说明。属"上架政策"事项，不是漏洞。
- 建议：决定发布渠道后处理——Play 渠道去掉该权限走商店更新；自有渠道保留并在隐私政策/商店说明中写明。

### M8. 测试夹具带真实风格的账号与被测时间
- 路径：`flutter_app/test/api/auth_api_test.dart:50-71`（`username: 'zjyzjy'`、`nickname: '浪颜'`、`created_at: '2026-08-01 17:49:04'`、`password: 'secret'`/`'123456'`）。
- 影响：这些是 mock 响应，不是可用凭据（`token: 'tok-1'`），但把生产测试账号的外观写进了公开仓库。
- 建议：换成 `alice`/`user1` 之类占位。

### M9. 旧版 XOR 混淆既无效又自曝地址
- 路径：`app/src/main/kotlin/com/fengling/share/data/ServerConfig.kt:7-13`（注释解释算法）、`:17`（`KEY=0x5A`）、`:28/40/51`（注释直接写出三个明文地址）、`:29/47/52`（字节数组）。
- 影响：开源后这几个数组立刻等于明文；混淆的唯一作用消失，反而在文档里教人怎么解。
- 建议：与 H4 一起处理——旧版改成远程配置，或删除这三处混淆与注释。

---

## 4. 低

| # | 事项 | 位置 | 说明 / 建议 |
|---|---|---|---|
| L1 | 提交历史含个人 QQ 邮箱 | `git log --format=%ae`：`langyannb@qq.com` | 已随公开仓库暴露；后续提交建议用 noreply 地址（最近提交已改用 `users.noreply` ✅） |
| L2 | 两个玻璃库同时是依赖 | `flutter_app/pubspec.yaml` 的 `liquidum`、`liquid_glass_widgets`（注释写"M0 之后二选一"），各只 1 处引用 | 选定一个后删除另一个，减少许可面与包体 |
| L3 | 文档里的测试媒体仍留在 S3 | `flutter_app/docs/m3c1-groups.md:129,146`、`m3c2-groups.md:109-110` | 无删除接口，已如实记录；发布前建议人工清一次桶内测试文件 |
| L4 | `output/` 下有历史 APK（旧版 release） | `output/fengling-apk-123-*/`、`output/ci-*/` | 已被 `.gitignore` 排除，未入库 ✅；发布前清盘即可 |
| L5 | `docs/` 之外的 `workspace.json`、`此项目规范.md` 等未跟踪文件 | 根目录 | 已 gitignore ✅，开源不会带走；只需确认打包上传时别误传 |

---

## 5. 已经做对了（不必再担心）

| 项 | 证据 |
|---|---|
| **keystore 未入库，且历史也从未入库** | `git ls-files keystore` 空；`git log --all -- 'keystore/*'` 空；`git rev-list --all --objects \| grep -Ei '\.jks\|keystore/'` 空。`keystore/fengling.jks` 只在本机，`.gitignore` 第 9-11 行显式排除 |
| 签名口令不入库 | 两套 Gradle 都只从 `FENGLING_KEYSTORE_PASSWORD` 或未跟踪的 `local.properties` 读（`flutter_app/android/app/build.gradle.kts:17-21`、`app/build.gradle.kts:14-18`）；仓库内检索 `password=`/keystore 口令 **0** 命中 |
| 同一 keystore、同一 alias | 两版都指向 `keystore/fengling.jks`、alias `fengling`（`build.gradle.kts:45`、flutter `:20/45`）。**实测证书指纹一致**：旧版 `output/fengling-apk-123-*/app-release.apk` 与 CI 构建 `output/ci-cd67297/…-151` 的签名证书 SHA-256 均为 `18:EF:1B:62:4E:F5:86:DA:7B:FA:CC:B8:F7:F4:30:70:C6:E0:39:A6:B5:6F:5F:29:A8:A2:C6:40:04:EA:E7:8E`（CN=FengLing Share, O=FengLing）。CI 出包时 `apksigner verify --print-certs` 会自动打印，发版前对一眼即可 |
| `versionCode` 覆盖升级 | `flutter_app/pubspec.yaml:5` = `1.1.29+167` ≥ 旧版 `app/build.gradle.kts:32` 的 `164` ✅ |
| `applicationId` 不变 | 两版均 `com.fengling.share`（flutter `:33`、legacy `:26`）✅ |
| release 的 `android:debuggable` 未开启 | 两份 manifest 都没有 `debuggable` 属性；AGP 对 release 默认 false ✅（顺带：debug 包另发，M6） |
| Flutter 侧地址不再散落代码 | `server_config.dart` 是唯一读取点，代码里没有硬编码字符串（只剩 `assets/config.json` 一处，见 H4）；缓存→默认→后台刷新的降级行为写得很干净，`refresh` 失败不阻塞启动 ✅ |
| `prism_ui` 锁 commit | `pubspec.yaml` 的 `ref: ace24eedff50bcf66c0d052076e6f490629f80a5`；本机核对该 commit 存在（`ace24ee fix(route): key held updates in RouteMotionHoldMixin`）✅ |
| `NOTICE` 对 `prism_ui` 内含第三方的转录**准确** | 逐条比对 `/tmp/opencode/prism_ui/NOTICE`：hct=Apache-2.0、shapes=MIT、sliver_list=MIT、navigator_resizable=MIT、ink_sparkle=BSD-3，与我们 `NOTICE` 完全一致 ✅ |
| 依赖许可与 GPL-3.0 兼容 | 实测/核对：`prism_ui`=**GPL-3.0**（LICENSE 全文即 GPLv3）、`libmonet`=MIT（pub-cache LICENSE）、`liquidum`=MIT（上游 LICENSE）、`liquid_glass_widgets`=MIT（上游 LICENSE）、`webview_flutter`/`video_player`/`url_launcher`/`image_picker`/`shared_preferences`=BSD-3、`flutter_riverpod`/`http`/`cached_network_image`/`flutter_cache_manager`/`freezed_annotation`/`cupertino_icons`=MIT。旧版 `miuix`=Apache-2.0（上游 LICENSE）、AndroidX/okhttp/coil/media3=Apache-2.0。**Apache-2.0 与 GPLv3 兼容，BSD/MIT 兼容** ✅ |
| App 内「开源许可」页覆盖真实依赖 | `flutter_app/lib/src/pages/licenses_page.dart:18-32` 列 15 项，与 `pubspec.yaml` 的 15 个直接依赖**一一对应、无遗漏无多余**；入口在设置页 `settings_page.dart:107-110`；全文用 `LicenseRegistry` 汇总，不手抄 ✅ |
| GPL 声明一致 | `LICENSE` 是完整 GPLv3 文本（35149 字节，与官方同长）；`NOTICE` 首段、`README.md` 第 3 行都写明"整体 GPL-3.0"；App 许可页有自身 GPL 声明 + 仓库链接（`github.com/langyannb/fengling-share`），满足"随分发提供源码位置"的实质要求 ✅（严格意义上 GPLv3 §4 还要求"给接收者一份许可副本"——`prism_ui` 的 LICENSE 会被 `LicenseRegistry` 打进包，实际已带 GPL 全文） |
| 本仓库历史无密钥 | 对全部 ref 的所有 blob 检索 `AKIA`/`BEGIN … PRIVATE KEY`/`ghp_`/`xox`/`sk-`/`AIza`/`mysql://user:pass@`/`password=`/`secret_key` → **0 命中**；`.jks`/`.env`/`config.php`/`local.properties` 从未入库 ✅ |
| 代码与后端都**不**打印敏感值 | Kotlin/Dart 里 `Log.*`/`print` 与 token/密码/卡密相关命中仅 2 条，都是"反爬 token 已写入 cookie"这类不含值的信息；Go 侧 `logger.*(token|password|secret)` 0 命中；PHP `error_log` 0 命中 ✅ |
| Go 后端凭据只走环境变量 | `fengling-server/go/config.example.env` 全部 `CHANGE_ME`/空值，注释明写"Never commit a real DSN, SMTP password or production address"；`go/` 内无硬编码地址/密码 ✅ |
| `config.php` 不入库 | 该文件从未被跟踪（`git log --all -- config.php` 空），nginx 里还加了 `location = /config.php { deny all; }` ✅ |
| 上传与媒体路径有前缀校验 | `api.php:872/877/1227` 校验图片/视频 URL 必须以 `S3_PUBLIC_URL/chat/` 开头，避免把任意外链存进消息 ✅（与 F1 独立的正向设计） |
| 旧版 release 混淆/压缩已开 | `app/build.gradle.kts:56-57` `isMinifyEnabled` + `isShrinkResources` + proguard ✅ |
| 单元测试真跑 | CI 每次都 `flutter test`，测试覆盖了 server_config 的解析/降级（`test/config/server_config_test.dart`）✅ |

---

## 6. 建议动作清单（按顺序）

1. **今天**：吊销 `fengling` 桶当前 Access/Secret key（F1），确认旧 `fenglin` 桶 key 也已失效（F2）。
2. **今天**：在 `fengling-server` 上删掉远端分支 `feat/deploy-new-host-9845`（或 rebase 掉含密钥提交），把 `api.php` 恢复成 main 的 `if (!defined(...))` 形态。
3. 加 CI 兜底：两项都跑 `git grep -nE 'AKIA|secret_key *=>|S3_SECRET_KEY.*[A-Za-z0-9]{20,}'` 与 `gitleaks`，命中即失败（S4）。
4. 发版前必须：TLS（H1）+ 配置签名或同 origin 约束（H2）+ 隐私政策与同意（H3）+ 部署 `/config.json`（H4）。
5. 发版前建议：提交 `pubspec.lock`（M2）、`--obfuscate`（M3）、缺口令即失败（M4）、`allowBackup=false`（M5）、公共仓库只留 release artifact（M6）、补 `NOTICE`（M1）。
6. 发布前最后一次核对：CI 输出的签名证书 SHA-256 是否仍为 `18:EF:…:E7:8E`。

---

## 附录 A：本次用到的核查命令（可复现）

```bash
# 1) 本仓库是否曾跟踪服务端 / 密钥
git rev-list --all -- fengling-server | wc -l                 # 0
git grep -nE 'AKIA|BEGIN .*PRIVATE KEY|ghp_|sk-|mysql://[^ ]*:[^ ]*@' $(git rev-list --all)   # 空
git rev-list --all --objects | grep -Ei '\.jks|keystore/'      # 空
git ls-files keystore                                          # 空

# 2) S3 密钥：工作区 vs 各分支 vs main
grep -n 'S3_ACCESS_KEY\|S3_SECRET_KEY' fengling-server/api.php  # 44/45 命中（本地 HEAD）
git show refs/remotes/origin/main:api.php | grep -c S3_SECRET_KEY   # 4（只有 define 守卫，无值）
git ls-remote origin | grep deploy-new-host                     # 93064c4，说明该提交在公网
gh repo view langyannb/fengling-server --json visibility        # PUBLIC

# 3) 远程配置是否真的可达
curl -sS -m 8 -o /dev/null -w '%{http_code}\n' http://43.248.184.131:9845/config.json   # 404
curl -sS -m 8 -o /dev/null -w '%{http_code}\n' 'http://43.248.184.131:9845/api.php?action=version'  # 200

# 4) 签名字母指纹对比（旧包 vs CI 包）
unzip -o -q app-release.apk 'META-INF/*.RSA' -d /tmp/x
openssl pkcs7 -inform DER -in /tmp/x/META-INF/*.RSA -print_certs | openssl x509 -noout -fingerprint -sha256 -subject

# 5) 隐私政策缺失
git grep -niE '隐私|privacy' -- '*.kt' '*.dart' '*.md'          # 0 命中
```

## 附录 B：脱敏凭据清单（仅标识，不可还原）

| 位置 | 性质 | 脱敏 |
|---|---|---|
| `fengling-server/api.php:44`（分支 `feat/deploy-new-host-9845`） | S3 Access Key（当前桶） | `C415…` 20 字符 |
| `fengling-server/api.php:45`（同上） | S3 Secret Key（当前桶） | `XGAT…` 40 字符 |
| `fengling-server` 历史 `a865e90` | S3 Access Key（旧桶） | `qLvi…` 16 字符 |
| `fengling-server` 历史 `a865e90` | S3 Secret Key（旧桶） | `ENhW…` 30 字符 |

其余检索项（`AKIA*`、`BEGIN PRIVATE KEY`、`ghp_`、`sk-`、`AIza`、SMTP 授权码、keystore 口令、`.env`）**均无命中**。
