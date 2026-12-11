# 发布手册（release runbook）

风铃分享库 Android 客户端的发版流程。对应工作流 `.github/workflows/release.yml`，
入口原则只有一条：**tag 由人工打，CI 只出草稿，不自动公开给任何人。**

- 构建在 GitHub Actions 上做（本机没有 Flutter / Android SDK）。
- 发布签名使用仓库外/CI secret 里的 `keystore/fengling.jks`（alias `fengling`）。
- 现有 `.github/workflows/flutter-build.yml` 只负责日常构建，不建 Release；发版不要改它。

---

## 0. 一句话流程

```bash
# 1) 改好 pubspec 版本与 CHANGELOG，合入发布分支
# 2) 人工打 tag 并推送 → 触发「发布 Release」
git tag -a v1.1.30 -m "风铃分享库 1.1.30"
git push origin v1.1.30

# 3) 等流水线绿，人工打开草稿核对正文与 APK，再决定是否 Publish
gh release view v1.1.30 --web
```

流水线会：校验版本 → analyze/test → 构建 release APK → 校验包名/版本/证书指纹
→ 用 `CHANGELOG.md` 同名小节（没有则按 feat/fix/perf 归纳提交）生成正文
→ 建 **草稿** Release 并附单个 arm64 安装包 `fengling-<version>-arm64-v8a.apk`。

---

## 1. 发版前检查清单

逐项打勾再打 tag。任何一项没过，流水线大概率也会拦，但别把 CI 当第一道检查。

### 版本号

- [ ] `flutter_app/pubspec.yaml` 的 `version: <versionName>+<versionCode>`：
      `<versionName>` 与计划打的 tag 完全一致（tag 去掉 `v` 和 `-rc/-beta` 后缀）。
- [ ] `versionCode >= 164`（旧 Kotlin 1.1.26 是 164，低于它装不上去）。
- [ ] `versionCode` **大于**上一个发布 tag 的 versionCode。当前上一发布是
      `v1.1.22`（旧 Kotlin，versionCode 160）；当前工作值是 `1.1.29+167`。
- [ ] 若这次改了 `pubspec.yaml`，`flutter_app/pubspec.lock` 已用 Flutter 3.50.1
      重新生成并放同一个 commit（CI 在 `pub get` 后校验，lock 被改写即失败）。

```bash
grep '^version:' flutter_app/pubspec.yaml
git tag -l 'v*' | sort -V
git show v1.1.22:app/build.gradle.kts | grep versionCode   # 旧版 tag 从 app/build.gradle.kts 取
git show v1.1.29:flutter_app/pubspec.yaml | grep '^version:'  # Flutter tag 从 pubspec 取
```

- [ ] `CHANGELOG.md` 有本版本小节（`## [<versionName>] - ...`），正文是用户能读懂的
      变化，不是提交标题堆。

依赖锁：`flutter_app/pubspec.lock` 已入库，CI 在 `flutter pub get` 后校验它没有被
改写，发布流水线打 tag 后也校验。有意升级依赖时必须用同一个 Flutter 3.50.1 重新生成
lock，并与 `pubspec.yaml` 同 commit 提交。当前 `prism_ui` 的 `ref` 与 `resolved-ref`
都是 `ace24ee…`，确认锁在固定 commit。

### 构建与迁移

- [ ] 依赖与代码生成通过：`flutter pub get` → `dart run build_runner build --delete-conflicting-outputs`
      → `flutter analyze`（只允许 error 挡）→ `flutter test`。
- [ ] **迁移就绪**：旧版 `fengling_settings`（`theme_mode`/自定义色等）经
      `native.legacyPrefs` 一次性迁移的路径在真机上验证过；账号 token 的
      `SharedPreferences` 键未改。升级后不能出现「掉登录」或「主题回到默认」。
- [ ] 已知未迁移/不可迁移项已写进 CHANGELOG。

### 包与签名

- [ ] `applicationId = com.fengling.share`（与旧版一致，才能覆盖升级）。
- [ ] 签名证书 SHA-256 =
      `18:EF:1B:62:4E:F5:86:DA:7B:FA:CC:B8:F7:F4:30:70:C6:E0:39:A6:B5:6F:5F:29:A8:A2:C6:40:04:EA:E7:8E`
      （alias `fengling`，`CN=FengLing Share`）。流水线会对 keystore 和最终 APK 各校验一次。
- [ ] release 包不是 debug 签名（本流水线在缺 secret 时直接失败，不退回 debug）。
- [ ] Release 附件只有一个：`fengling-<version>-arm64-v8a.apk`；32 位 ARM 设备与
      x86 模拟器不再提供安装包（正文有一句说明）。
- [ ] 包内 `lib/` 只有 `arm64-v8a`（流水线校验）。打包过滤在
      `flutter_app/android/app/build.gradle.kts` 的 `ndk.abiFilters`：
      `--target-platform android-arm64` 只决定编哪份引擎（Flutter 3.50.1 起不限制
      APK 里的 `lib/`）。versionCode 直接用 pubspec 的值，没有 ABI 偏移。
- [ ] 真机覆盖升级验证：先装上一发布版，再装本次 `fengling-<version>-arm64-v8a.apk`
      （arm64 设备），确认能覆盖、登录态在、主要页面能打开。
- [ ] 站内更新配置：后台 `version_update` 用同一个 APK 文件——只填 `url` 即可；
      填 `apks` 时只放 arm64-v8a 一项、`url` 与它指向同一地址（服务端不填 `url`
      时自动补 arm64 那一项）。客户端遇到非空 `apks` 但无匹配架构会报
      「当前设备架构暂无安装包」，不会退回 `url`。

### 合规（见第 5 节）

- [ ] H1（明文 HTTP）/ H2（配置无签名）：**已知并接受**（用户 2026-12-07 决定不上域名、
      不上 HTTPS），不阻塞本次发版；原因与影响见第 5.1 节。
- [ ] H3（隐私政策）与 H4（`/config.json` 404 + 地址硬编码）仍须解决；未解决时本次
      只能停在草稿/内测，**不得点 Publish**。
- [ ] `docs/release-compliance-audit.md` 的 F1/F2（S3 key 已在公开仓库泄露）
      已轮换完成，公开仓库里没有仍可用的凭据。
- [ ] 公共仓库不额外上传 debug APK（审计 M6）；本流水线只传 release 包。

---

## 2. 打 tag

tag 是发布事实来源，打了就不要动。用附注 tag（`-a`）。

```bash
cd /root/projects/MyComposeActivity
git fetch --tags --force
git checkout <要发布的提交>          # 通常是 main / feat/m3-pages 的发布提交
git log -1 --oneline

# 确认 pubspec 与 CHANGELOG
grep '^version:' flutter_app/pubspec.yaml
grep -n '^## \[' CHANGELOG.md | head

# 打 tag 并推送（推送即触发发布流水线）
git tag -a v1.1.30 -m "风铃分享库 1.1.30"
git push origin v1.1.30

# 观察
gh run list --workflow="发布 Release" --limit 3
gh run watch
gh release list --limit 5
```

预发布：`git tag -a v1.2.0-rc1 -m "风铃分享库 1.2.0 RC1"`。tag 后缀 `-rc`/`-beta`
会让流水线把 Release 标成 prerelease；正文版本仍取 `1.2.0`，pubspec 也写 `1.2.0+NN`。
**rc 之后正式版必须再用一个新 versionCode。**

手动重跑（不改 tag、不重新打）：

```bash
# 必须以 tag 为 ref，否则流水线会拒绝（避免把分支头当发布源）
gh workflow run "发布 Release" --ref v1.1.30
```

重跑是幂等的：已存在的草稿会被更新说明并覆盖附件；**如果 Release 已公开，流水线会
直接失败**，避免误改线上发布。

只验证构建、不建 Release（试跑）：

```bash
gh workflow run release.yml --ref <分支> -f dry_run=true
```

`dry_run` 会用 `pubspec.yaml` 的版本跑完整套构建与产物校验，产物作为 1 天期的
workflow artifact 上传，不创建 Release、不需要 tag。注意 GitHub 要求
`workflow_dispatch` 的 workflow 先存在于默认分支，`release.yml` 合并到 `main`
之前这条命令会 404。

---

## 3. 公开 / 放弃草稿

```bash
# 核对正文、版本号、附件 APK（可先下载再对 sha256）
gh release view v1.1.30 --web
# 确认无误后在网页点 "Publish release"

# 放弃一个草稿（还没公开）：
gh release delete v1.1.30 --yes
```

草稿阶段发错了可以改：删掉草稿、修代码、重新打同名 tag（草稿未公开，版本号可复用）。
**一旦公开，见第 4 节。**

---

## 4. 回滚

### 4.1 还在草稿阶段（推荐路径）

```bash
gh release delete v1.1.30 --yes          # 删草稿
git tag -d v1.1.30
git push origin :refs/tags/v1.1.30       # 删远端 tag

# 修复后重新打（同一个 versionCode 可以再用，因为没发出去）
git tag -a v1.1.30 -m "风铃分享库 1.1.30"
git push origin v1.1.30
```

### 4.2 已经公开

- **不要移动或删除已公开的 tag**：用户、第三方缓存和 Release 页面可能已经引用了
  该 tag 的 SHA；删除再推一个同名 tag 会让「同版本号对应两份源码」。
- 正确做法：把坏的 Release 标为 pre-release 或补一段「已知问题」说明，然后**发一个
  更高 versionCode 的补丁版**（例如 `1.1.31+168`）。APK 装了就无法远程回滚，只能靠
  新版本覆盖。
- 只删错的附件（不删 tag）：

```bash
gh release delete-asset v1.1.30 fengling-1.1.30-arm64-v8a.apk --yes
```

---

## 5. 合规风险：已接受 vs 仍需解决

来自 `docs/release-compliance-audit.md` 的 4 条 H 级问题，现在分成两类：
**5.1 已由用户决定接受，不再阻塞发布；5.2 仍需解决，未解决前只能停在草稿/内测，
不得点 Publish。**

### 5.1 已接受的风险（用户决定，不阻塞发布）

#### H1. 全链路明文 HTTP —— 已接受

- 决定：**2026-12-07，用户明确不申请域名、不上 HTTPS。** 生产端点继续使用
  `http://` / `ws://`，release 保留 `usesCleartextTraffic="true"`。
  此前「必须上 TLS」的闸门作废，本条不再挡打 tag，也不挡 Publish。
- 现状：`flutter_app/android/app/src/main/AndroidManifest.xml` 允许明文；
  `lib/src/config/server_config.dart` 的 `defaultApiBase` 与 `api`/`ws`/`captcha` 端点均为明文。
- 实际影响（接受的是什么）：登录密码、邮箱验证码、`token`、卡密、私信与聊天内容、
  上传的图片/视频在公共 Wi-Fi、运营商链路或任何中间人位置可被读取；也可被篡改。
  商店审核若追问明文流量，需要单独解释。
- 重新评估的触发条件（任一出现就把本条改回阻塞项）：
  1. 申请了域名或任何形式的上 TLS；
  2. 出现实际的窃听/篡改事件或用户投诉；
  3. 目标商店明确以明文流量拒审；
  4. 引入要求 HTTPS 的第三方 SDK / 支付 / 登录能力。

#### H2. 远程配置无签名（可被中间人改写服务器地址）—— 已接受

- 决定：同上，**2026-12-07 用户决定不上 HTTPS**，因此配置通道继续是明文、
  无签名，本条不再作为发布阻塞项。
- 现状：`lib/src/config/server_config.dart` 的 `refresh()` 直接采用远端
  `api`/`ws`/`captcha`，无 HTTPS 校验、无签名；`configUrl` 也是明文。
- 实际影响（接受的是什么）：中间人返回一份配置，就能把后续登录凭据、聊天流量
  引到攻击者服务器；客户端无法分辨。
- 重新评估的触发条件：与 H1 相同；另加一条——若服务端先具备了稳定的
  `/config.json`（见 H4），可优先做「只接受与 `configUrl` 同 origin」的低成本约束，
  不依赖 HTTPS 也能缩小改写面。

### 5.2 仍需解决（阻塞公开发布）

#### H3. 没有隐私政策

- 现状：全仓库检索「隐私 / privacy」0 命中；无隐私页、无首次同意。
- 实际采集：邮箱、用户名/昵称/头像/简介、QQ 号、设备厂商/型号/Android 版本/ABI/
  崩溃堆栈、明文 `token`（SharedPreferences）、上传的图片视频与私信内容。
- 影响：上架会被拒；国内《个人信息保护法》要求「告知—同意」，属实质违规。
  已有专门批次在补，未落地前仍按阻塞处理。
- 「已解决」的定义：隐私政策文本（采集项、用途、存储位置、第三方 S3/邮箱、
  删除与注销渠道）+ App 内入口（设置页）+ 首次启动同意页 + 商店文案；
  注销入口可用。
- 阻塞规则：无隐私政策或无首次同意 → 不 Publish（可留在草稿/内测）。

#### H4. 远程配置未落地：`config.json` 404 且地址硬编码

- 现状：`curl http://43.248.184.131:9845/config.json` 返回 404；
  `lib/src/config/server_config.dart` 的 `defaultApiBase` 仍把生产 `api`/`ws`/`captcha`
  明文打进 APK；改服务器仍必须重新发版。
- 影响：远程配置能力等于没有；「藏地址」也没收益（地址就在 APK 里可读）。
  **这不依赖 HTTPS**：是服务端缺文件 + 客户端把地址写死，属代码/部署问题。
- 「已解决」的定义：服务端提供 `/config.json`（`Cache-Control: no-cache`），
  `server_config.dart` 的 `defaultApiBase` 只作引导地址，运行地址来自远端；换服务器不需要发版。
- 阻塞规则：`/config.json` 仍 404 或地址仍硬编码 → 不 Publish（可留在草稿/内测）。

---

## 6. Secret 与签名证书

流水线只用**已存在**的两个 secret，不需要新增：

| secret | 用途 |
|---|---|
| `KEYSTORE_BASE64` | `keystore/fengling.jks` 的 base64；缺失时流水线直接失败 |
| `KEYSTORE_PASSWORD` | keystore 与 alias `fengling` 的口令（两者相同） |

- 证书指纹写死在 `.github/workflows/release.yml` 的 `EXPECTED_CERT_SHA256`：
  `18:EF:1B:62:4E:F5:86:DA:7B:FA:CC:B8:F7:F4:30:70:C6:E0:39:A6:B5:6F:5F:29:A8:A2:C6:40:04:EA:E7:8E`
  （`CN=FengLing Share, OU=Mobile, O=FengLing, L=Shanghai, ST=Shanghai, C=CN`，
  有效期 2026-08-01 → 2126-07-08）。
- **换证书 = 放弃覆盖升级**：装过旧版的用户必须先卸载才能装新包，数据会丢。
  除非万不得已不要换；换了要同时改 workflow、本手册，并写明用户需卸载。
- keystore 目前只有本机一份 + 两个 CI secret。**必须做离线备份**；丢了就再也发不出
  能覆盖升级的版本。

---

## 7. 版本号策略（1.1.29+167 之后）

`versionName` 语义化，`versionCode` 单调递增，两者没有算术对应关系。

| 变更类型 | versionName | versionCode | tag |
|---|---|---|---|
| 修 bug（兼容） | `1.1.30` | `168` | `v1.1.30` |
| 加功能（兼容） | `1.2.0` | `169` | `v1.2.0` |
| 不兼容 / 大改 | `2.0.0` | `170` | `v2.0.0` |
| 预发布 | `1.2.0` | `171` | `v1.2.0-rc1` |
| 预发布转正式 | `1.2.0` | `172` | `v1.2.0` |

规则：

1. `versionCode` 每次产出「可能装到设备上的包」就 +1，rc 也算；**永不复用、永不回退**。
2. `versionCode` 只保证单调递增，不要求与 `versionName` 有任何倍数/拼接关系。
   历史上 1.1.26 是 164、1.1.29 是 167，差值是人为留的余量，可以接受。
3. `versionName` 的 MAJOR 只在协议/数据不兼容、必须强制升级时加；MINOR 加功能；
   PATCH 修 bug。发布前只改 `pubspec.yaml` 的 `version:` 一处。
4. tag 的版本部分必须等于 `versionName`；预发布可以带 `-rc1`/`-beta1`，正文与
   比较仍用去掉后缀的版本。
5. 一个 `versionCode` 对应一次公开；草稿没公开时可以复用（见 4.1）。

---

## 8. 发布前仍缺的东西（已知限制，别当成已完成）

- **release 的 Java/Kotlin 层已经开了 R8，不是「未开混淆」**：Flutter 3.50.1 的
  Gradle 插件在 release 上默认设置 `isMinifyEnabled = true` +
  `isShrinkResources = true`，并使用 `proguard-android-optimize.txt`
  （`packages/flutter_tools/gradle/src/main/kotlin/FlutterPlugin.kt`，3.50.1 tag）。
  实测 2026-12-07 的 CI release 包：`classes.dex` 只有 2.5 MB，原始
  `Lcom/fengling/share/*` 只剩 manifest 组件（MainActivity / 服务 / 广播），
  资源名被压成 `res/-B.png` 形态。审计报告 M3 只看 `app/build.gradle.kts`，结论已过时。
  Dart AOT 符号仍未混淆（构建没传 `--obfuscate`），但 GPL 全开源，混淆不用于保护
  逻辑；R8 的名字压缩顺带减小 dex，去掉反而变大。
- **Release 只出 arm64-v8a（2026-12-07 起）**：体积大头是 `libflutter.so` +
  `libapp.so`，单 ABI 已经去掉另外两份引擎。arm64 包实测 `21,729,509` 字节
  （lib/ `19,220,160`，占 88.5%；`libapp.so` 7,734,232 + `libflutter.so`
  11,346,352 + 两个小库）；通用包曾是 `58,846,769` 字节。32 位 ARM 与 x86 模拟器
  不再提供安装包：32 位设备占比极低，x86_64 只有模拟器/极少数 x86 平板会用，
  多一个附件容易被错装；需要的开发者用 debug 包或本地构建。客户端 `version.apks`
  数组与按 ABI 选包能力保留，服务端继续只下发 arm64 一项即可。要再小可上 AAB，
  但 GitHub 直发用不上。
- **Flutter 3.50.1 起 `--target-platform` 不再限制 APK 内的 `lib/`**：只用
  `flutter build apk --target-platform android-arm64` 仍然打出三 ABI 的胖包（实测
  2026-12-07：`lib/` 里有 arm64-v8a/armeabi-v7a/x86_64）。单 ABI 产物要靠
  `android/app/build.gradle.kts` 的 `ndk.abiFilters`（本项目 clear 后只加 arm64-v8a），
  `--target-platform` 只负责选编哪份引擎。流水线的 `lib/` 校验是这条的回退闸门。
- **Release 附件在公开仓库里是公开的**（草稿阶段只对有写权限的人可见）；
  现有 `flutter-build.yml` 仍把 debug/release APK 作为 workflow artifact 上传，
  公共仓库里任何登录账号都能下载（审计 M6），发版前应改成私有或缩短保留期。
  `REQUEST_INSTALL_PACKAGES` 的站内更新也会被商店审核单独追问。
- **analyze 只档 error**：warning/info 不拦发布，靠人工在清单里过一眼。
- **CI 不签名 git tag**（无 SSO/GPG）；有需要再给 tag 加签名，并在流水线校验。
- **没有「发布后监控/回滚」通道**：装到用户手机上的版本无法远程回滚，只能发更高
  versionCode 的修复版；崩溃上报依赖旧版 `CrashReporter` 路径，Flutter 版是否接齐
  需要在发版前确认。
