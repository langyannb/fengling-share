import 'package:freezed_annotation/freezed_annotation.dart';

part 'contributor.freezed.dart';

/// 公开投稿人；**不含 QQ 号**（契约 §6.36），管理端结构等 M2 再说。
@freezed
abstract class Contributor with _$Contributor {
  const factory Contributor({
    required int id,
    required String avatar,
    required String name,
    required String bio,
    required List<String> appNames,
  }) = _Contributor;
}
