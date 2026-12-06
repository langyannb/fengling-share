import 'user.dart';

/// 登录 / 注册成功后的 `{token, user}`。
class AuthResult {
  const AuthResult({required this.token, required this.user});

  final String token;
  final User user;
}

/// `captcha`：image 是 `data:image/png;base64,...`。
class Captcha {
  const Captcha({required this.token, required this.image});

  final String token;
  final String image;
}

/// `notice_get` 的公开配置。
class NoticeConfig {
  const NoticeConfig({
    required this.content,
    required this.mode,
    required this.enabled,
  });

  final String content;
  final String mode;
  final int enabled;
}

/// `about_config_get` 的公开配置。
class AboutConfig {
  const AboutConfig({
    required this.qqGroup,
    required this.qqKey,
    required this.qqUrl,
    required this.qqChannel,
    required this.website,
    required this.github,
    required this.feedback,
    required this.donate,
    required this.bannerText,
    required this.bannerSub,
  });

  final String qqGroup;
  final String qqKey;
  final String qqUrl;
  final String qqChannel;
  final String website;
  final String github;
  final String feedback;
  final String donate;
  final String bannerText;
  final String bannerSub;
}
