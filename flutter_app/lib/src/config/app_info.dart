/// 客户端版本号。与 `pubspec.yaml` 的 `version:` 同步（`version: 1.1.31+169`），
/// `test/config/app_info_test.dart` 会读 pubspec 比对，忘了改会红。
///
/// 不在运行期读原生：设置页首帧就要显示，等一次 MethodChannel 只会多一帧空白。
/// M4 若接入 package_info_plus，删掉这两个常量。
const String appVersionName = '1.1.31';
const int appVersionCode = 169;
