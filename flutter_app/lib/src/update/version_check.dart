/// 版本号比较：按 `.` 分段取前导数字，缺的段按 0，逐段比大小。
///
/// 服务端只保证 `x.y.z` 形态（当前 1.1.29），这里不引入 pub_semver：
/// 版本带 `v` 前缀或段尾有后缀（`1.2.0-beta`）时按前导数字比，够用。
int compareVersions(String a, String b) {
  final left = _segments(a);
  final right = _segments(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var index = 0; index < length; index++) {
    final l = index < left.length ? left[index] : 0;
    final r = index < right.length ? right[index] : 0;
    if (l != r) return l > r ? 1 : -1;
  }
  return 0;
}

/// [latest] 比 [current] 新才提示更新；相同或服务端配置落后都不打扰用户。
bool isNewerVersion({required String latest, required String current}) {
  final normalizedLatest = latest.trim();
  final normalizedCurrent = current.trim();
  if (normalizedLatest.isEmpty) return false;
  return compareVersions(normalizedLatest, normalizedCurrent) > 0;
}

List<int> _segments(String version) {
  final text = version.trim().replaceFirst(RegExp('^[vV]'), '');
  if (text.isEmpty) return const [];
  return [
    for (final part in text.split('.'))
      int.tryParse(RegExp(r'^\d+').stringMatch(part) ?? '') ?? 0,
  ];
}
