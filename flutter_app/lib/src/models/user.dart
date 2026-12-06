import 'package:freezed_annotation/freezed_annotation.dart';

part 'user.freezed.dart';

/// `user_public()` 输出（user_me / 登录 / 注册）。
@freezed
abstract class User with _$User {
  const User._();

  const factory User({
    required int id,
    required String username,
    required String nickname,
    required String email,
    required int emailVerified,
    required String avatar,
    required String bio,
    required String role,
    required int isActive,
    required String createdAt,
    required List<String> tags,
  }) = _User;

  /// 展示名：昵称优先，没有昵称用用户名。
  String get displayName => nickname.trim().isNotEmpty ? nickname : username;

  /// 首字占位（昵称/用户名都为空时给一个默认字）。
  String get initial => displayName.isEmpty ? '铃' : displayName.substring(0, 1);

  bool get emailVerifiedBool => emailVerified == 1;

  /// 服务端没给头像时，用 QQ 邮箱里的 QQ 号取腾讯公开的 qlogo 头像兜底
  /// （与旧 Kotlin 版、服务端 qq_avatar_from_email 的规则一致）。
  String get avatarUrl => avatar.trim().isNotEmpty ? avatar : qqAvatarOf(email);

  Map<String, Object?> toJson() => {
    'id': id,
    'username': username,
    'nickname': nickname,
    'email': email,
    'email_verified': emailVerified,
    'avatar': avatar,
    'bio': bio,
    'role': role,
    'is_active': isActive,
    'created_at': createdAt,
    'tags': tags,
  };
}

final RegExp _qqEmail = RegExp(
  r'^(\d{5,12})@(qq\.com|vip\.qq\.com)$',
  caseSensitive: false,
);

/// QQ 邮箱 -> QQ 号拼出的 qlogo 头像；非 QQ 邮箱返回空串。
String qqAvatarOf(String email) {
  final match = _qqEmail.firstMatch(email.trim());
  if (match == null) return '';
  return 'https://q1.qlogo.cn/g?b=qq&nk=${match.group(1)}&s=640';
}
