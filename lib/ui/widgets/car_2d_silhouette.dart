import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

/// GLES 2.0 车机无法跑 Filament 时，用侧视霓虹车身代替 3D 视口。
/// 静态车身与动态跑马灯拆成两个 RepaintBoundary，动画时仅重画跑马灯层。
class Car2dSilhouette extends StatefulWidget {
  const Car2dSilhouette({
    super.key,
    required this.settings,
    required this.animate,
  });

  final LauncherSettingsController settings;
  final bool animate;

  @override
  State<Car2dSilhouette> createState() => _Car2dSilhouetteState();
}

class _Car2dSilhouetteState extends State<Car2dSilhouette>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
      // 车机常把「过渡动画缩放」关成 0，跑马灯仍需按原周期循环。
      animationBehavior: AnimationBehavior.preserve,
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant Car2dSilhouette oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.animate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.settings.theme.accent;
    final enableBloom = widget.settings.performanceTier != PerformanceTier.low;

    return Stack(
      key: const ValueKey('car-2d-silhouette'),
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _Car2dStaticBodyPainter(
              accent: accent,
              enableBloom: enableBloom,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        if (widget.animate)
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  painter: _Car2dMarqueePainter(
                    progress: _controller.value,
                    accent: accent,
                  ),
                  child: const SizedBox.expand(),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _Car2dGeometry {
  static const designSize = Size(800, 148);

  static final Path bodyPath = _smoothClosedPath(_bodyPoints());
  static final Path upperPath = _smoothOpenPath(_upperPoints());
  static final Path glassPath = _smoothClosedPath(const [
    Offset(242, 66),
    Offset(254, 52),
    Offset(278, 36),
    Offset(312, 24),
    Offset(354, 16),
    Offset(404, 12),
    Offset(456, 13),
    Offset(508, 18),
    Offset(558, 28),
    Offset(608, 40),
    Offset(654, 52),
    Offset(694, 62),
    Offset(726, 68),
    Offset(676, 70),
    Offset(556, 71),
    Offset(426, 71),
    Offset(316, 69),
    Offset(262, 67),
  ]);
  static final Path glassHighlightPath = _smoothOpenPath(const [
    Offset(242, 62),
    Offset(256, 48),
    Offset(278, 34),
  ]);
  static final Path beltLinePath = _smoothOpenPath(const [
    Offset(78, 76),
    Offset(148, 72),
    Offset(210, 70),
    Offset(242, 68),
    Offset(330, 70),
    Offset(450, 71),
    Offset(580, 70),
    Offset(680, 68),
    Offset(736, 68),
  ]);
  static final List<ui.PathMetric> upperMetrics = upperPath.computeMetrics().toList(growable: false);

  static void applyViewportTransform(Canvas canvas, Size size) {
    final scale = math.min(
          size.width / designSize.width,
          size.height / designSize.height,
        ) *
        0.96;
    final dx = (size.width - designSize.width * scale) / 2;
    final dy = (size.height - designSize.height * scale) / 2;
    canvas.translate(dx, dy);
    canvas.scale(scale);
  }

  static List<Offset> _upperPoints() => const [
        Offset(22, 94),
        Offset(32, 86),
        Offset(46, 79),
        Offset(70, 75),
        Offset(102, 73),
        Offset(142, 71),
        Offset(186, 70),
        Offset(220, 69),
        Offset(236, 66),
        Offset(246, 58),
        Offset(260, 46),
        Offset(280, 34),
        Offset(308, 24),
        Offset(344, 17),
        Offset(386, 13),
        Offset(430, 13),
        Offset(476, 16),
        Offset(522, 22),
        Offset(566, 31),
        Offset(608, 41),
        Offset(648, 51),
        Offset(686, 60),
        Offset(718, 65),
        Offset(744, 67),
        Offset(762, 67),
        Offset(774, 66),
      ];

  static List<Offset> _lowerPoints() => const [
        Offset(774, 66),
        Offset(774, 73),
        Offset(766, 79),
        Offset(748, 83),
        Offset(700, 85),
        Offset(560, 86),
        Offset(420, 87),
        Offset(280, 88),
        Offset(170, 90),
        Offset(108, 93),
        Offset(68, 98),
        Offset(42, 104),
        Offset(28, 100),
        Offset(22, 94),
      ];

  static List<Offset> _bodyPoints() {
    final lower = _lowerPoints();
    return [..._upperPoints(), ...lower.sublist(1, lower.length - 1)];
  }

  static Path _smoothOpenPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    _addCatmullRom(path, points, closed: false);
    return path;
  }

  static Path _smoothClosedPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    _addCatmullRom(path, points, closed: true);
    path.close();
    return path;
  }

  static void _addCatmullRom(Path path, List<Offset> points, {required bool closed}) {
    final n = points.length;
    if (n < 2) return;

    final last = closed ? n : n - 1;
    for (var i = 0; i < last; i++) {
      final p0 = points[_neighborIndex(i - 1, n, closed)];
      final p1 = points[i];
      final p2 = points[(i + 1) % n];
      final p3 = points[_neighborIndex(i + 2, n, closed)];
      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
  }

  static int _neighborIndex(int index, int n, bool closed) {
    if (closed) {
      return (index % n + n) % n;
    }
    return index.clamp(0, n - 1);
  }
}

class _Car2dStaticBodyPainter extends CustomPainter {
  _Car2dStaticBodyPainter({
    required this.accent,
    required this.enableBloom,
  });

  final Color accent;
  final bool enableBloom;

  Color get _neon => Color.lerp(accent, const Color(0xFF8B7CFF), 0.70)!;
  Color get _neonCore => Color.lerp(_neon, Colors.white, 0.58)!;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.save();
    _Car2dGeometry.applyViewportTransform(canvas, size);

    _drawGroundGlow(canvas);
    _drawFadedLowerBody(canvas);
    _drawNeonContour(canvas, _Car2dGeometry.upperPath, intensity: 1.0, coreWidth: 1.65);
    _drawLamps(canvas);

    canvas.restore();
  }

  void _drawFadedLowerBody(Canvas canvas) {
    const layerBounds = Rect.fromLTWH(0, 0, 800, 148);
    canvas.saveLayer(layerBounds, Paint());
    _drawBody(canvas, _Car2dGeometry.bodyPath);
    _drawGlass(canvas, _Car2dGeometry.glassPath);
    _drawBeltLine(canvas, _Car2dGeometry.beltLinePath);
    _applyBottomFade(canvas, layerBounds);
    canvas.restore();
  }

  /// 车身下半截向背景透明过渡，形成若隐若现的底边。
  void _applyBottomFade(Canvas canvas, Rect bounds) {
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          const Offset(400, 70),
          const Offset(400, 98),
          const [
            Color(0xFFFFFFFF),
            Color(0xCCFFFFFF),
            Color(0x66FFFFFF),
            Color(0x14FFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0.0, 0.28, 0.55, 0.82, 1.0],
        ),
    );
  }

  void _drawGroundGlow(Canvas canvas) {
    final glow = Paint()
      ..shader = ui.Gradient.radial(
        const Offset(400, 118),
        280,
        [
          _neon.withValues(alpha: 0.08),
          Colors.black.withValues(alpha: 0.0),
        ],
      );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(400, 118), width: 640, height: 24),
      glow,
    );
  }

  void _drawBody(Canvas canvas, Path body) {
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(80, 14),
        const Offset(80, 98),
        [
          const Color(0xFF141A28).withValues(alpha: 0.78),
          const Color(0xFF0C1220).withValues(alpha: 0.58),
          const Color(0xFF080C16).withValues(alpha: 0.28),
          const Color(0xFF05070C).withValues(alpha: 0.0),
        ],
        const [0.0, 0.38, 0.72, 1.0],
      );
    canvas.drawPath(body, fill);
  }

  void _drawGlass(Canvas canvas, Path glass) {
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(300, 22),
        const Offset(680, 90),
        [
          _neon.withValues(alpha: 0.08),
          const Color(0xFF04060A).withValues(alpha: 0.35),
        ],
      );
    canvas.drawPath(glass, paint);

    canvas.drawPath(
      _Car2dGeometry.glassHighlightPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = _neonCore.withValues(alpha: 0.55),
    );
  }

  void _drawBeltLine(Canvas canvas, Path belt) {
    canvas.drawPath(
      belt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..strokeCap = StrokeCap.round
        ..color = _neon.withValues(alpha: 0.22),
    );
  }

  void _drawNeonContour(
    Canvas canvas,
    Path path, {
    required double intensity,
    required double coreWidth,
  }) {
    if (enableBloom) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _neon.withValues(alpha: 0.16 * intensity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.14 * intensity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.42 * intensity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = coreWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _neonCore.withValues(alpha: 0.92 * intensity),
    );
  }

  void _drawLamps(Canvas canvas) {
    final head = Paint()
      ..color = const Color(0xFFFFF4FF).withValues(alpha: 0.90)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 2.2)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(28, 90, 16, 2.2),
        const Radius.circular(2),
      ),
      head,
    );

    final tailGlow = Paint()
      ..color = const Color(0xFFFF4FD8).withValues(alpha: 0.55)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 7)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(718, 64, 54, 8),
        const Radius.circular(4),
      ),
      tailGlow,
    );

    final tail = Paint()
      ..color = const Color(0xFFFF7AE8).withValues(alpha: 0.96)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 1.6)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(726, 66.2, 44, 2.6),
        const Radius.circular(2),
      ),
      tail,
    );

    final rearBloom = Paint()
      ..color = _neon.withValues(alpha: 0.22)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 6)
          : null;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(752, 78), width: 18, height: 8),
      rearBloom,
    );
  }

  @override
  bool shouldRepaint(covariant _Car2dStaticBodyPainter oldDelegate) {
    return oldDelegate.accent != accent || oldDelegate.enableBloom != enableBloom;
  }
}

class _Car2dMarqueePainter extends CustomPainter {
  _Car2dMarqueePainter({
    required this.progress,
    required this.accent,
  });

  final double progress;
  final Color accent;

  Color get _neon => Color.lerp(accent, const Color(0xFF8B7CFF), 0.70)!;
  Color get _neonCore => Color.lerp(_neon, Colors.white, 0.58)!;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.save();
    _Car2dGeometry.applyViewportTransform(canvas, size);

    for (final metric in _Car2dGeometry.upperMetrics) {
      final length = metric.length;
      if (length <= 0) continue;

      final head = progress * length;
      _drawMarqueeSegment(canvas, metric, head, length, length * 0.16, 1.0);
      _drawMarqueeSegment(
        canvas,
        metric,
        (head - length * 0.12) % length,
        length,
        length * 0.07,
        0.38,
      );
    }

    canvas.restore();
  }

  void _drawMarqueeSegment(
    Canvas canvas,
    ui.PathMetric metric,
    double start,
    double length,
    double segmentLength,
    double intensity,
  ) {
    final path = _extractWrappedPath(metric, start, segmentLength, length);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.22 * intensity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _neonCore.withValues(alpha: 0.95 * intensity),
    );
  }

  Path _extractWrappedPath(
    ui.PathMetric metric,
    double start,
    double segmentLength,
    double length,
  ) {
    final normalizedStart = start % length;
    final end = normalizedStart + segmentLength;
    if (end <= length) {
      return metric.extractPath(normalizedStart, end);
    }
    return Path()
      ..addPath(metric.extractPath(normalizedStart, length), Offset.zero)
      ..addPath(metric.extractPath(0, end - length), Offset.zero);
  }

  @override
  bool shouldRepaint(covariant _Car2dMarqueePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.accent != accent;
  }
}
