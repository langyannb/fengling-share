import 'package:freezed_annotation/freezed_annotation.dart';

part 'user.freezed.dart';

/// `user_public()` 输出（user_me / 登录 / 注册）。
@freezed
abstract class User with _$User {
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
}
