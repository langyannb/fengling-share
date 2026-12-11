import 'package:freezed_annotation/freezed_annotation.dart';

import 'app_item.dart';
import 'pan_link.dart';

part 'app_detail.freezed.dart';

/// `app_detail` 的 data：App 的字段 + pan_links / pack_items / parent_pack。
///
/// 公共字段复用 [AppItem]（`parseAppDetail` 先按 `parseAppItem` 解一遍），
/// 避免把 20 多个字段抄一遍、抄漏。
@freezed
abstract class AppDetail with _$AppDetail {
  const factory AppDetail({
    required AppItem app,
    required List<PanLink> panLinks,
    required List<PackItem> packItems,
    required ParentPack? parentPack,
  }) = _AppDetail;
}

/// 整合包子项（契约只给 id/name/icon/version/download_count）。
@freezed
abstract class PackItem with _$PackItem {
  const factory PackItem({
    required int id,
    required String name,
    required String icon,
    required String version,
    required int downloadCount,
  }) = _PackItem;
}

/// 所属整合包；`id` 服务端未显式转 int，按 [int] 宽松解析。
@freezed
abstract class ParentPack with _$ParentPack {
  const factory ParentPack({
    required int id,
    required String name,
    required String icon,
  }) = _ParentPack;
}
