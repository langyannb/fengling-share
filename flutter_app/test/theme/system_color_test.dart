import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/theme/system_color.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('低于 API 31 不支持', () {
    final system = SystemColors.fromMap({'sdkInt': 30, 'accent1': 0xFF112233});
    expect(system, isNotNull);
    expect(system!.supported, isFalse);
  });

  test('缺省/非法 map 返回 null', () {
    expect(SystemColors.fromMap(null), isNull);
    expect(SystemColors.fromMap({'accent1': 1}), isNull);
  });

  test('原生有符号 int 收敛成 ARGB', () {
    final system = SystemColors.fromMap({
      'sdkInt': 36,
      'accent1': -16777216, // Kotlin Int 0xFF000000 的补码形式
    });
    expect(system!.supported, isTrue);
    expect(system.accent1, 0xFF000000);
  });

  test('动态取色开关与降级优先级', () {
    const system = SystemColors(sdkInt: 36, accent1: 0xFF22AAFF);
    expect(
      effectiveSeed(useDynamicColor: true, seed: 0xFF000001, system: system),
      0xFF22AAFF,
    );
    expect(
      effectiveSeed(useDynamicColor: false, seed: 0xFF000001, system: system),
      0xFF000001,
    );
    expect(
      effectiveSeed(useDynamicColor: true, seed: 0xFF000001, system: null),
      0xFF000001,
    );
    expect(
      effectiveSeed(
        useDynamicColor: true,
        seed: 0xFF000001,
        system: const SystemColors(sdkInt: 30, accent1: null),
      ),
      0xFF000001,
    );
  });

  test('MethodChannel 读系统取色', () async {
    const channel = MethodChannel(MethodChannelSystemColorSource.channelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, MethodChannelSystemColorSource.methodName);
      return <String, Object?>{'sdkInt': 36, 'accent1': 0xFF445566};
    });

    final system = await MethodChannelSystemColorSource().read();
    expect(system?.accent1, 0xFF445566);

    messenger.setMockMethodCallHandler(channel, null);
    expect(await MethodChannelSystemColorSource().read(), isNull);
  });
}
