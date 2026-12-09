import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 原生侧本机编不了，用静态断言守住最容易漏的两处：manifest/provider 配置，
/// 以及 Dart 与 Kotlin 的方法名一致。
void main() {
  test('AndroidManifest 声明安装权限与 FileProvider', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      manifest,
      contains('android.permission.REQUEST_INSTALL_PACKAGES'),
      reason: '安装 APK 需要这个权限声明',
    );
    expect(manifest, contains('androidx.core.content.FileProvider'));
    expect(
      manifest,
      contains(r'android:authorities="${applicationId}.fileprovider"'),
      reason: '原生侧用的 authority 是 packageName.fileprovider 形态',
    );
    expect(manifest, contains('android.support.FILE_PROVIDER_PATHS'));
    expect(manifest, contains('@xml/file_paths'));
  });

  test('关预测返回：返回一律普通 pop，由 AppPageRoute 画弹簧', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      manifest,
      contains('android:enableOnBackInvokedCallback="false"'),
      reason: '用户不要系统预览；返回交回 Navigator.maybePop，动画由路由自己画',
    );
  });

  test('file_paths 暴露 DownloadManager 的落地目录', () {
    final paths = File('android/app/src/main/res/xml/file_paths.xml')
        .readAsStringSync();
    expect(paths, contains('<external-files-path'));
    expect(
      paths,
      contains('path="Download/"'),
      reason: 'DownloadManager 的 setDestinationInExternalFilesDir 落在 Download/',
    );
  });

  test('Dart 调的每个方法在原生 DownloadBridge 里都有分支', () {
    final kotlin = File(
      'android/app/src/main/kotlin/com/fengling/share/DownloadBridge.kt',
    ).readAsStringSync();
    const methods = [
      'list',
      'enqueue',
      'cancel',
      'remove',
      'install',
      'canInstall',
      'openInstallSettings',
      'storage',
    ];
    for (final method in methods) {
      expect(
        kotlin,
        contains('"$method" ->'),
        reason: 'DownloadBridge.onMethodCall 缺少 "$method"',
      );
    }
    expect(
      kotlin,
      contains('"downloadComplete"'),
      reason: '完成回调的方法名要和 Dart 侧一致',
    );
  });
}
