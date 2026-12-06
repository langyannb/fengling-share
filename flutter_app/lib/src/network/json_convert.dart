/// 契约里标成 `[integer, string]` 的字段（CONTRACT-NOTES.md §5），JSON 类型取决于
/// PDO 驱动；布尔/数字/字符串的 0/1 也混杂。所有取值都走这一层，不在模型里各写一份。
abstract final class JsonConvert {
  static Map<String, dynamic>? asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return null;
  }

  static int? asInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is bool) return value ? 1 : 0;
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return int.tryParse(text) ?? double.tryParse(text)?.toInt();
  }

  static int intOr(Object? value, [int fallback = 0]) =>
      asInt(value) ?? fallback;

  static double? asDouble(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  static String asString(Object? value, [String fallback = '']) =>
      value == null ? fallback : value.toString();

  /// JSON null 与缺失都视为 null，空串保留为空串（契约里两者含义不同）。
  static String? asStringOrNull(Object? value) =>
      value == null ? null : value.toString();

  static bool asBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value?.toString().trim().toLowerCase();
    return text == '1' || text == 'true';
  }

  static int asFlag(Object? value) => asBool(value) ? 1 : 0;

  /// 正常是数组；老数据/管理员输入可能是逗号分隔字符串（契约 §2 `tags`）。
  static List<String> asStringList(Object? value) {
    if (value is List) {
      return value
          .map((item) => asString(item).trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
    }
    final text = asString(value).trim();
    if (text.isEmpty) return const [];
    return text
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }
}
