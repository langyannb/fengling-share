import 'package:freezed_annotation/freezed_annotation.dart';

part 'version_info.freezed.dart';

/// `version` 的 data；force_update/size_mb/release_date 在未配置时可能是 null。
@freezed
abstract class VersionInfo with _$VersionInfo {
  const factory VersionInfo({
    required String version,
    required String url,
    required String updateLog,
    required String updateMode,
    required int? forceUpdate,
    required double? sizeMb,
    required String? releaseDate,
  }) = _VersionInfo;
}
