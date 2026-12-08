import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../pages/page_bar.dart';
import '../theme/tokens.dart';

/// 隐私政策的当前版本号。用户同意的是这个版本；以后政策有实质变化时把数字加一，
/// 启动时会重新征求同意（[PrivacyConsentGate] 比对 prefs 里的值）。
const int privacyPolicyVersion = 1;

/// 政策正文。直接编译进 App，不读 asset、不引入 Markdown 依赖：
/// 正文只有标题和列表两种结构，[PrivacyPolicyPage] 自己按行渲染即可。
///
/// 主体信息已填：浪颜（个人）/ langyannb@qq.com，生效日期 2026-12-07。
/// 换主体时改第十节与「引言」里的定义，并参考 flutter_app/docs/privacy-policy.md。
const String privacyPolicyText = '''
# 风铃分享隐私政策

版本：v1.0
生效日期：2026 年 12 月 7 日
适用产品：「风铃分享」Android 客户端（Flutter 版与旧版 Kotlin 客户端）及配套服务

## 一、引言

「风铃分享」是一个软件分享库，提供软件信息浏览、下载链接、账号资料、群组聊天与私信等功能。本政策说明我们收集哪些信息、为什么收集、保存在哪里、保留多久，以及你可以怎样查看、修改和删除这些信息。

请在注册或登录前完整阅读本政策。浏览公开的软件与评论不需要账号；发表评论、群聊、私信等需要账号的功能，在注册或登录前请先阅读本政策。如果你不同意本政策，请不要注册、登录或使用需要账号的功能。本政策中的「我们」指运营者浪颜（个人）。

## 二、我们收集的信息与用途

### 1. 注册与登录

- 邮箱：用于接收注册验证码、验证邮箱归属和找回账号。注册时必填。
- 邮箱验证码：用于确认邮箱确实属于你，5 分钟内有效，一次性使用。
- 用户名、昵称与密码：用于创建账号和登录。密码在服务端只保存不可逆的 bcrypt 哈希，我们不保存明文密码，也无法还原你的密码。
- 登录令牌（token）：登录成功后由服务端签发，保存在设备本地，用于保持登录状态；退出登录时清除。

### 2. 个人资料

- 昵称、简介与头像：由你主动填写或上传，用于在个人主页、群聊和私信中展示。
- 标签：由管理员设置，客户端只读。
- 头像图片：上传后保存在对象存储；如果邮箱是 QQ 邮箱且你没有上传头像，客户端会用邮箱中的 QQ 号向腾讯的公开头像服务请求一张头像（见「第三方服务」）。
- 投稿人 QQ 号：由管理员在后台录入，用于展示投稿名单并生成公开头像；该 QQ 号不会通过公开接口直接返回给客户端。

### 3. 群组、私信与投稿

- 群聊和私信的文字、图片、视频：用于消息展示与历史记录，消息内容保存在服务端数据库，图片和视频保存在对象存储。
- 上传的图片和视频使用公开可读的链接：任何拿到链接的人都可以访问。请不要上传身份证件、住址、联系方式等敏感内容。
- 「反馈和谐」：匿名提交的反馈内容、所反馈的软件名称，以及你在反馈框里主动填写的联系方式（可选）。服务器同时会记录提交时的 IP 地址，仅用于频率限制和防滥用。

### 4. 设备信息与日志

- 服务器在处理请求时会记录 IP 地址、User-Agent（客户端标识）和 Referer，用于限流、防滥用、故障排查和下载统计。
- 当前 Flutter 客户端不采集设备型号、IMEI、MAC 地址、通讯录、位置、应用列表等信息，也未接入第三方统计、广告或推送 SDK。
- 旧版 Android 客户端（Kotlin 版）在发生崩溃时会生成崩溃日志，内容包括设备厂商与型号、Android 版本、App 版本和崩溃堆栈，并在下次启动时上传到服务器。Flutter 版目前没有崩溃上报功能。

### 5. 保存在设备本地的数据

- 登录令牌、最近登录账号、主题设置、实时消息游标、下载记录，以及图片和视频的磁盘缓存，保存在设备本地。
- 你可以在系统设置中清除应用数据，或在 App 内退出登录、到「设置 → 存储」清理图片缓存。

## 三、我们如何使用这些信息

- 创建账号、登录、验证邮箱、找回账号；
- 同步并展示你的昵称、头像、简介等资料；
- 提供群组聊天、私信、消息通知与历史记录；
- 发送邮箱验证码；
- 防止刷验证码、刷反馈、恶意注册等滥用行为；
- 排查崩溃与故障，改进稳定性；
- 在法律法规要求时配合有权机关的合法要求。

我们不会出售你的个人信息，也不会把这些信息用于广告画像或与上述目的无关的用途。

## 四、信息的存储位置与保留期限

- 账号、资料、消息、反馈和崩溃日志保存在运营者自建服务器的数据库中，服务器位于中国境内。
- 头像、群聊图片和群聊视频保存在雨云对象存储（rains3）的 cn-nb2 区域，同样位于中国境内。
- 邮箱验证码 5 分钟内有效，过期后不再用于验证。
- 账号信息在账号存续期间保留。退出登录只清除设备上的登录令牌，不删除服务端数据。
- 崩溃日志和「反馈和谐」目前没有自动到期删除机制，由管理员在处理完问题后手动清理。
- 群聊、私信及其图片、视频在账号存续期间保留，除非你、群主或管理员删除。
- 删除账号后，服务端会删除账号记录和登录会话；但已经发出的群聊/私信消息和已经上传到对象存储的图片、视频目前不会自动删除（见「你的权利」）。

## 五、第三方服务

为了提供服务，我们会用到以下第三方组件或服务。它们会接触到的信息一并列出：

- 雨云对象存储（rains3，cn-nb2 区域）：存储头像、群聊图片和群聊视频，并提供公开访问链接。上传和访问时会向该服务传递文件内容或文件地址。
- QQ 邮箱 SMTP（smtp.qq.com）：发送注册和验证邮箱的验证码邮件。发送时会向腾讯传递收件人的邮箱地址和邮件内容。
- 腾讯 qlogo 头像服务（q1.qlogo.cn）：在邮箱为 QQ 邮箱且用户未上传头像时，用 QQ 号换取一张公开头像；投稿名单也使用同一服务。请求会把 QQ 号包含在图片地址中发给腾讯。
- Android 系统组件：下载 APK 使用系统 DownloadManager；打开网盘页面使用系统 WebView；选择头像、图片和视频使用系统文件选择器/相册；新消息提醒使用系统通知。这些组件由操作系统提供。
- 内置浏览器中打开的第三方网站：网盘、官网、GitHub 等页面由相应第三方运营，它们对你信息的处理适用其各自的隐私政策，本政策不覆盖这些网站。

我们目前没有接入第三方广告、统计分析、社交登录或第三方推送服务，也不使用 Google/Firebase 服务。

## 六、传输与存储安全

- 密码使用 bcrypt 哈希保存；登录后的请求通过令牌鉴权；上传接口会校验文件类型和大小。
- 本客户端当前通过 HTTP 与服务端通信，未启用 TLS 加密。在公共 Wi-Fi 等不受信任的网络环境下，传输内容可能被第三方读取。
- 对象存储中的图片和视频是公开可读链接，拿到链接即可访问，请不要把它们当作私密存储。

## 七、你的权利

- 查看和修改资料：在 App 内「我的 → 编辑资料」修改昵称和简介；标签由管理员维护。
- 修改密码、验证邮箱：在「我的 → 设置 → 账号安全」操作。
- 清除本地数据：退出登录；在「我的 → 设置 → 存储」清理图片缓存；或在系统设置中清除应用数据。
- 撤回同意：你可以退出登录并停止使用。撤回同意不影响撤回前已经进行的处理。
- 删除账号与数据：App 内目前没有自助注销入口。请通过下方联系方式联系管理员，管理员会在核实身份后删除账号和登录会话。已经发出的群聊/私信消息和已上传到对象存储的图片、视频目前没有单独删除入口，需要一并说明并由管理员人工处理。
- 投诉与咨询：通过下方联系方式联系我们。

## 八、未成年人

- 本服务主要面向一般用户。未满 18 周岁的未成年人应在监护人指导下使用。
- 未满 14 周岁的儿童使用本服务，应由监护人阅读并同意本政策。
- 如果我们发现在未获得监护人同意的情况下收集了 14 周岁以下儿童的个人信息，会尽快删除。监护人可以通过下方联系方式联系我们。

## 九、本政策的更新

- 本政策更新后，会在 App 内「设置 → 关于 → 隐私政策」发布新版本，并更新版本号和生效日期。
- 发生重大变更（例如新增收集的信息类型、改变使用目的、新增第三方共享）时，我们会在启动时重新征求你的同意。
- 你可以随时在本页查看当前版本。

## 十、联系我们

- 运营者：浪颜（个人）
- 联系邮箱：langyannb@qq.com
- 其他渠道：App「关于」页展示的 QQ 群、QQ 频道、官网与反馈入口。
- 我们会在收到请求后尽快处理，并在 15 个工作日内答复。

## 十一、其他

- 本政策仅适用于「风铃分享」客户端及运营者自建服务，不适用于第三方网站或第三方应用。
- 如果本政策的某一条款被认定无效，不影响其余条款的效力。
''';

/// 只读的隐私政策页：可滚动、可选中复制。
///
/// 正文按行渲染：`#` / `##` / `###` 是标题，`- ` 是列表项，其余按段落处理。
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return prism.PrismScaffold(
      bar: PageBar(title: '隐私政策', leading: PageBar.back(context)),
      body: PageBody(
        child: prism.SelectionArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xl,
            ),
            children: _blocks(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _blocks(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final blocks = <Widget>[];
    var first = true;
    for (final raw in privacyPolicyText.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (!first) blocks.add(const SizedBox(height: AppSpacing.sm));
      first = false;
      if (line.startsWith('### ')) {
        blocks.add(
          Text(
            line.substring(4),
            style: prism.AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
        );
      } else if (line.startsWith('## ')) {
        blocks.add(
          Text(
            line.substring(3),
            style: prism.AppTextStyle.headline
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
        );
      } else if (line.startsWith('# ')) {
        blocks.add(
          Text(
            line.substring(2),
            style: prism.AppTextStyle.title2
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurface),
          ),
        );
      } else if (line.startsWith('- ')) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.sm),
            child: Text(
              '• ${line.substring(2)}',
              style: prism.AppTextStyle.callout
                  .of(context)
                  .copyWith(color: scheme.onSurface, height: 1.5),
            ),
          ),
        );
      } else {
        blocks.add(
          Text(
            line,
            style: prism.AppTextStyle.callout
                .of(context)
                .copyWith(color: scheme.onSurface, height: 1.5),
          ),
        );
      }
    }
    return blocks;
  }
}
