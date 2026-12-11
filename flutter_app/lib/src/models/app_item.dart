import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_item.freezed.dart';

/// `apps` 列表项（OpenAPI `App` = AppBase + category_name/category_color）。
///
/// `category_id`/`sort_order`/`is_active` 类型未确定；`contributor_qq` 只在管理员
/// 请求时存在，普通请求缺失（所以可空）。
@freezed
abstract class AppItem with _$AppItem {
  const factory AppItem({
    required int id,
    required int? categoryId,
    required String name,
    required String icon,
    required String version,
    required String? description,
    required List<String> screenshots,
    required String? contributorQq,
    required String packageName,

    /// 后端以后可能给的 APK 直链（`apk_url`）；现在没有这个字段，
    /// 列表行就拿不到直链、只能显示「获取」进详情页。
    required String? apkUrl,
    required int downloadCount,
    required double rating,
    required int sortOrder,
    required int isActive,
    required String createdAt,
    required String updatedAt,
    required int? packId,
    required int isTop,
    required int isFeatured,
    required String releaseDate,
    required int isNew,
    required String? newUntil,
    required String? categoryName,
    required String? categoryColor,
  }) = _AppItem;
}
