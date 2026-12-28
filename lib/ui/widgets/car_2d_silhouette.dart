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
    final silhouette = widget.settings.homeCar2dSilhouette;
    final palette = widget.settings.homeCar2dPalette;
    final colors = palette.resolve(accent);
    final geometry = _Car2dGeometry.of(silhouette);

    return Stack(
      key: const ValueKey('car-2d-silhouette'),
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            isComplex: true,
            painter: _Car2dStaticBodyPainter(
              accent: accent,
              palette: palette,
              colors: colors,
              enableBloom: enableBloom,
              silhouette: silhouette,
              geometry: geometry,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        if (widget.animate)
          RepaintBoundary(
            child: CustomPaint(
              willChange: true,
              painter: _Car2dMarqueePainter(
                progress: _controller,
                accent: accent,
                palette: palette,
                colors: colors,
                silhouette: silhouette,
                geometry: geometry,
              ),
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }
}

class _Car2dLampSpec {
  const _Car2dLampSpec({
    required this.head,
    required this.tailGlow,
    required this.tail,
    required this.rearBloomCenter,
    this.rearBloomSize = const Size(18, 8),
  });

  final Rect head;
  final Rect tailGlow;
  final Rect tail;
  final Offset rearBloomCenter;
  final Size rearBloomSize;
}

class _Car2dGeometry {
  _Car2dGeometry._({
    required this.bodyPath,
    required this.upperPath,
    required this.glassPath,
    required this.glassHighlightPath,
    required this.beltLinePath,
    required this.lamps,
    required this.fadeStartY,
    required this.fadeEndY,
    required this.groundGlowCenter,
    required this.bodyFillTop,
    required this.bodyFillBottom,
  }) : upperMetrics = upperPath.computeMetrics().toList(growable: false);

  static const designSize = Size(800, 200);
  static final Map<HomeCar2dSilhouette, _Car2dGeometry> _cache = {};

  final Path bodyPath;
  final Path upperPath;
  final Path glassPath;
  final Path glassHighlightPath;
  final Path beltLinePath;
  final List<ui.PathMetric> upperMetrics;
  final _Car2dLampSpec lamps;
  final double fadeStartY;
  final double fadeEndY;
  final Offset groundGlowCenter;
  final double bodyFillTop;
  final double bodyFillBottom;

  static _Car2dGeometry of(HomeCar2dSilhouette silhouette) {
    return _cache.putIfAbsent(silhouette, () => _build(silhouette));
  }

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

  static _Car2dGeometry _build(HomeCar2dSilhouette silhouette) {
    switch (silhouette) {
      case HomeCar2dSilhouette.sedan:
        return _fromPoints(
          upper: _sedanUpper,
          lower: _sedanLower,
          glass: _sedanGlass,
          glassHighlight: _sedanGlassHighlight,
          belt: _sedanBelt,
          lamps: const _Car2dLampSpec(
            head: Rect.fromLTWH(28, 90, 16, 2.2),
            tailGlow: Rect.fromLTWH(718, 64, 54, 8),
            tail: Rect.fromLTWH(726, 66.2, 44, 2.6),
            rearBloomCenter: Offset(752, 78),
          ),
          fadeStartY: 70,
          fadeEndY: 98,
          groundGlowCenter: const Offset(400, 118),
          bodyFillTop: 14,
          bodyFillBottom: 98,
        );
      case HomeCar2dSilhouette.suv:
        return _fromPoints(
          upper: _suvUpper,
          lower: _suvLower,
          glass: _suvGlass,
          glassHighlight: _suvGlassHighlight,
          belt: _suvBelt,
          lamps: const _Car2dLampSpec(
            head: Rect.fromLTWH(30, 104, 18, 2.6),
            tailGlow: Rect.fromLTWH(734, 70, 40, 16),
            tail: Rect.fromLTWH(742, 74, 24, 8),
            rearBloomCenter: Offset(760, 92),
            rearBloomSize: Size(18, 12),
          ),
          fadeStartY: 64,
          fadeEndY: 108,
          groundGlowCenter: const Offset(400, 132),
          bodyFillTop: 8,
          bodyFillBottom: 108,
        );
      case HomeCar2dSilhouette.mpv:
        return _fromPoints(
          upper: _mpvUpper,
          lower: _mpvLower,
          glass: _mpvGlass,
          glassHighlight: _mpvGlassHighlight,
          belt: _mpvBelt,
          lamps: const _Car2dLampSpec(
            head: Rect.fromLTWH(44, 112, 18, 2.6),
            tailGlow: Rect.fromLTWH(732, 72, 40, 30),
            tail: Rect.fromLTWH(742, 80, 22, 16),
            rearBloomCenter: Offset(756, 108),
            rearBloomSize: Size(16, 14),
          ),
          fadeStartY: 84,
          fadeEndY: 128,
          groundGlowCenter: const Offset(400, 150),
          bodyFillTop: 8,
          bodyFillBottom: 128,
        );
      case HomeCar2dSilhouette.sports:
        return _fromPoints(
          upper: _sportsUpper,
          lower: _sportsLower,
          glass: _sportsGlass,
          glassHighlight: _sportsGlassHighlight,
          belt: _sportsBelt,
          lamps: const _Car2dLampSpec(
            head: Rect.fromLTWH(40, 120, 16, 2.2),
            tailGlow: Rect.fromLTWH(712, 96, 62, 8),
            tail: Rect.fromLTWH(722, 98.2, 46, 2.6),
            rearBloomCenter: Offset(758, 112),
          ),
          fadeStartY: 98,
          fadeEndY: 136,
          groundGlowCenter: const Offset(400, 156),
          bodyFillTop: 44,
          bodyFillBottom: 136,
        );
    }
  }

  static _Car2dGeometry _fromPoints({
    required List<Offset> upper,
    required List<Offset> lower,
    required List<Offset> glass,
    required List<Offset> glassHighlight,
    required List<Offset> belt,
    required _Car2dLampSpec lamps,
    required double fadeStartY,
    required double fadeEndY,
    required Offset groundGlowCenter,
    required double bodyFillTop,
    required double bodyFillBottom,
  }) {
    return _Car2dGeometry._(
      bodyPath: _smoothClosedPath([...upper, ...lower.sublist(1, lower.length - 1)]),
      upperPath: _smoothOpenPath(upper),
      glassPath: _smoothClosedPath(glass),
      glassHighlightPath: _smoothOpenPath(glassHighlight),
      beltLinePath: _smoothOpenPath(belt),
      lamps: lamps,
      fadeStartY: fadeStartY,
      fadeEndY: fadeEndY,
      groundGlowCenter: groundGlowCenter,
      bodyFillTop: bodyFillTop,
      bodyFillBottom: bodyFillBottom,
    );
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

// 轿车：保留原主页流线侧视坐标。
const _sedanUpper = <Offset>[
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

const _sedanLower = <Offset>[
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

const _sedanGlass = <Offset>[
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
];

const _sedanGlassHighlight = <Offset>[
  Offset(242, 62),
  Offset(256, 48),
  Offset(278, 34),
];

const _sedanBelt = <Offset>[
  Offset(78, 76),
  Offset(148, 72),
  Offset(210, 70),
  Offset(242, 68),
  Offset(330, 70),
  Offset(450, 71),
  Offset(580, 70),
  Offset(680, 68),
  Offset(736, 68),
];

// SUV：凯迪拉克 XT5，更高车身、更长机盖、更直立的尾门。
const _suvUpper = <Offset>[
  Offset(22, 112),
  Offset(30, 98),
  Offset(44, 88),
  Offset(70, 82),
  Offset(108, 78),
  Offset(154, 76),
  Offset(204, 74),
  Offset(246, 73),
  Offset(268, 70),
  Offset(282, 58),
  Offset(298, 42),
  Offset(322, 28),
  Offset(358, 18),
  Offset(406, 12),
  Offset(466, 10),
  Offset(526, 12),
  Offset(580, 16),
  Offset(628, 22),
  Offset(668, 30),
  Offset(702, 38),
  Offset(728, 46),
  Offset(748, 54),
  Offset(762, 64),
  Offset(772, 76),
  Offset(778, 88),
];

const _suvLower = <Offset>[
  Offset(778, 88),
  Offset(778, 98),
  Offset(768, 106),
  Offset(748, 110),
  Offset(690, 112),
  Offset(530, 113),
  Offset(370, 114),
  Offset(220, 115),
  Offset(130, 116),
  Offset(80, 118),
  Offset(46, 122),
  Offset(28, 118),
  Offset(22, 112),
];

const _suvGlass = <Offset>[
  Offset(276, 66),
  Offset(290, 48),
  Offset(312, 32),
  Offset(346, 20),
  Offset(396, 14),
  Offset(456, 12),
  Offset(516, 14),
  Offset(570, 20),
  Offset(616, 28),
  Offset(656, 36),
  Offset(690, 44),
  Offset(718, 52),
  Offset(740, 60),
  Offset(700, 64),
  Offset(580, 65),
  Offset(450, 65),
  Offset(340, 66),
  Offset(292, 66),
];

const _suvGlassHighlight = <Offset>[
  Offset(276, 62),
  Offset(292, 44),
  Offset(316, 28),
];

const _suvBelt = <Offset>[
  Offset(78, 80),
  Offset(150, 76),
  Offset(220, 74),
  Offset(268, 72),
  Offset(360, 68),
  Offset(480, 66),
  Offset(600, 64),
  Offset(700, 62),
  Offset(752, 64),
];

// MPV：典型商务车，短车头、高平车顶、长侧窗、近乎直立尾门。
const _mpvUpper = <Offset>[
  Offset(38, 124),
  Offset(46, 110),
  Offset(58, 98),
  Offset(78, 90),
  Offset(108, 86),
  Offset(142, 84),
  Offset(168, 82),
  Offset(180, 74),
  Offset(190, 58),
  Offset(204, 40),
  Offset(224, 24),
  Offset(256, 14),
  Offset(310, 10),
  Offset(390, 8),
  Offset(480, 8),
  Offset(560, 10),
  Offset(630, 14),
  Offset(684, 20),
  Offset(722, 28),
  Offset(748, 38),
  Offset(764, 52),
  Offset(772, 70),
  Offset(776, 88),
];

const _mpvLower = <Offset>[
  Offset(776, 88),
  Offset(776, 104),
  Offset(768, 116),
  Offset(748, 122),
  Offset(680, 126),
  Offset(520, 128),
  Offset(360, 129),
  Offset(210, 130),
  Offset(130, 132),
  Offset(86, 134),
  Offset(56, 132),
  Offset(42, 128),
  Offset(38, 124),
];

const _mpvGlass = <Offset>[
  Offset(186, 78),
  Offset(198, 54),
  Offset(214, 34),
  Offset(240, 20),
  Offset(290, 14),
  Offset(370, 12),
  Offset(470, 12),
  Offset(560, 14),
  Offset(630, 18),
  Offset(680, 26),
  Offset(716, 36),
  Offset(740, 48),
  Offset(748, 62),
  Offset(700, 78),
  Offset(560, 80),
  Offset(400, 80),
  Offset(260, 79),
  Offset(200, 78),
];

const _mpvGlassHighlight = <Offset>[
  Offset(186, 74),
  Offset(200, 48),
  Offset(220, 28),
];

const _mpvBelt = <Offset>[
  Offset(90, 88),
  Offset(140, 84),
  Offset(176, 82),
  Offset(260, 82),
  Offset(400, 82),
  Offset(540, 82),
  Offset(660, 80),
  Offset(740, 78),
];

// 跑车：经典保时捷 911，低趴、座舱后移、溜背快背。
const _sportsUpper = <Offset>[
  Offset(36, 126),
  Offset(46, 116),
  Offset(62, 108),
  Offset(90, 102),
  Offset(132, 99),
  Offset(182, 97),
  Offset(236, 96),
  Offset(286, 95),
  Offset(318, 92),
  Offset(338, 82),
  Offset(360, 68),
  Offset(390, 56),
  Offset(428, 48),
  Offset(474, 44),
  Offset(522, 46),
  Offset(568, 54),
  Offset(612, 64),
  Offset(654, 74),
  Offset(694, 84),
  Offset(730, 92),
  Offset(758, 98),
  Offset(774, 102),
  Offset(782, 106),
];

const _sportsLower = <Offset>[
  Offset(782, 106),
  Offset(782, 114),
  Offset(772, 122),
  Offset(750, 128),
  Offset(690, 132),
  Offset(530, 134),
  Offset(370, 135),
  Offset(220, 136),
  Offset(140, 138),
  Offset(88, 140),
  Offset(54, 142),
  Offset(40, 136),
  Offset(36, 126),
];

const _sportsGlass = <Offset>[
  Offset(328, 90),
  Offset(346, 74),
  Offset(372, 60),
  Offset(408, 50),
  Offset(454, 46),
  Offset(504, 48),
  Offset(550, 56),
  Offset(594, 66),
  Offset(636, 76),
  Offset(674, 84),
  Offset(706, 90),
  Offset(730, 94),
  Offset(676, 96),
  Offset(560, 97),
  Offset(450, 97),
  Offset(368, 95),
  Offset(336, 92),
];

const _sportsGlassHighlight = <Offset>[
  Offset(328, 86),
  Offset(348, 70),
  Offset(376, 56),
];

const _sportsBelt = <Offset>[
  Offset(96, 102),
  Offset(176, 99),
  Offset(250, 97),
  Offset(320, 94),
  Offset(410, 94),
  Offset(520, 93),
  Offset(630, 90),
  Offset(720, 92),
  Offset(760, 98),
];

class _Car2dStaticBodyPainter extends CustomPainter {
  _Car2dStaticBodyPainter({
    required this.accent,
    required this.palette,
    required this.colors,
    required this.enableBloom,
    required this.silhouette,
    required this.geometry,
  });

  final Color accent;
  final HomeCar2dPalette palette;
  final HomeCar2dPaletteColors colors;
  final bool enableBloom;
  final HomeCar2dSilhouette silhouette;
  final _Car2dGeometry geometry;

  Color get _neon => colors.neon;
  Color get _neonCore => colors.neonCore;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.save();
    _Car2dGeometry.applyViewportTransform(canvas, size);

    _drawGroundGlow(canvas);
    _drawFadedLowerBody(canvas);
    _drawNeonContour(canvas, geometry.upperPath, intensity: 1.0, coreWidth: 1.65);
    _drawLamps(canvas);

    canvas.restore();
  }

  void _drawFadedLowerBody(Canvas canvas) {
    final layerBounds = Rect.fromLTWH(
      0,
      0,
      _Car2dGeometry.designSize.width,
      _Car2dGeometry.designSize.height,
    );
    canvas.saveLayer(layerBounds, Paint());
    _drawBody(canvas, geometry.bodyPath);
    _drawGlass(canvas, geometry.glassPath);
    _drawBeltLine(canvas, geometry.beltLinePath);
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
          Offset(400, geometry.fadeStartY),
          Offset(400, geometry.fadeEndY),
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
        geometry.groundGlowCenter,
        280,
        [
          _neon.withValues(alpha: 0.08),
          Colors.black.withValues(alpha: 0.0),
        ],
      );
    canvas.drawOval(
      Rect.fromCenter(center: geometry.groundGlowCenter, width: 640, height: 24),
      glow,
    );
  }

  void _drawBody(Canvas canvas, Path body) {
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        Offset(80, geometry.bodyFillTop),
        Offset(80, geometry.bodyFillBottom),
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
        Offset(300, geometry.bodyFillTop + 8),
        Offset(680, geometry.fadeEndY - 8),
        [
          _neon.withValues(alpha: 0.08),
          const Color(0xFF04060A).withValues(alpha: 0.35),
        ],
      );
    canvas.drawPath(glass, paint);

    canvas.drawPath(
      geometry.glassHighlightPath,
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
    final lamps = geometry.lamps;
    final head = Paint()
      ..color = colors.headLamp.withValues(alpha: 0.90)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 2.2)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(lamps.head, const Radius.circular(2)),
      head,
    );

    final tailGlow = Paint()
      ..color = colors.tailGlow.withValues(alpha: 0.55)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 7)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(lamps.tailGlow, const Radius.circular(4)),
      tailGlow,
    );

    final tail = Paint()
      ..color = colors.tail.withValues(alpha: 0.96)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 1.6)
          : null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(lamps.tail, const Radius.circular(2)),
      tail,
    );

    final rearBloom = Paint()
      ..color = _neon.withValues(alpha: 0.22)
      ..maskFilter = enableBloom
          ? const MaskFilter.blur(BlurStyle.normal, 6)
          : null;
    canvas.drawOval(
      Rect.fromCenter(
        center: lamps.rearBloomCenter,
        width: lamps.rearBloomSize.width,
        height: lamps.rearBloomSize.height,
      ),
      rearBloom,
    );
  }

  @override
  bool shouldRepaint(covariant _Car2dStaticBodyPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.enableBloom != enableBloom ||
        oldDelegate.silhouette != silhouette ||
        (palette == HomeCar2dPalette.followTheme && oldDelegate.accent != accent);
  }
}

class _Car2dMarqueePainter extends CustomPainter {
  _Car2dMarqueePainter({
    required Animation<double> progress,
    required this.accent,
    required this.palette,
    required this.colors,
    required this.silhouette,
    required this.geometry,
  })  : _progress = progress,
        super(repaint: progress) {
    _headGlowColor = colors.neon.withValues(alpha: 0.22);
    _headCoreColor = colors.neonCore.withValues(alpha: 0.95);
    _trailGlowColor = colors.neon.withValues(alpha: 0.22 * 0.38);
    _trailCoreColor = colors.neonCore.withValues(alpha: 0.95 * 0.38);
    _glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    _corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
  }

  final Animation<double> _progress;
  final Color accent;
  final HomeCar2dPalette palette;
  final HomeCar2dPaletteColors colors;
  final HomeCar2dSilhouette silhouette;
  final _Car2dGeometry geometry;

  late final Color _headGlowColor;
  late final Color _headCoreColor;
  late final Color _trailGlowColor;
  late final Color _trailCoreColor;
  late final Paint _glowPaint;
  late final Paint _corePaint;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.save();
    _Car2dGeometry.applyViewportTransform(canvas, size);

    for (final metric in geometry.upperMetrics) {
      final length = metric.length;
      if (length <= 0) continue;

      final head = _progress.value * length;
      _drawMarqueeSegment(
        canvas,
        metric,
        head,
        length,
        length * 0.16,
        _headGlowColor,
        _headCoreColor,
      );
      _drawMarqueeSegment(
        canvas,
        metric,
        (head - length * 0.12) % length,
        length,
        length * 0.07,
        _trailGlowColor,
        _trailCoreColor,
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
    Color glowColor,
    Color coreColor,
  ) {
    final path = _extractWrappedPath(metric, start, segmentLength, length);

    _glowPaint.color = glowColor;
    canvas.drawPath(path, _glowPaint);
    _corePaint.color = coreColor;
    canvas.drawPath(path, _corePaint);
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
    return oldDelegate._progress != _progress ||
        oldDelegate.palette != palette ||
        oldDelegate.silhouette != silhouette ||
        (palette == HomeCar2dPalette.followTheme && oldDelegate.accent != accent);
  }
}
