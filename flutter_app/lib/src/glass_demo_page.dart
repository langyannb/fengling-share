import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:liquidum/liquidum.dart' as liquidum;
import 'package:prism_ui/prism_ui.dart' as prism;

import 'capability_probe.dart';

const _names = <String>['prism_ui', 'liquidum', 'liquid_glass_widgets'];

/// M0 的玻璃验证页：同一张背景，三种实现可切换，右键（底部）打运行时能力。
class GlassDemoPage extends StatefulWidget {
  const GlassDemoPage({super.key});

  @override
  State<GlassDemoPage> createState() => _GlassDemoPageState();
}

class _GlassDemoPageState extends State<GlassDemoPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift;
  final List<FrameTiming> _window = <FrameTiming>[];

  int _impl = 0;
  Map<String, Object?>? _caps;
  String _frameText = '采样中…';

  @override
  void initState() {
    super.initState();
    // 持续重绘：玻璃后面的背景在动，折射才看得出来，帧率也才有意义。
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
    probeCapabilities().then((caps) {
      if (mounted) setState(() => _caps = caps);
    });
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _drift.dispose();
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    _window.addAll(timings);
    if (_window.length < 30) return;
    var totalUs = 0;
    var rasterUs = 0;
    for (final t in _window) {
      totalUs += (t.buildDuration + t.rasterDuration).inMicroseconds;
      rasterUs += t.rasterDuration.inMicroseconds;
    }
    final avgMs = totalUs / _window.length / 1000;
    final rasterMs = rasterUs / _window.length / 1000;
    _window.clear();
    if (!mounted) return;
    setState(() {
      _frameText =
          '帧均 ${avgMs.toStringAsFixed(1)} ms（build+raster，非刷新率）'
          ' · 光栅 ${rasterMs.toStringAsFixed(1)} ms';
    });
  }

  @override
  Widget build(BuildContext context) {
    // prism_ui 把没包在 Surface 里的文字标成红黄双下划线；这里在页面根部覆盖回正常样式，
    // 免得三种玻璃的对比被诊断样式干扰。
    return DefaultTextStyle.merge(
      style: const TextStyle(
        color: Color(0xFFFFFFFF),
        decoration: TextDecoration.none,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _drift,
            builder: (context, _) =>
                CustomPaint(painter: _BackdropPainter(_drift.value)),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SegmentBar(
                    selected: _impl,
                    labels: _names,
                    onSelect: (i) => setState(() => _impl = i),
                  ),
                  Expanded(
                    child: Center(
                      child: SizedBox(
                        width: 340,
                        height: 220,
                        child: _glassPanel(),
                      ),
                    ),
                  ),
                  _ProbePanel(caps: _caps, frames: _frameText),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassPanel() {
    final content = _GlassContent(
      title: _names[_impl],
      subtitle: '第 ${_impl + 1}/3 种实现 · 圆角 28',
    );
    return switch (_impl) {
      0 => prism.LiquidGlass(
        style: prism.LiquidGlassStyle.regular(
          prism.Theme.of(context).colorScheme,
        ),
        borderRadius: BorderRadius.circular(28),
        shadows: const [
          BoxShadow(
            color: Color(0x44000000),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
        child: content,
      ),
      1 => liquidum.Glass(
        // regular 在这台机上是强磨砂白雾面，看不到折射；clear 才是可比的那档。
        style: liquidum.GlassStyle.clear,
        radius: 28,
        child: content,
      ),
      _ => lgw.GlassContainer(
        shape: const lgw.LiquidRoundedSuperellipse(borderRadius: 28),
        useOwnLayer: true,
        quality: lgw.GlassQuality.premium,
        settings: const lgw.LiquidGlassSettings(
          thickness: 24,
          blur: 4,
          chromaticAberration: 0.02,
          refractiveIndex: 1.4,
          saturation: 1.4,
        ),
        padding: const EdgeInsets.all(20),
        child: content,
      ),
    };
  }
}

class _GlassContent extends StatelessWidget {
  const _GlassContent({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13),
        ),
        const SizedBox(height: 14),
        // 玻璃上的一小块实色，方便看边缘压暗和色散。
        Container(
          width: 120,
          height: 8,
          decoration: BoxDecoration(
            color: const Color(0xCCFFFFFF),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({
    required this.selected,
    required this.labels,
    required this.onSelect,
  });

  final int selected;
  final List<String> labels;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => onSelect(i),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: i == selected
                      ? const Color(0xF2FFFFFF)
                      : const Color(0x33000000),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
                child: Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: i == selected
                        ? const Color(0xFF101018)
                        : const Color(0xE6FFFFFF),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProbePanel extends StatelessWidget {
  const _ProbePanel({required this.caps, required this.frames});

  final Map<String, Object?>? caps;
  final String frames;

  static String _fmt(Object? v) => v == null ? '—' : '$v';

  @override
  Widget build(BuildContext context) {
    final c = caps ?? const <String, Object?>{};
    final lines = <String>[
      'Impeller（着色器滤镜）: ${_fmt(c['shaderFilterSupported'])}',
      'impeller 标志（宿主反射）: ${_fmt(c['impellerFlag'])}',
      'GPU: ${_fmt(c['glRenderer'])}',
      'GL: ${_fmt(c['glVersion'])} · EGL ${_fmt(c['glEsVersion'])}',
      '设备: ${_fmt(c['device'])} / sdk ${_fmt(c['sdkInt'])} / ${_fmt(c['abi'])}',
      if (c['channelError'] != null) '通道错误: ${c['channelError']}',
      frames,
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                line,
                style: const TextStyle(
                  color: Color(0xE6FFFFFF),
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 高对比背景：色块 + 细棋盘 + 扫过的光带。
class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.phase);

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B1026), Color(0xFF2B0B45), Color(0xFF06343A)],
        ).createShader(rect),
    );

    const blobs = <(double, double, double, Color)>[
      (0.18, 0.22, 0.30, Color(0xFFFF5F6D)),
      (0.82, 0.18, 0.24, Color(0xFF26D0CE)),
      (0.62, 0.72, 0.36, Color(0xFF7B2FF7)),
      (0.12, 0.86, 0.26, Color(0xFFFFC371)),
    ];
    for (final (fx, fy, fr, color) in blobs) {
      canvas.drawCircle(
        Offset(size.width * fx, size.height * fy),
        size.shortestSide * fr,
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 40),
      );
    }

    const cell = 14.0;
    final light = Paint()..color = const Color(0x2EFFFFFF);
    final dark = Paint()..color = const Color(0x24000000);
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        final odd = ((x / cell).floor() + (y / cell).floor()).isOdd;
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), odd ? light : dark);
      }
    }

    final bandLeft = (phase * 1.4 - 0.2) * size.width;
    final bandWidth = size.width * 0.16;
    canvas.drawRect(
      Rect.fromLTWH(bandLeft, 0, bandWidth, size.height),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(bandLeft, 0),
          Offset(bandLeft + bandWidth, size.height),
          const [Color(0x00FFFFFF), Color(0x4DFFFFFF), Color(0x00FFFFFF)],
          const [0, 0.5, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
