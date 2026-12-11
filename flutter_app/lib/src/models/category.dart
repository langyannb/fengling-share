import 'package:freezed_annotation/freezed_annotation.dart';

part 'category.freezed.dart';

/// `categories` 列表项（CONTRACT-NOTES.md §5：id/parent_id/sort_order 类型未确定）。
@freezed
abstract class Category with _$Category {
  const factory Category({
    required int id,
    required int parentId,
    required String name,
    required String color,
    required String icon,
    required int sortOrder,
    required String createdAt,
  }) = _Category;
}
