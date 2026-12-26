import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

/// 参照复古白胶唱片机样式绘制的唱片封面组件。
/// 默认不放置封面图；传入 [artworkBytes] 时将旋转唱片中心替换为圆形歌曲封面图，
/// 仅在播放且页面可见时缓慢匀速旋转。
class VinylTurntableCover extends StatefulWidget {
  const VinylTurntableCover({
    super.key,
    required this.accent,
    required this.isPlaying,
    this.isVisible = true,
    this.cornerRadius = 14.0,
    this.discColor = const Color(0xFFF1F4F8),
    this.baseColor = const Color(0xFFDDE2E8),
    this.artworkBytes,
  });

  final Color accent;
  final bool isPlaying;
  final bool isVisible;
  final double cornerRadius;
  final Color discColor;
  final Color baseColor;
  final Uint8List? artworkBytes;

  @override
  State<VinylTurntableCover> createState() => _VinylTurntableCoverState();
}

class _VinylTurntableCoverState extends State<VinylTurntableCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  ui.Image? _decodedArtwork;
  Uint8List? _decodedSourceBytes;
  int _decodeEpoch = 0;

  bool get _shouldAnimate => widget.isPlaying && widget.isVisible;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (_shouldAnimate) {
      _spinController.repeat();
    }
    _syncArtworkDecoding(force: true);
  }

  @override
  void didUpdateWidget(covariant VinylTurntableCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      if (_spinController.isAnimating) {
        _spinController.stop(canceled: false);
      }
    }
    if (!listEquals(oldWidget.artworkBytes, widget.artworkBytes)) {
      _syncArtworkDecoding();
    }
  }

  Future<void> _syncArtworkDecoding({bool force = false}) async {
    final bytes = widget.artworkBytes;
    if (!force && listEquals(_decodedSourceBytes, bytes)) return;
    final epoch = ++_decodeEpoch;
    _decodedSourceBytes = bytes;

    if (bytes == null || bytes.isEmpty) {
      final previous = _decodedArtwork;
      if (_decodedArtwork != null && mounted) {
        setState(() => _decodedArtwork = null);
      } else {
        _decodedArtwork = null;
      }
      previous?.dispose();
      return;
    }

    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || epoch != _decodeEpoch) {
        frame.image.dispose();
        return;
      }
      final previous = _decodedArtwork;
      setState(() {
        _decodedArtwork = frame.image;
      });
      previous?.dispose();
    } catch (_) {
      if (!mounted || epoch != _decodeEpoch) return;
      final previous = _decodedArtwork;
      setState(() {
        _decodedArtwork = null;
      });
      previous?.dispose();
    }
  }

  @override
  void dispose() {
    _decodeEpoch++;
    _decodedArtwork?.dispose();
    _decodedArtwork = null;
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: const ValueKey('vinyl-turntable-cover'),
      child: AnimatedBuilder(
        animation: _spinController,
        builder: (context, _) {
          return CustomPaint(
            painter: _VinylTurntablePainter(
              rotationTurns: _spinController.value,
              accent: widget.accent,
              isPlaying: widget.isPlaying,
              cornerRadius: widget.cornerRadius,
              discColor: widget.discColor,
              baseColor: widget.baseColor,
              artworkImage: _decodedArtwork,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _VinylTurntablePainter extends CustomPainter {
  const _VinylTurntablePainter({
    required this.rotationTurns,
    required this.accent,
    required this.isPlaying,
    required this.cornerRadius,
    required this.discColor,
    required this.baseColor,
    this.artworkImage,
  });

  final double rotationTurns;
  final Color accent;
  final bool isPlaying;
  final double cornerRadius;
  final Color discColor;
  final Color baseColor;
  final ui.Image? artworkImage;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final isPearlDefault =
        discColor.toARGB32() == 0xFFF1F4F8 && baseColor.toARGB32() == 0xFFDDE2E8;
    final discIsDark = discColor.computeLuminance() < 0.35;
    final baseIsDark = baseColor.computeLuminance() < 0.35;

    final baseGradColors = isPearlDefault
        ? const [
            Color(0xFFECEFF3),
            Color(0xFFDDE2E8),
            Color(0xFFCFD6DF),
          ]
        : [
            Color.lerp(baseColor, Colors.white, baseIsDark ? 0.14 : 0.28)!,
            baseColor,
            Color.lerp(baseColor, Colors.black, baseIsDark ? 0.22 : 0.10)!,
          ];

    final discGradColors = isPearlDefault
        ? const [
            Color(0xFFFBFCFE),
            Color(0xFFF1F4F8),
            Color(0xFFE6EAF0),
            Color(0xFFF5F7FA),
          ]
        : [
            Color.lerp(discColor, Colors.white, discIsDark ? 0.14 : 0.30)!,
            discColor,
            Color.lerp(discColor, Colors.black, discIsDark ? 0.24 : 0.10)!,
            Color.lerp(discColor, Colors.white, discIsDark ? 0.10 : 0.20)!,
          ];

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(cornerRadius.clamp(6.0, side * 0.24)),
    );

    // 1. 唱机底座
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: baseGradColors,
      ).createShader(rect);
    canvas.drawRRect(rrect, basePaint);

    // 底座高光与边框
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (side * 0.015).clamp(0.8, 1.8)
      ..color = Colors.white.withValues(alpha: baseIsDark ? 0.22 : 0.72);
    canvas.drawRRect(rrect.deflate(0.6), rimPaint);

    // 2. 唱片参数（居中略偏左，右侧给唱臂留出空间；宽屏底座时保持正圆且唱臂贴合盘面）
    final discRadius = side * 0.385;
    final discCenter = Offset(
      math.min(size.width * 0.45, size.width * 0.5 - side * 0.045),
      size.height * 0.51,
    );

    // 唱片底座投影
    canvas.drawCircle(
      discCenter + Offset(0, side * 0.018),
      discRadius * 1.015,
      Paint()
        ..color = Colors.black.withValues(alpha: baseIsDark ? 0.34 : 0.16)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.03),
    );

    // 3. 旋转中的唱片盘面
    canvas.save();
    canvas.translate(discCenter.dx, discCenter.dy);
    canvas.rotate(rotationTurns * 2 * math.pi);

    // 盘面底色渐变
    final discRect = Rect.fromCircle(center: Offset.zero, radius: discRadius);
    final discPaint = Paint()
      ..shader = RadialGradient(
        colors: discGradColors,
        stops: const [0.0, 0.45, 0.88, 1.0],
      ).createShader(discRect);
    canvas.drawCircle(Offset.zero, discRadius, discPaint);

    // 光泽反光扇区（旋转时产生细腻流光感）
    final sheenAlphaPrimary = discIsDark ? 0.16 : 0.52;
    final sheenAlphaSecondary = discIsDark ? 0.12 : 0.42;
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: sheenAlphaPrimary),
          Colors.white.withValues(alpha: 0.0),
          Colors.black.withValues(alpha: discIsDark ? 0.14 : 0.05),
          Colors.white.withValues(alpha: sheenAlphaSecondary),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.16, 0.34, 0.54, 0.72, 1.0],
      ).createShader(discRect);
    canvas.drawCircle(Offset.zero, discRadius * 0.98, sheenPaint);

    // 细密同心唱片纹路
    final hasArtwork = artworkImage != null;
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (side * 0.006).clamp(0.4, 0.9);
    final grooveColor = discIsDark
        ? Colors.white.withValues(alpha: 0.13)
        : const Color(0xFF94A3B8).withValues(alpha: 0.22);
    for (var f = hasArtwork ? 0.50 : 0.44; f <= 0.94; f += 0.055) {
      groovePaint.color = grooveColor;
      canvas.drawCircle(Offset.zero, discRadius * f, groovePaint);
    }

    // 唱片外圈描边
    canvas.drawCircle(
      Offset.zero,
      discRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.012).clamp(0.7, 1.4)
        ..color = isPearlDefault
            ? const Color(0xFFCBD5E1)
            : (discIsDark
                ? Colors.white.withValues(alpha: 0.18)
                : Color.lerp(discColor, const Color(0xFF94A3B8), 0.35)!),
    );

    if (artworkImage != null) {
      // 中心圆形歌曲封面图（随唱片同步旋转）
      final artRadius = discRadius * 0.45;
      final dstRect = Rect.fromCircle(center: Offset.zero, radius: artRadius);
      final imgSize = Size(
        artworkImage!.width.toDouble(),
        artworkImage!.height.toDouble(),
      );
      final fitted = applyBoxFit(BoxFit.cover, imgSize, dstRect.size);
      final srcRect = Alignment.center.inscribe(
        fitted.source,
        Offset.zero & imgSize,
      );

      canvas.save();
      canvas.clipPath(Path()..addOval(dstRect));
      canvas.drawImageRect(
        artworkImage!,
        srcRect,
        dstRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();

      // 封面边缘细环，增强与唱片盘面的层次感
      canvas.drawCircle(
        Offset.zero,
        artRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (side * 0.010).clamp(0.7, 1.4)
          ..color = discIsDark
              ? Colors.white.withValues(alpha: 0.24)
              : Colors.black.withValues(alpha: 0.10),
      );
    } else {
      // 中心纯色圆标（不放封面图）
      final labelRadius = discRadius * 0.36;
      canvas.drawCircle(
        Offset.zero,
        labelRadius,
        Paint()
          ..shader = RadialGradient(
            colors: isPearlDefault
                ? [
                    Color.lerp(const Color(0xFFF8FAFC), accent, 0.14)!,
                    Color.lerp(const Color(0xFFE2E8F0), accent, 0.24)!,
                  ]
                : [
                    Color.lerp(discColor, accent, discIsDark ? 0.28 : 0.16)!,
                    Color.lerp(discColor, accent, discIsDark ? 0.42 : 0.26)!,
                  ],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: labelRadius)),
      );

      // 圆标细环与极简旋转刻度点（让慢速旋转更易察觉）
      canvas.drawCircle(
        Offset.zero,
        labelRadius * 0.84,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (side * 0.008).clamp(0.5, 1.0)
          ..color = accent.withValues(alpha: discIsDark ? 0.65 : 0.45),
      );
      canvas.drawCircle(
        Offset(labelRadius * 0.62, 0),
        (side * 0.015).clamp(1.0, 2.0),
        Paint()..color = accent.withValues(alpha: discIsDark ? 0.9 : 0.75),
      );

      // 中心金属转轴
      canvas.drawCircle(
        Offset.zero,
        discRadius * 0.095,
        Paint()..color = const Color(0xFFCBD5E1),
      );
      canvas.drawCircle(
        Offset.zero,
        discRadius * 0.055,
        Paint()..color = const Color(0xFF64748B),
      );
    }

    canvas.restore();

    // 4. 右上角唱臂底座、配重块、金属唱臂与唱针（按盘面位置自适应，保证宽底座时唱针仍落在纹路上）
    final pivotX = math.min(
      size.width - side * 0.13,
      discCenter.dx + discRadius + side * 0.135,
    );
    final pivot = Offset(pivotX, math.max(side * 0.165, discCenter.dy - discRadius * 0.90));

    // 底座椭圆软垫
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pivot + Offset(0, side * 0.045),
          width: side * 0.14,
          height: side * 0.23,
        ),
        Radius.circular(side * 0.07),
      ),
      Paint()
        ..color = isPearlDefault
            ? const Color(0xFFD5DCE4)
            : (baseIsDark
                ? Colors.white.withValues(alpha: 0.14)
                : Color.lerp(baseColor, Colors.black, 0.08)!),
    );

    // 顶部金属配重锤
    final weightRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: pivot - Offset(0, side * 0.105),
        width: side * 0.12,
        height: side * 0.068,
      ),
      Radius.circular(side * 0.018),
    );
    canvas.drawRRect(
      weightRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF94A3B8), Color(0xFFF8FAFC), Color(0xFF64748B)],
        ).createShader(weightRect.outerRect),
    );

    // 唱臂路径（播放时落在唱片外圈，待机时略向右停靠）
    final armTip = isPlaying
        ? Offset(discCenter.dx + discRadius * 0.70, discCenter.dy + discRadius * 0.54)
        : Offset(discCenter.dx + discRadius * 0.86, discCenter.dy + discRadius * 0.58);
    final armElbow = Offset(pivot.dx, discCenter.dy + discRadius * 0.16);

    final armPath = Path()
      ..moveTo(pivot.dx, pivot.dy - side * 0.07)
      ..lineTo(armElbow.dx, armElbow.dy)
      ..quadraticBezierTo(
        pivot.dx,
        discCenter.dy + discRadius * 0.44,
        armTip.dx,
        armTip.dy,
      );

    // 唱臂阴影
    canvas.drawPath(
      armPath.shift(Offset(side * 0.01, side * 0.018)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.032).clamp(2.0, 4.0)
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.16),
    );

    // 唱臂金属管
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.028).clamp(1.8, 3.4)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFF8FAFC),
    );
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.012).clamp(0.8, 1.6)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF94A3B8),
    );

    // 唱臂转轴圆帽
    canvas.drawCircle(
      pivot,
      side * 0.056,
      Paint()..color = const Color(0xFFCBD5E1),
    );
    canvas.drawCircle(
      pivot,
      side * 0.044,
      Paint()..color = const Color(0xFFFFFFFF),
    );

    // 底部唱头与唱针
    canvas.save();
    canvas.translate(armTip.dx, armTip.dy);
    canvas.rotate(0.58);
    final headRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: side * 0.068,
        height: side * 0.115,
      ),
      Radius.circular(side * 0.034),
    );
    canvas.drawRRect(
      headRect,
      Paint()..color = Colors.black.withValues(alpha: 0.12),
    );
    canvas.drawRRect(
      headRect.shift(Offset(-side * 0.004, -side * 0.006)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    canvas.drawLine(
      Offset(0, side * 0.055),
      Offset(0, side * 0.085),
      Paint()
        ..strokeWidth = (side * 0.012).clamp(0.8, 1.4)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF64748B),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _VinylTurntablePainter oldDelegate) {
    return oldDelegate.rotationTurns != rotationTurns ||
        oldDelegate.accent != accent ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.discColor != discColor ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.artworkImage != artworkImage;
  }
}
