# 贡献指南

感谢参与风铃分享库。先读 [架构说明](docs/ARCHITECTURE.md)，再按下面的流程提交改动。
参与即表示同意 [贡献者行为准则](CODE_OF_CONDUCT.md)。

## 开发环境

构建以 GitHub Actions 为准，本机没有 Flutter / Android SDK 也能开发文档和 Dart 代码。要在本地跑完整检查，需要：

| 依赖 | 版本 |
|---|---|
| Flutter | 3.50.1（stable） |
| JDK | 21 |
| Android SDK | platform 37、build-tools 37.0.0 |
| Kotlin / AGP / Gradle | 2.4.20 / 9.4.1 / 9.8.0 |

```bash
cd flutter_app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

`freezed` 的 `*.freezed.dart` 不入库，改模型后必须重新生成；CI 在 analyze / test / build 前也会跑同一句。

## 分支策略

- `main` 是默认分支。当前 Flutter 重写主线为 `feat/m3-pages`，在它合入 `main` 之前，新改动请基于该分支。
- 一个分支只做一件事，命名 `<类型>/<范围>`：`feat/groups-pin`、`fix/chat-time`、`docs/architecture`。
- 不要直接向 `main` 推送。功能分支通过 PR 合入，发布由 tag 触发，见 [发布手册](docs/release-runbook.md)。

## 提交信息

采用 Conventional Commits，标题可以是中文：

```
<type>(<scope>): <一句话说明>
```

| type | 用途 |
|---|---|
| `feat` | 用户可见的新功能 |
| `fix` | 用户可见的问题修复 |
| `perf` | 性能 |
| `docs` | 文档、截图 |
| `test` | 测试 |
| `refactor` | 不改变行为的重构 |
| `style` | 格式、空白 |
| `chore` | 构建、依赖、杂项 |
| `ci` | 工作流 |

`scope` 用模块名：`browse`、`auth`、`groups`、`pm`、`notify`、`download`、`theme`、`realtime`、`config`、`ui`。

- 标题写「改了什么」，不写「update files」。
- 一次提交只做一件事；纯格式化不要混进功能提交。
- 破坏性变更在正文写 `BREAKING CHANGE:`，并在 PR 里说明升级影响。

## 提交前检查

PR 必须全部通过：

```bash
cd flutter_app
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos   # warning / error 为 0；info 不挡
flutter test
flutter build apk --debug --target-platform android-arm64
```

- `flutter analyze` 的 `info` 只报告，`warning` / `error` 会挡住合并。
- 改了 `pubspec.yaml` 就必须用 Flutter 3.50.1 重新生成 `pubspec.lock` 并在同一个 commit 提交；CI 会检查 lock 是否被 `pub get` 改写。
- 不要把 `keystore/`、`*.jks`、口令、服务器密钥、真实 token 提交进来。
- 贡献代码按 GPL-3.0 授权；引入新依赖前确认许可证与 GPL-3.0 兼容。

## 代码风格

- Dart 遵循 `flutter_lints`（`analysis_options.yaml`）；提交前跑 `dart format`。
- 新页面放在 `flutter_app/lib/src/pages/`，网络请求放 `api/` / `network/`，不要把 `http` 调用写进 widget。
- UI 只用 `prism_ui` 和本项目的 `design/` 组件；颜色、间距、圆角、动效从 `design/tokens.dart` 的 token 取值，不写裸的 `Color(0xFF…)` / `16.0`。
- **不引入动画库**。转场与微动效用 `AppMotion` / prism 已有能力，保持与现有页面一致。
- 状态用 Riverpod；业务状态机放在 `social/` 等 controller，页面只负责取数和呈现。
- 注释写「为什么」，不写代码已经说明的「做什么」。涉及协议、迁移、降级的注释尤其要写清楚。
- 改原生通道（`flutter_app/android/**/kotlin`）时，同步更新 [架构说明](docs/ARCHITECTURE.md) 和 `flutter_app/docs/` 里对应的协议文档。

## 真机验证

发布包只包含 `arm64-v8a`，请用 64 位 ARM 真机，先确认：

```bash
adb shell getprop ro.product.cpu.abi   # 应为 arm64-v8a
```

debug 包与已安装的正式包签名不同，不能覆盖升级。需要覆盖测试时，用 CI 产出的 release artifact（同一套签名；仓库没有配置签名 secret 时只会产出 debug 包）：

```bash
adb install -r fengling-<version>-arm64-v8a.apk
adb shell am start -n com.fengling.share/.MainActivity
adb logcat -s flutter
```

- 版本号不能降级：`versionCode` 必须大于设备上已装的版本。
- 改到登录态、主题或下载记录时，先装旧版产生真实数据，再覆盖安装新版，验证 [M4-3 迁移](flutter_app/docs/m4-3-migration.md) 的对应项。
- 提交 UI 改动时附截图或录屏，并说明设备型号、Android 版本与系统分辨率。
- 验完执行 `adb shell am force-stop com.fengling.share`，避免后台服务影响下一次测试。

## Issue 与 PR

- 用 [Issue 表单](.github/ISSUE_TEMPLATE/) 报 Bug / 提需求；Bug 里写清 App 版本、设备型号、Android 版本、复现步骤与日志。
- PR 按 [模板](.github/PULL_REQUEST_TEMPLATE.md) 填写：改了什么、怎么验证、是否影响老用户数据、截图。
- 一个 PR 只解决一个问题；顺手重构请单独提。
- 用户可见的变化同步更新 `CHANGELOG.md` 的对应小节；章节格式见文件开头。
- 安全问题不要开公开 issue，按 [SECURITY.md](SECURITY.md) 私密报告。
