import 'package:freezed_annotation/freezed_annotation.dart';

part 'banner.freezed.dart';

/// `banners` 列表项（sort_order/is_active 类型未确定）。
@freezed
abstract class Banner with _$Banner {
  const factory Banner({
    required int id,
    required String image,
    required String title,
    required int? appId,
    required String url,
    required int sortOrder,
    required int isActive,
    required String createdAt,
    required String? appName,
  }) = _Banner;
}
