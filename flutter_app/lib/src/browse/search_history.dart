import 'package:shared_preferences/shared_preferences.dart';

/// 本地搜索历史：最近 [maxEntries] 条，新的在前，忽略大小写去重。
///
/// 服务端没有搜索历史/热词接口，所以只存本机；搜索本身不涉及登录态，
/// 不按用户区分。热词按「服务端没有就跳过」处理，这里不做。
class SearchHistory {
  SearchHistory(this._prefs);

  static const prefKey = 'browse_search_history';
  static const maxEntries = 10;

  final SharedPreferences _prefs;

  List<String> load() => _prefs.getStringList(prefKey) ?? const [];

  /// 记一条并返回新列表：去首尾空白、去重（保留最新写法的）、截到 10 条。
  /// 空串不写盘，直接返回当前列表。
  Future<List<String>> add(String term) async {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return load();
    final lower = trimmed.toLowerCase();
    final next = <String>[
      trimmed,
      for (final old in load())
        if (old.trim().toLowerCase() != lower) old,
    ].take(maxEntries).toList(growable: false);
    await _prefs.setStringList(prefKey, next);
    return next;
  }

  Future<void> clear() => _prefs.remove(prefKey);
}
