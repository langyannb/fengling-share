import 'dart:ui' show Color;

import '../models/app_item.dart';
import '../models/category.dart';
import 'browse_providers.dart';

/// 首页「精选」横排：只取服务端标了 `is_featured` 的条目，最多 [limit] 个。
///
/// 不翻译成「热门」：接口没有热度字段，精选是唯一有真实来源的分组依据。
List<AppItem> featuredApps(List<AppItem> apps, {int limit = 8}) {
  if (limit <= 0) return const [];
  final picked = <AppItem>[];
  for (final app in apps) {
    if (app.isFeatured != 1) continue;
    picked.add(app);
    if (picked.length >= limit) break;
  }
  return picked;
}

/// 每个顶级分类下的软件数（含子分类）。
///
/// 数据来自已经取回的全量列表，不额外请求；接口没有 count 字段，
/// 分类网格上的「N 个软件」只能这样算。分类树只有一层，循环仍留了深度上限，
/// 防止脏数据把父子关系成环时卡死。
Map<int, int> categoryAppCounts(List<AppItem> apps, List<Category> all) {
  final parentOf = {for (final category in all) category.id: category.parentId};
  final counts = <int, int>{};
  for (final app in apps) {
    final categoryId = app.categoryId;
    if (categoryId == null) continue;
    var current = categoryId;
    for (var depth = 0; depth < 4; depth++) {
      final parent = parentOf[current];
      if (parent == null || parent == 0) break;
      current = parent;
    }
    counts[current] = (counts[current] ?? 0) + 1;
  }
  return counts;
}

/// 点胶囊后的查询分类：子分类优先（父分类由后端自动含子分类）；都为 0 是全部。
int categoryQueryId(int top, int child) => child > 0 ? child : top;

/// 搜索无结果时给的建议词：顶级分类名（真实数据），跳过与关键词相同的。
List<String> searchSuggestions(
  List<Category> all,
  String keyword, {
  int max = 4,
}) {
  if (max <= 0) return const [];
  final term = keyword.trim().toLowerCase();
  final picked = <String>[];
  for (final category in topCategories(all)) {
    final name = category.name.trim();
    if (name.isEmpty || name.toLowerCase() == term) continue;
    picked.add(name);
    if (picked.length >= max) break;
  }
  return picked;
}

/// 下载数缩写：1234 → 1234；12345 → 1.2万；120000 → 12万。
String downloadCountLabel(int count) {
  if (count < 10000) return '$count';
  final exact = count / 10000;
  if (exact >= 10) return '${exact.round()}万';
  final text = exact.toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}万';
}

/// 列表卡的第二行：版本 · 下载数（没有的字段不占位）。
String appMetaLine(AppItem item) {
  final parts = [
    if (item.version.isNotEmpty) 'v${item.version}',
    if (item.downloadCount > 0) '${downloadCountLabel(item.downloadCount)}次下载',
  ];
  return parts.join(' · ');
}

/// 分类色（服务端 `#RRGGBB` / `#AARRGGBB`）→ Color；解析失败回退 [fallback]。
Color categoryColor(String hex, Color fallback) {
  final raw = hex.trim().replaceFirst('#', '');
  if (raw.length != 6 && raw.length != 8) return fallback;
  final value = int.tryParse(raw, radix: 16);
  if (value == null) return fallback;
  return Color(raw.length == 6 ? 0xFF000000 | value : value);
}
