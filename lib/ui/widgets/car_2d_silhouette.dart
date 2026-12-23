import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

/// GLES 2.0 车机无法跑 Filament 时，用侧视流线型车身代替 3D 视口。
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
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final shouldRun = widget.animate && !disableAnimations;
    if (shouldRun) {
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
    final accent = widget.settings.themePreset.accent;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            key: const ValueKey('car-2d-silhouette'),
            painter: _Car2dSilhouettePainter(
              progress: _controller.value,
              accent: accent,
              drawMarquee: widget.animate,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _Car2dSilhouettePainter extends CustomPainter {
  _Car2dSilhouettePainter({
    required this.progress,
    required this.accent,
    required this.drawMarquee,
  });

  final double progress;
  final Color accent;
  final bool drawMarquee;

  static const _designSize = Size(780, 220);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final scale = math.min(
          size.width / _designSize.width,
          size.height / _designSize.height,
        ) *
        0.98;
    final dx = (size.width - _designSize.width * scale) / 2;
    final dy = (size.height - _designSize.height * scale) / 2;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale);

    final body = _buildBodyPath();
    final cabin = _buildCabinPath();
    final belt = _buildBeltLine();

    _drawGroundGlow(canvas);
    _drawBody(canvas, body);
    _drawCabin(canvas, cabin);
    _drawBeltLine(canvas, belt);
    _drawLamps(canvas);
    _drawNeonEdge(canvas, body);
    if (drawMarquee) {
      _drawMarquee(canvas, body);
    }

    canvas.restore();
  }

  /// 按参考侧影描出的快背跑车轮廓：长机盖、高座舱、短车尾，不画轮毂。
  Path _buildBodyPath() {
    return Path()
      ..moveTo(28, 132)
      // 尖锐下压的车头
      ..cubicTo(14, 130, 12, 122, 26, 118)
      // 低平长机盖
      ..cubicTo(78, 112, 136, 106, 188, 102)
      ..cubicTo(214, 100, 228, 98, 240, 96)
      // 风挡陡升
      ..cubicTo(262, 78, 292, 50, 336, 34)
      ..cubicTo(368, 22, 408, 18, 446, 20)
      // 车顶
      ..cubicTo(494, 22, 536, 30, 574, 44)
      // 溜背 + 短车尾平台
      ..cubicTo(620, 60, 658, 76, 692, 90)
      ..cubicTo(716, 100, 732, 108, 740, 116)
      ..lineTo(746, 122)
      // 车尾立面
      ..cubicTo(750, 130, 746, 138, 732, 142)
      ..cubicTo(710, 148, 676, 148, 632, 148)
      // 更薄的底边
      ..cubicTo(490, 150, 270, 150, 112, 146)
      ..cubicTo(70, 144, 42, 140, 30, 136)
      ..cubicTo(24, 134, 24, 132, 28, 132)
      ..close();
  }

  Path _buildCabinPath() {
    return Path()
      ..moveTo(252, 94)
      ..cubicTo(276, 70, 314, 40, 358, 30)
      ..cubicTo(402, 22, 454, 24, 498, 34)
      ..cubicTo(542, 46, 582, 64, 618, 84)
      ..cubicTo(642, 96, 662, 106, 674, 112)
      ..lineTo(646, 110)
      ..cubicTo(566, 98, 434, 94, 324, 94)
      ..cubicTo(290, 94, 266, 94, 252, 94)
      ..close();
  }

  Path _buildBeltLine() {
    return Path()
      ..moveTo(44, 124)
      ..cubicTo(118, 114, 190, 106, 252, 100)
      ..cubicTo(364, 94, 506, 96, 646, 110)
      ..cubicTo(688, 114, 718, 118, 736, 124);
  }

  void _drawGroundGlow(Canvas canvas) {
    final glow = Paint()
      ..shader = ui.Gradient.radial(
        const Offset(390, 162),
        280,
        [
          accent.withValues(alpha: 0.18),
          Colors.black.withValues(alpha: 0.0),
        ],
      );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(390, 162), width: 640, height: 30),
      glow,
    );
  }

  void _drawBody(Canvas canvas, Path body) {
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(80, 36),
        const Offset(80, 196),
        const [
          Color(0xFF1A1D24),
          Color(0xFF0B0D12),
          Color(0xFF050608),
        ],
        const [0.0, 0.45, 1.0],
      );
    canvas.drawPath(body, fill);

    final sheen = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(120, 48),
        const Offset(620, 150),
        [
          Colors.white.withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
    canvas.drawPath(body, sheen);
  }

  void _drawCabin(Canvas canvas, Path cabin) {
    final glass = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(320, 52),
        const Offset(640, 114),
        [
          accent.withValues(alpha: 0.16),
          const Color(0xFF07090D).withValues(alpha: 0.96),
        ],
      );
    canvas.drawPath(cabin, glass);
  }

  void _drawBeltLine(Canvas canvas, Path belt) {
    canvas.drawPath(
      belt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: 0.28),
    );
  }

  void _drawLamps(Canvas canvas) {
    final head = Paint()
      ..color = Colors.white.withValues(alpha: 0.88)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(30, 122, 22, 3.4),
        const Radius.circular(2),
      ),
      head,
    );

    final tail = Paint()
      ..color = const Color(0xFFFF4FD8).withValues(alpha: 0.92)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(716, 114, 18, 4.0),
        const Radius.circular(2),
      ),
      tail,
    );
  }

  void _drawNeonEdge(Canvas canvas, Path body) {
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeJoin = StrokeJoin.round
        ..color = accent.withValues(alpha: 0.16),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(accent, Colors.white, 0.35)!.withValues(alpha: 0.72),
    );
  }

  void _drawMarquee(Canvas canvas, Path body) {
    for (final metric in body.computeMetrics()) {
      final length = metric.length;
      if (length <= 0) continue;

      final head = progress * length;
      _drawMarqueeSegment(canvas, metric, head, length, length * 0.18, 1.0);
      _drawMarqueeSegment(
        canvas,
        metric,
        (head - length * 0.14) % length,
        length,
        length * 0.09,
        0.40,
      );
    }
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
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = accent.withValues(alpha: 0.20 * intensity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = accent.withValues(alpha: 0.70 * intensity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(accent, Colors.white, 0.62)!
            .withValues(alpha: 0.98 * intensity),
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
  bool shouldRepaint(covariant _Car2dSilhouettePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accent != accent ||
        oldDelegate.drawMarquee != drawMarquee;
  }
}
