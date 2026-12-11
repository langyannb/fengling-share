# M3 第二阶段：账号系统、个人页与设置

范围：登录/注册/邮箱验证码/验证邮箱/改密码、个人页、设置、登录态与旧数据迁移。
不碰群聊/私聊/通知/下载中心，不改 `fengling-server/`。

## 结构

| 文件 | 职责 |
|---|---|
| `lib/src/auth/auth_session.dart` | 登录态唯一可变源：restore / save / updateUser / signOut / 401 |
| `lib/src/auth/auth_gate.dart` | 根路由：splash → 校验 token → 首页或登录页；401 清栈 |
| `lib/src/auth/auth_validators.dart` | 纯函数表单校验（登录/注册/邮箱/密码/昵称/简介/验证码） |
| `lib/src/auth/auth_errors.dart` | 后端 `msg`/`code` → 人话，不对所有失败报“登录失败” |
| `lib/src/auth/code_countdown.dart` | 验证码 60s 倒计时状态（纯逻辑 + ChangeNotifier） |
| `lib/src/auth/widgets/auth_ui.dart` | 错误条、密码框（眼睛）、base64 图形验证码（点击刷新） |
| `lib/src/pages/login_page.dart` | 账号/邮箱 + 密码登录、注册入口、找回密码说明 |
| `lib/src/pages/register_page.dart` | 图形验证码 → send_code → register（注册即登录） |
| `lib/src/pages/profile_page.dart` | 我的：头像/昵称/简介/标签/邮箱状态 + 编辑 + 设置 + 调试开关 |
| `lib/src/pages/edit_profile_page.dart` | 昵称/简介编辑；标签只读 |
| `lib/src/pages/settings_page.dart` | 改密码、验证邮箱、主题、清缓存、关于、退出登录 |
| `lib/src/pages/change_password_page.dart` | user_password（原密码 + 新密码） |
| `lib/src/pages/email_verify_page.dart` | email_verify_send（图形验证码）→ email_verify |
| `lib/src/pages/about_page.dart` | version / notice_get / about_config_get 三个只读配置 |
| `lib/src/pages/splash_page.dart` | 启动校验期间的全屏页 |
| `lib/src/site/site_providers.dart` | 关于页三次请求的 provider（`retry: noProviderRetry`） |
| `lib/src/models/auth.dart` | AuthResult / Captcha / NoticeConfig / AboutConfig |
| `lib/src/storage/auth_store.dart` | token/user 存储；迁移标记；损坏 JSON 返回 null |
| `lib/src/config/migration_bridge.dart` | 一次性旧版 prefs 迁移 |
| `lib/src/network/api_client.dart` | 401 回调、multipart 上传、原有信封错误映射 |
| `lib/src/api/fengling_api.dart` | login/send_code/register/captcha/email_verify*/user_*/logout/notice/about |
| `lib/src/app.dart` | `home: AuthGate`、`navigatorKey: prism.rootNavigatorKey` |
| `lib/src/pages/shell_page.dart` | 我的 tab 换成 `ProfilePage` |

## 登录态（核心）

### 存储 key 与旧版一致

旧 Kotlin `UserStore` 的真实实现：

- prefs 文件：`fengling_user`
- token key：`token`
- user key：`user`（JSON）
- 另有 `recent_accounts` / `account_vault`

Flutter 的 `shared_preferences` 落在 `FlutterSharedPreferences.xml`，插件自动加 `flutter.`
前缀，和旧文件不同。启动时 `LegacyPrefsMigration` 经 `native.legacyPrefs` 通道把旧文件
里的四个 key 搬进 Flutter 存储。

### 一次性迁移标记（必须）

旧 token 迁进来后，用户主动退出登录会清掉 Flutter 的 `token`，但旧 `fengling_user.xml`
里的 token 还在。如果每次启动都迁移，退出登录等于失效。所以迁移成功/旧文件没有 token
时都写 `legacy_auth_migrated=true`，此后不再读旧文件。单测覆盖“迁移后退出，下次启动
不会把旧 token 迁回来”。

### 启动与 401

1. `main` 里 bootstrap 完成迁移；`AuthGate` 首帧显示 splash。
2. 有 token → `user_me` 校验：成功进首页；401 回登录页并提示“登录已过期”。
   网络失败但有本地缓存用户时先进首页（离线可用），没有缓存才回登录页。
3. `ApiClient` 收到 401/“登录已失效”时：清本地 token → 回调
   `AuthSession.handleUnauthorized` → 状态切未登录。
4. `AuthGate` 直接监听 `AuthSession`（不是只在 build 里 `ref.listen`），状态变化后用
   `prism.rootNavigatorKey.currentState?.popUntil(isFirst)` 清掉所有压栈页面，再显示登录页。

> 真机发现：只依赖 build 里的 `ref.listen` 时，从压栈页面（编辑资料）触发 401，
> home 不重建，页面清不掉，用户停在原页只看到一条错误文案。改成会话直监听 + 全局
> navigatorKey 后复测通过（见下方证据）。

## 页面行为

- **登录**：账号/邮箱 + 密码；字段级校验；错误文案按后端 `msg` 映射
  （`用户名或密码错误` → `账号或密码不正确`，封禁/验证码/邮箱已注册等各有文案）。
  登录契约不接收图形验证码，所以登录页不放装饰性验证码；验证码只在
  `send_code` / `email_verify_send` 这两个真正校验它的接口上用。
- **注册**：邮箱格式、6 位数字验证码、用户名 `3-20` 位字母数字下划线、密码 >= 6、
  两次密码一致；图形验证码点击图片/刷新按钮换一张；发送成功后 60s 倒计时并换新
  验证码（captcha 一次性）；重复邮箱提示“这个邮箱已经注册过了”。
- **验证邮箱**：`email_verify_send`（带图形验证码）→ `email_verify`；成功后更新本地
  user，个人页状态立即变“已验证”。
- **修改密码**：原密码 + 新密码 + 确认；成功弹窗后返回。
- **个人页**：头像圆形裁剪、昵称/用户名/管理员标签、简介、标签 chips、邮箱与验证状态、
  注册时间。点头像从相册选图（`image_picker`）→ `user_avatar` multipart → 本地 user
  avatar 更新。编辑页可改昵称/简介。标签只读（见缺口）。
- **设置**：账号安全、主题（M3g 起为正式外观设置页 AppearancePage）、清除缓存（
  `DefaultCacheManager().emptyCache()` + 内存 imageCache）、关于、退出登录。
- **关于**：`version` + `notice_get` + `about_config_get` 顺序请求；公告是 HTML，
  页面去标签后按纯文本展示，不渲染 HTML。
- **键盘/空态/底栏**：表单提交前 `unfocus`；注册/登录用 `ListView` + viewInsets 底部
  留白；我的 tab 列表底部留 128dp，避开 80dp 导航栏。

## 测试

新增/更新：

- `test/config/migration_test.dart`：四 key 迁移、已有 token 不覆盖、缺 token 记标记、
  损坏 user JSON、迁移后退出不二次迁移。
- `test/auth/auth_session_test.dart`：save、启动成功、无 token、401、网络失败有/无缓存、
  updateUser、handleUnauthorized。
- `test/network/api_client_test.dart`：401 清 token + 回调一次；403 不触发；multipart
  带 `file` 字段和 Bearer。
- `test/auth/validators_test.dart`：登录/邮箱/用户名/验证码/昵称/简介/确认密码。
- `test/auth/countdown_test.dart`：倒计时递减、到 0、通知次数。
- `test/auth/auth_errors_test.dart`：高频错误映射、未知文案保留、401/网络/服务端。
- `test/api/auth_api_test.dart`：login/register/send_code/email_verify_send/email_verify/
  user_update/user_avatar/user_password/logout/captcha/notice/about 的请求形态与解析。

## CI

- Flutter run `47691994806`（commit `3860cc1`，最终提交）：
  `flutter analyze` **No issues found**，`flutter test` **140 tests passed**，
  debug + release APK 构建成功。
- Android run `47691994815`（同 commit）：`assembleRelease` / `assembleDebug` 成功。
- 真机截图分别取自 `11182e8`（登录/注册/我的/设置）与 `62b4f0c`（401 修复后的
  expired / 错误密码）release 包；两版 UI 相同，后者只改 401 清栈。
- release 包 versionName `1.1.27` / versionCode `165`，同签名 `pm install -r` 覆盖成功。

## 真机验证（PHK110 / Android 16，1240x2772 / 560dpi）

| 场景 | 证据 |
|---|---|
| 登录页 | `docs/screenshots/m3b-login.png` |
| 注册页（图形验证码） | `docs/screenshots/m3b-register.png` |
| 我的页（旧 token 迁移后，真实昵称/头像/标签/邮箱已验证） | `docs/screenshots/m3b-profile.png` |
| 编辑资料 | `docs/screenshots/m3b-edit.png` |
| 设置页 | `docs/screenshots/m3b-settings.png` |
| 会话失效：从「编辑资料」保存触发 401 → 清栈回登录页并提示 | `docs/screenshots/m3b-login-expired.png` |
| 错误密码：明确文案「账号或密码不正确」 | `docs/screenshots/m3b-wrong-password.png` |

### token 迁移真机证据

1. 新包安装后、首次启动前，Flutter prefs 里**没有** `flutter.token` / `flutter.user`，
   也没有 `legacy_auth_migrated`；旧文件 `fengling_user.xml` 仍有 token
   `6b8e61e1…b1c0`。
2. 启动新包后直接进首页（不是登录页），我的页显示 **浪颜**、QQ 邮箱头像、
   `最帅之人`/`彭于晏` 标签、`langyannb@qq.com` 已验证。
3. 启动后再读 Flutter prefs：出现 `flutter.token`、`flutter.user`、
   `legacy_auth_migrated=true`。旧 `fengling_user.xml` 未被改动。

### 401 真机证据

1. 用旧 token 启动 → 把 Flutter token 改成 `expired-deadbeef` 并删掉缓存 user，
   重开 App：直接登录页 + “登录已过期，请重新登录”。
2. 正常登录后，从服务端 `logout` 该 token（模拟会话被踢），进入「编辑资料」点保存：
   `user_update` 401 → 自动清掉编辑页回到登录页 + “登录已过期，请重新登录”
   （修复前会停在编辑页，见 `m3b-login-expired.png`）。

## 未实现 / 未验证 / 服务端限制

1. **标签不可编辑**：`user_update` 契约只有 nickname/bio/avatar；普通用户没有改 tags
   的接口（只有管理端 `admin_user_tags_set`）。个人页与编辑页展示标签，并明确写
   “标签由管理员设置”。
2. **未登录找回密码做不了**：`send_code?purpose=reset` 能发码，但服务端没有消费
   reset 验证码的接口（`reset_password` 返回 `404 未知操作`，CONTRACT-NOTES §6.1）。
   登录页「忘记密码？」给的是明确说明；已登录下的三段能力落在设置页：
   `email_verify_send` → `email_verify`（验证邮箱）与 `user_password`（改密码）。
3. **注册倒计时截图缺失**：真机上 `send_code` 每次都返回
   `邮件发送失败, 请稍后重试`，包括直接调用 API 发给账号自己的
   `langyannb@qq.com`（purpose=reset）也失败，说明线上邮件发送当前不可用，不是客户端
   问题。倒计时逻辑有单测；无法在不伪造的前提下截到“发送成功后的 60s”真实画面。
   因此 `m3b-register.png` 只有验证码与表单，没有倒计时。
4. **头像上传 / 昵称保存未在真机执行**：会改生产账号资料。multipart 请求形态、
   `user_update` 字段裁剪均有单测；头像相册选择与上传代码路径未真机点过。
5. **邮箱验证发送未真机跑通**：同第 3 点，邮件服务当前失败。
6. **真机测试副作用**：为验证 401，测试期间对 `zjyzjy`（浪颜）和 `qq521334481`（览夜）
   两个会话调用了服务端 `logout`，这两个 token 已失效，需要重新登录；密码没有留存，
   未做自动恢复。`action` 测试账号的 token 未动。
7. 登录页没有图形验证码：登录契约不校验它，放一个不提交的验证码只会误导。
8. 关于页公告按纯文本展示，不执行 HTML；如果需要富文本，后续引入安全渲染组件。
