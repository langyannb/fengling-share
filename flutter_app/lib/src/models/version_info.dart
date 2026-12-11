import 'package:freezed_annotation/freezed_annotation.dart';

part 'version_info.freezed.dart';

/// `version.apks[]` 的一项；只会出现在按 ABI 拆分发布的新版本里。
class ApkArtifact {
  const ApkArtifact({
    required this.abi,
    required this.url,
    required this.size,
    required this.sha256,
  });

  final String abi;
  final String url;

  /// 字节；服务端保证正整数，解析失败时为 null。
  final int? size;

  /// 可选，64 位 hex（服务端已转小写）。
  final String? sha256;
}

/// `version` 的 data；force_update/size_mb/release_date 在未配置时可能是 null。
///
/// [apks] 缺失时是 null（不是空列表）：旧服务端只给单一 [url]，
/// 两者语义不同，客户端必须能区分。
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
    required List<ApkArtifact>? apks,
  }) = _VersionInfo;
}
