# 风铃分享库（fengling-share）

分享库 Android 客户端。当前处于 Flutter 全量重写的 **M2：设计系统接入**。

**本项目整体以 [GNU GPL v3.0](LICENSE) 发布。** 使用了 GPL-3.0 的 `prism_ui`，
因此本仓库及其分发产物同样受 GPL-3.0 约束；第三方组件许可见 [NOTICE](NOTICE)。

## 目录

| 路径 | 说明 |
|---|---|
| `flutter_app/` | 新客户端（Flutter）。M2 只有主题演示页，没有业务页面。 |
| `app/` | 旧 Kotlin / Compose 客户端（1.1.26），保留作为功能参考，不再改。 |
| `keystore/fengling.jks` | 发布签名（alias `fengling`），口令不入库。 |
| `.github/workflows/` | 构建在 CI 上做，本地不出包。 |

## 版本

| 组件 | 版本 | 位置 |
|---|---|---|
| Flutter | 3.50.1（Dart 3.14.0） | `.github/workflows/flutter-build.yml` |
| AGP | 9.4.1 | `flutter_app/android/settings.gradle.kts` |
| Kotlin | 2.4.20 | `flutter_app/android/settings.gradle.kts` |
| Gradle | 9.8.0 | `flutter_app/android/gradle/wrapper/gradle-wrapper.properties` |
| compileSdk / targetSdk / minSdk | 37 / 37 / 24 | `flutter_app/android/gradle/libs.versions.toml` |
| applicationId / namespace | `com.fengling.share` | `flutter_app/android/app/build.gradle.kts` |

`versionCode` 从 164 起（旧版 1.1.26 的 versionCode 是 164），保证能覆盖升级。

发版流程（人工打 tag → CI 校验构建 → 草稿 Release）见
[`docs/release-runbook.md`](docs/release-runbook.md)，变更记录见 [`CHANGELOG.md`](CHANGELOG.md)。

## 构建

CI 上出 debug 包（本地没有 Flutter SDK，也没有 Android SDK）：

```bash
# 推功能分支即触发 .github/workflows/flutter-build.yml
git push origin <branch>
# 或手动触发
gh workflow run "Flutter 构建"
```

本地若已装 Flutter 3.50.1：

```bash
cd flutter_app
flutter pub get
flutter build apk --debug
```

签名：release 签名口令只从环境变量 `FENGLING_KEYSTORE_PASSWORD` 或未跟踪的
`flutter_app/android/local.properties` 的 `fengling.keystore.password` 读；
两者都没有时 release 退回 debug 签名，不会出无签名包，也不会把口令写进仓库。

## 主题系统（M2）

`flutter_app/lib/src/theme/` 是唯一的主题层：HCT 色板、尺寸 token、玻璃能力与
设置持久化都在这里；演示页 `lib/src/theme_demo_page.dart` 是当前唯一新增页面。
色板由 `libmonet`（MIT，含 9 种 Variant 与 2021/2025 两版 ColorSpec）计算，
UI / 动效 / 玻璃仍全部使用 `prism_ui`。

- 9 种色板样式：`TONAL_SPOT` / `VIBRANT` / `EXPRESSIVE` / `FIDELITY` /
  `CONTENT` / `NEUTRAL` / `MONOCHROME` / `RAINBOW` / `FRUIT_SALAD`。
- 浅色 / 深色 / 跟随系统；种子色与自定义色。
- Android 12+ 经 `fengling/dynamicColor` 读 `system_accent1`，低于 API 31
  或通道缺失时回退种子色。
- 旧 `fengling_settings` 的 `theme_mode` / `theme_color` / `custom_color` /
  `palette_style` / `color_spec` / `enable_blur` 经 `native.legacyPrefs` 一次性迁移。

### minSdk 与玻璃降级（已知风险）

**minSdk 保持 24，不做调整。** API 24–28 没有真机验证，玻璃在该区间预计走
fallback 路径（`ui.ImageFilter.isShaderFilterSupported == false`）：

- fallback 是「半透明纯色 + 圆角 + 边框高光」，不是关闭效果；与旧版 API<31
  的纯色半透明观感对齐。
- shader 加载失败 / 超时只降级一次，不重试、不抛异常、不白屏。
- 演示页会显示 `glassMode = shader | fallback | off`；调试可用页内开关或
  `flutter build apk --dart-define=GLASS_MODE=fallback` 强制降级。

真机结果、四类截图与未验证项见 [`flutter_app/docs/m2-theme.md`](flutter_app/docs/m2-theme.md)。

## 真机验证（本机 chroot 的宿主就是测试机）

真机上已装有 release 签名的 `com.fengling.share`，debug 签名装不上去，所以要用
release 包覆盖升级（版本号不能降，当前 164）。`system_server` 读不了 `/storage`，
APK 必须先落 `/data/local/tmp`：

```bash
nsenter -t 1 -m -- cp /storage/emulated/0/oc-test/fengling-m0-release.apk /data/local/tmp/m0.apk
nsenter -t 1 -m -- pm install -r /data/local/tmp/m0.apk
nsenter -t 1 -m -- am start -n com.fengling.share/.MainActivity
nsenter -t 1 -m -- screencap -p /storage/emulated/0/oc-test/shot.png
nsenter -t 1 -m -- logcat -d | grep -i "rendering backend"   # 确认 Vulkan / GLES
nsenter -t 1 -m -- am force-stop com.fengling.share
```

