import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/config/app_info.dart';

void main() {
  test('app_info 的版本号与 pubspec.yaml 同步', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 里没找到 version: x.y.z+n');
    expect(appVersionName, match!.group(1));
    expect(appVersionCode, int.parse(match.group(2)!));
  });
}
