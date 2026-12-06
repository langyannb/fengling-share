import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:fengling_share/src/theme/color_scheme.dart';
import 'package:fengling_share/src/theme/glass.dart';

void main() {
  test('glassMode 降级判定', () {
    expect(
      resolveGlassMode(
        enabled: false,
        forceFallback: false,
        shaderSupported: true,
        shaderLoaded: true,
      ),
      GlassMode.off,
    );
    expect(
      resolveGlassMode(
        enabled: true,
        forceFallback: false,
        shaderSupported: false,
        shaderLoaded: false,
      ),
      GlassMode.fallback,
    );
    expect(
      resolveGlassMode(
        enabled: true,
        forceFallback: false,
        shaderSupported: true,
        shaderLoaded: false,
      ),
      GlassMode.fallback,
    );
    expect(
      resolveGlassMode(
        enabled: true,
        forceFallback: true,
        shaderSupported: true,
        shaderLoaded: true,
      ),
      GlassMode.fallback,
      reason: '调试开关必须能强制降级',
    );
    expect(
      resolveGlassMode(
        enabled: true,
        forceFallback: false,
        shaderSupported: true,
        shaderLoaded: true,
      ),
      GlassMode.shader,
    );
  });

  test('shaderFilter 不支持时不尝试加载 shader', () async {
    var loads = 0;
    final capability = await probeGlassCapability(
      shaderSupported: () => false,
      loadShader: () async {
        loads++;
      },
    );
    expect(capability.shaderSupported, isFalse);
    expect(capability.shaderLoaded, isFalse);
    expect(loads, 0);
  });

  test('shader 加载失败降级且不重试', () async {
    var loads = 0;
    final capability = await probeGlassCapability(
      shaderSupported: () => true,
      loadShader: () async {
        loads++;
        throw StateError('boom');
      },
    );
    expect(capability.shaderLoaded, isFalse);
    expect(capability.reason, contains('shader_load_failed'));
    expect(loads, 1);
  });

  test('shader 加载成功', () async {
    final capability = await probeGlassCapability(
      shaderSupported: () => true,
      loadShader: () async {},
    );
    expect(capability.shaderLoaded, isTrue);
    expect(capability.reason, 'shader');
  });

  testWidgets('fallback 玻璃在没有 shader 的测试环境里也能画出来', (tester) async {
    final scheme = buildColorScheme(
      seedArgb: 0xFF4C8DFF,
      brightness: Brightness.light,
      style: PaletteStyle.tonalSpot,
      spec: ColorSpecVersion.v2021,
    );
    await tester.pumpWidget(
      prism.Theme(
        data: prism.ThemeData(colorScheme: scheme),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: GlassSurface(
              mode: GlassMode.fallback,
              child: Text('fallback glass'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('fallback glass'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
