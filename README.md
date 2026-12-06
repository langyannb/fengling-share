# 风铃分享库（fengling-share）

分享库 Android 客户端。当前处于 Flutter 全量重写的 **M0：骨架阶段**。

**本项目整体以 [GNU GPL v3.0](LICENSE) 发布。** 使用了 GPL-3.0 的 `prism_ui`，
因此本仓库及其分发产物同样受 GPL-3.0 约束；第三方组件许可见 [NOTICE](NOTICE)。

## 目录

| 路径 | 说明 |
|---|---|
| `flutter_app/` | 新客户端（Flutter）。M0 只有骨架 + 玻璃验证页，没有业务页面。 |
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

