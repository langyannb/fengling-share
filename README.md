# 风铃分享库

[![Flutter 构建](https://github.com/langyannb/fengling-share/actions/workflows/flutter-build.yml/badge.svg?branch=feat%2Fm3-pages)](https://github.com/langyannb/fengling-share/actions/workflows/flutter-build.yml)
[![旧 Compose 构建](https://github.com/langyannb/fengling-share/actions/workflows/android-build.yml/badge.svg?branch=feat%2Fm3-pages)](https://github.com/langyannb/fengling-share/actions/workflows/android-build.yml)
[![最新版本](https://img.shields.io/github/v/release/langyannb/fengling-share?label=release&color=blue)](https://github.com/langyannb/fengling-share/releases)
[![许可证](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)

<!-- 合并进 main 后，去掉上面徽章的 ?branch=feat%2Fm3-pages，让状态跟随默认分支。 -->

Android 端的软件分享社区客户端：把软件库浏览、网盘下载、群聊与私聊、通知和账号体系装进一个原生 App。

项目正从 Kotlin + Jetpack Compose 全量重写到 Flutter。`flutter_app/` 是新客户端，`app/` 是旧版（1.1.26），只保留作功能参考，不再开发。

> Flutter 版 `1.1.29` 尚未正式发布；Releases 里最新的公开版本是旧 Kotlin 版 `1.1.22`。

## 功能

- **浏览与搜索** — 首页轮播、分类横排、软件列表；分类树与关键词搜索；详情页展示整合包/子包、网盘链接与失效反馈。
- **内置浏览器与下载** — 网盘页在 App 内打开；APK 交给系统 `DownloadManager`，下载中心支持暂停/继续/安装，更新包下载后校验 SHA-256。
- **账号** — 登录、注册（图形验证码 + 邮箱验证码）、邮箱验证、修改密码、个人资料与头像上传；登录失效后自动清栈回登录页。
- **群聊** — 群列表与分页消息；乐观发送、撤回、引用、@ 成员、已读上报；群公告、成员与禁言管理、全员禁言、群相册、群内视频。
- **私聊** — 会话列表、消息流、未读计数、撤回与断线补拉。
- **通知与后台保活** — 系统通知渠道、点通知直达对应会话；原生前台服务持有 WebSocket，配合重连、游标补拉和待发队列（outbox）。
- **抽奖** — 抽奖动画、结果页、卡密复制与中奖记录。
- **外观** — 9 种 Material 3 色板、浅色/深色/跟随系统、自定义种子色、Android 12+ 动态取色；玻璃效果不可用时自动降级为半透明纯色。
- **旧数据迁移** — 覆盖安装后迁移旧版主题、下载记录与登录态，迁移只做一次。

## 截图

| 首页 | 详情 | 群列表 |
|---|---|---|
| <img src="flutter_app/docs/screenshots/ui-navbar-light.png" width="240" alt="首页与悬浮底栏"> | <img src="flutter_app/docs/screenshots/m3f2-detail.png" width="240" alt="软件详情页"> | <img src="flutter_app/docs/screenshots/grp1-group-list.png" width="240" alt="群列表"> |

| 群聊（引用 / @） | 外观 | 关于 |
|---|---|---|
| <img src="flutter_app/docs/screenshots/grp1-quote-bubble.png" width="240" alt="群聊引用与 @ 提示"> | <img src="flutter_app/docs/screenshots/ui-theme-light.png" width="240" alt="外观设置"> | <img src="flutter_app/docs/screenshots/ui-about-light.png" width="240" alt="关于页"> |

截图来自 `flutter_app/docs/screenshots/`，真机为 OnePlus PHK110（Android 16，1240×2772）。

## 下载与安装

从 [Releases](https://github.com/langyannb/fengling-share/releases) 下载 APK。发布包**只包含 `arm64-v8a`**。

- 支持 Android 7.0（API 24）及以上；目前只在 64 位 ARM 真机上验证。
- **32 位 ARM 设备与 x86 模拟器不在支持范围**：APK 里没有对应架构的原生库，系统会以 `INSTALL_FAILED_NO_MATCHING_ABIS` 拒绝安装。
- 可以覆盖旧版：`applicationId` 仍是 `com.fengling.share`，Flutter 版 `versionCode` 从 167 起，大于旧版 1.1.26 的 164。
- 想试未发布版本：下载 Actions 里「Flutter 构建」产出的 debug / release artifact，或按下一节自行构建。

发布证书 SHA-256 指纹（与旧 Kotlin 版一致）：

```
18:EF:1B:62:4E:F5:86:DA:7B:FA:CC:B8:F7:F4:30:70:C6:E0:39:A6:B5:6F:5F:29:A8:A2:C6:40:04:EA:E7:8E
```

可以用 `apksigner verify --print-certs <apk>` 核对再安装。

## 从源码构建

本项目以 GitHub Actions 构建为准（维护者环境里没有 Flutter / Android SDK）。本地构建需要：

| 依赖 | 版本 |
|---|---|
| Flutter | 3.50.1（stable） |
| JDK | 21 |
| Android SDK | platform 37、build-tools 37.0.0 |
| Gradle / AGP / Kotlin | 9.8.0 / 9.4.1 / 2.4.20（wrapper 与 `settings.gradle.kts` 已固定） |

```bash
cd flutter_app
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # freezed 产物不入库
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug --target-platform android-arm64
```

- `flutter_app/pubspec.lock` 必须与依赖变更一起提交。CI 在 `pub get` 后校验它没有被改写，发布流水线也会拦。
- release 签名口令只从环境变量 `FENGLING_KEYSTORE_PASSWORD` 或未跟踪的 `flutter_app/android/local.properties` 读；签名文件不入库。
- 完整发版流程见 [`docs/release-runbook.md`](docs/release-runbook.md)。

CI：

| 工作流 | 触发 | 作用 |
|---|---|---|
| `flutter-build.yml` | 改动 `flutter_app/**` | analyze / test / arm64 debug 与 release APK |
| `android-build.yml` | 改动 `app/**` 等旧工程 | 构建旧 Compose 客户端，保留到旧版退役 |
| `release.yml` | 推送 `v*` tag | 校验版本与签名，构建 APK，创建**草稿** Release |

## 项目结构

| 路径 | 说明 |
|---|---|
| `flutter_app/` | 新客户端（Flutter）。`lib/src/pages/` 页面，`network/` + `api/` HTTP，`realtime/` WebSocket，`design/` 组件与动效 token，`theme/` 主题与玻璃 |
| `app/` | 旧客户端（Kotlin + Compose，1.1.26）。功能参考，冻结 |
| `fengling-server/` | 后端：PHP `api.php` + Go WebSocket。**独立仓库**（`langyannb/fengling-server`），代码不在本仓库 |
| `docs/` | 文档索引、架构、发布手册、合规记录与归档 |
| `.github/` | CI 工作流、Issue 表单与 PR 模板 |

## 文档

- [文档索引](docs/README.md) — 按「给用户 / 给开发者 / 历史记录」分类
- [架构说明](docs/ARCHITECTURE.md) — 客户端分层、数据流与关键约束
- [贡献指南](CONTRIBUTING.md) — 环境、分支、提交信息、PR 要求与真机验证
- [行为准则](CODE_OF_CONDUCT.md)
- [安全策略](SECURITY.md) — 漏洞报告方式与已知的明文传输风险
- [更新日志](CHANGELOG.md)
- [发布手册](docs/release-runbook.md)

## 许可证与致谢

本项目以 [GNU GPL v3.0](LICENSE) 发布。UI 基础库 `prism_ui` 是 GPL-3.0，因此本仓库及其分发产物同样受 GPL-3.0 约束。

第三方组件与许可原文见 [NOTICE](NOTICE)，主要包括：

- [prism_ui](https://github.com/chen08209/prism_ui)（GPL-3.0，锁定 commit）
- [libmonet](https://github.com/deminearchiver/dart-flutter-packages/tree/main/packages/libmonet)（MIT）— HCT 色板
- [Flutter](https://github.com/flutter/flutter)（BSD-3-Clause）
- `liquidum`、`liquid_glass_widgets`（MIT）— 早期玻璃选型对比
- UI 交互与视觉参考了 [FlClash](https://github.com/concord-net/FlClash)（GPL-3.0），特此致谢。

## 已知限制

- 当前传输是明文 HTTP / WebSocket，没有 TLS。不要在不信任的网络上使用；见 [SECURITY.md](SECURITY.md)。
- 只发布 `arm64-v8a`，不提供 32 位与 x86 包。
- 仅支持 Android，没有 iOS / 桌面端。
- 玻璃 shader 在 API 24–28 预计走半透明纯色降级，这些版本未做真机验证。
