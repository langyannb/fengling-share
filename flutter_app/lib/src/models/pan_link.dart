import 'package:freezed_annotation/freezed_annotation.dart';

part 'pan_link.freezed.dart';

/// `app_detail.pan_links[]`；`password` 服务端明文返回（契约 §6.29）。
@freezed
abstract class PanLink with _$PanLink {
  const factory PanLink({
    required int id,
    required String panType,
    required String label,
    required String url,
    required String password,
  }) = _PanLink;
}
