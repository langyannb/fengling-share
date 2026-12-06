import 'package:freezed_annotation/freezed_annotation.dart';

part 'link_target.freezed.dart';

/// `link_click` 的 data：真实地址 + 提取码（服务端明文，契约 §6.29）。
@freezed
abstract class LinkTarget with _$LinkTarget {
  const factory LinkTarget({
    required String url,
    required String password,
  }) = _LinkTarget;
}
