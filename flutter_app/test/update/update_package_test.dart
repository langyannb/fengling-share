import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/config/app_info.dart';
import 'package:fengling_share/src/models/version_info.dart';
import 'package:fengling_share/src/update/update_package.dart';

VersionInfo _info({
  List<ApkArtifact>? apks,
  String url = 'https://x/app.apk',
  String version = '1.1.30',
  int? forceUpdate = 0,
}) => VersionInfo(
  version: version,
  url: url,
  updateLog: '',
  updateMode: 'internal',
  forceUpdate: forceUpdate,
  sizeMb: null,
  releaseDate: null,
  apks: apks,
);

void main() {
  test('ABI 映射：三种 Android ABI，其它平台为 null', () {
    expect(androidAbiName(Abi.androidArm64), 'arm64-v8a');
    expect(androidAbiName(Abi.androidArm), 'armeabi-v7a');
    expect(androidAbiName(Abi.androidX64), 'x86_64');
    expect(androidAbiName(Abi.linuxX64), isNull);
  });

  test('没有 apks 时退回旧 url', () {
    final choice = chooseUpdatePackage(_info(), abi: 'arm64-v8a');
    expect(choice.unsupported, isFalse);
    expect(choice.url, 'https://x/app.apk');
    expect(choice.sizeBytes, isNull);
  });

  test('命中当前架构时使用该包的 url/size/sha256', () {
    final choice = chooseUpdatePackage(
      _info(
        apks: const [
          ApkArtifact(
            abi: 'arm64-v8a',
            url: 'https://x/arm64.apk',
            size: 21533495,
            sha256: 'abc',
          ),
          ApkArtifact(
            abi: 'armeabi-v7a',
            url: 'https://x/armv7.apk',
            size: 19415603,
            sha256: null,
          ),
        ],
      ),
      abi: 'armeabi-v7a',
    );
    expect(choice.unsupported, isFalse);
    expect(choice.abi, 'armeabi-v7a');
    expect(choice.url, 'https://x/armv7.apk');
    expect(choice.sizeBytes, 19415603);
    expect(choice.sha256, isNull);
  });

  test('只下发 arm64 一项时仍能选中并取到大小（当前发布形态）', () {
    final choice = chooseUpdatePackage(
      _info(
        url: 'https://x/fengling-1.1.30-arm64-v8a.apk',
        apks: const [
          ApkArtifact(
            abi: 'arm64-v8a',
            url: 'https://x/fengling-1.1.30-arm64-v8a.apk',
            size: 21533495,
            sha256: 'abc',
          ),
        ],
      ),
      abi: 'arm64-v8a',
    );
    expect(choice.unsupported, isFalse);
    expect(choice.abi, 'arm64-v8a');
    expect(choice.url, 'https://x/fengling-1.1.30-arm64-v8a.apk');
    expect(choice.sizeBytes, 21533495);
  });

  test('有 apks 但无匹配时不退回 url，标记 unsupported', () {
    final choice = chooseUpdatePackage(
      _info(
        apks: const [
          ApkArtifact(
            abi: 'arm64-v8a',
            url: 'https://x/arm64.apk',
            size: 1,
            sha256: null,
          ),
        ],
      ),
      abi: 'armeabi-v7a',
    );
    expect(choice.unsupported, isTrue);
    expect(choice.url, isEmpty);
    expect(unsupportedAbiTitle, '当前设备架构暂无安装包');
  });

  test('空 apks 也按 unsupported 处理', () {
    final choice = chooseUpdatePackage(_info(apks: const []), abi: 'arm64-v8a');
    expect(choice.unsupported, isTrue);
    expect(choice.url, isEmpty);
  });

  test('强制更新：min_app_version 更高，或服务端确有新版且 force_update=1', () {
    expect(
      isForceUpdate(_info(), minVersionExceeded: true),
      isTrue,
      reason: 'config 要求的最低版本已经高于当前版本',
    );
    expect(
      isForceUpdate(
        _info(version: '99.0.0', forceUpdate: 1),
        minVersionExceeded: false,
      ),
      isTrue,
    );
    expect(
      isForceUpdate(
        _info(version: appVersionName, forceUpdate: 1),
        minVersionExceeded: false,
      ),
      isFalse,
      reason: '同版本上的 force_update 不挡用户',
    );
    expect(
      isForceUpdate(_info(version: '99.0.0'), minVersionExceeded: false),
      isFalse,
      reason: 'force_update=0 只弹普通更新',
    );
    expect(isForceUpdate(null, minVersionExceeded: false), isFalse);
  });

  test('sha256 校验：通过 / 不匹配', () async {
    final dir = await Directory.systemTemp.createTemp('abi-update-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/app.apk');
    await file.writeAsString('abc');

    const expected =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    final actual = await sha256OfFile(file.path);
    expect(sha256Matches(actual: actual, expected: expected), isTrue);
    expect(sha256Matches(actual: actual, expected: 'f' * 64), isFalse);
    expect(checksumMismatchMessage, contains('已删除'));
  });

  test('校验失败删除落盘文件；路径为空或文件不在时不抛错', () async {
    final dir = await Directory.systemTemp.createTemp('abi-update-del-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/bad.apk');
    await file.writeAsString('bad');
    expect(await file.exists(), isTrue);

    await deleteDownloadedFile(file.path);
    expect(await file.exists(), isFalse);
    await deleteDownloadedFile(file.path);
    await deleteDownloadedFile('');
  });
}
