import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

const int kMusicSpectrumBandCount = 28;

/// 按可用宽度计算频谱柱布局，保证总宽度不超过绘制区域。
@visibleForTesting
class MusicSpectrumBarLayout {
  const MusicSpectrumBarLayout({
    required this.barWidth,
    required this.gap,
    required this.startX,
  });

  final double barWidth;
  final double gap;
  final double startX;

  double totalWidth(int count) =>
      count <= 0 ? 0 : barWidth * count + gap * (count - 1);

  static MusicSpectrumBarLayout compute(double width, int count) {
    if (width <= 0 || count <= 0) {
      return const MusicSpectrumBarLayout(barWidth: 0, gap: 0, startX: 0);
    }
    if (count == 1) {
      final barWidth = math.min(10.0, width);
      return MusicSpectrumBarLayout(
        barWidth: barWidth,
        gap: 0,
        startX: (width - barWidth) / 2,
      );
    }

    const gapFactor = 0.36;
    const maxBarWidth = 10.0;
    final fittedBarWidth = width / (count + (count - 1) * gapFactor);
    var barWidth = math.min(maxBarWidth, fittedBarWidth);
    var gap = math.min(3.2, math.max(0.35, barWidth * gapFactor));
    var totalWidth = barWidth * count + gap * (count - 1);
    if (totalWidth > width) {
      gap = math.max(0.3, math.min(gap, width / (count * 4)));
      barWidth = (width - gap * (count - 1)) / count;
      if (barWidth <= 0) {
        gap = 0;
        barWidth = width / count;
      }
      totalWidth = barWidth * count + gap * (count - 1);
    }
    return MusicSpectrumBarLayout(
      barWidth: barWidth,
      gap: gap,
      startX: math.max(0.0, (width - totalWidth) / 2),
    );
  }
}

/// 播放进度条上方的音乐频谱条。
/// 优先使用原生 FFT；未授权、无插件或全零帧时回退到与播放状态同步的模拟律动。
class MusicSpectrumBar extends StatefulWidget {
  const MusicSpectrumBar({
    super.key,
    required this.isPlaying,
    this.isVisible = true,
    this.colorMode = SpectrumColorMode.gradient,
    required this.primaryColor,
    required this.secondaryColor,
    this.performanceTier = PerformanceTier.medium,
    this.spectrumStream,
    this.height = 42,
    this.bandCount = kMusicSpectrumBandCount,
  });

  final bool isPlaying;
  final bool isVisible;
  final SpectrumColorMode colorMode;
  final Color primaryColor;
  final Color secondaryColor;
  final PerformanceTier performanceTier;
  final Stream<List<double>>? spectrumStream;
  final double height;
  final int bandCount;

  @override
  State<MusicSpectrumBar> createState() => _MusicSpectrumBarState();
}

class _MusicSpectrumBarState extends State<MusicSpectrumBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ticker;
  StreamSubscription<List<double>>? _spectrumSub;
  late List<double> _levels;
  late List<double> _targets;
  DateTime? _lastLiveFrameAt;
  bool _hasLiveEnergy = false;
  double _simTime = 0;

  int get _bandCount => widget.bandCount.clamp(4, kMusicSpectrumBandCount);

  bool get _shouldAnimate => widget.isPlaying && widget.isVisible;

  bool get _enableGlow => widget.performanceTier != PerformanceTier.low;

  void _resetBands() {
    _levels = List<double>.filled(_bandCount, 0.06);
    _targets = List<double>.filled(_bandCount, 0.06);
  }

  @override
  void initState() {
    super.initState();
    _resetBands();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 16),
    )..addListener(_onTick);
    _subscribeSpectrum();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant MusicSpectrumBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bandCount != widget.bandCount) {
      _resetBands();
    }
    if (oldWidget.spectrumStream != widget.spectrumStream) {
      _subscribeSpectrum();
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _spectrumSub?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _subscribeSpectrum() {
    _spectrumSub?.cancel();
    _spectrumSub = null;
    final stream = widget.spectrumStream;
    if (stream == null) return;
    _spectrumSub = stream.listen((bands) {
      if (!mounted || bands.isEmpty) return;
      var energy = 0.0;
      final count = _levels.length;
      for (var i = 0; i < count; i++) {
        final srcIndex = bands.length <= 1
            ? 0
            : ((i * (bands.length - 1)) / (count - 1)).round().clamp(0, bands.length - 1);
        final value = bands[srcIndex].clamp(0.0, 1.0);
        _targets[i] = value;
        energy += value;
      }
      _hasLiveEnergy = energy > 0.04;
      _lastLiveFrameAt = DateTime.now();
    }, onError: (_) {});
  }

  void _syncTicker() {
    if (_shouldAnimate) {
      if (!_ticker.isAnimating) {
        _ticker.repeat();
      }
    } else if (_ticker.isAnimating) {
      _ticker.stop();
      _decayToIdle();
    }
  }

  void _decayToIdle() {
    var changed = false;
    for (var i = 0; i < _levels.length; i++) {
      if ((_levels[i] - 0.06).abs() > 0.004) {
        _levels[i] = 0.06;
        changed = true;
      }
      _targets[i] = 0.06;
    }
    if (changed && mounted) {
      setState(() {});
    }
  }

  bool get _useLiveBands {
    final last = _lastLiveFrameAt;
    if (!_hasLiveEnergy || last == null) return false;
    return DateTime.now().difference(last) < const Duration(milliseconds: 280);
  }

  void _onTick() {
    if (!_shouldAnimate) return;
    _simTime += 0.016;
    final live = _useLiveBands;
    for (var i = 0; i < _levels.length; i++) {
      final target = live ? _targets[i] : _simulatedBand(i, _simTime);
      final current = _levels[i];
      final rising = target > current;
      final factor = rising ? 0.42 : 0.16;
      _levels[i] = current + (target - current) * factor;
    }
    if (mounted) setState(() {});
  }

  double _simulatedBand(int index, double time) {
    final count = _levels.length;
    final t = count <= 1 ? 0.0 : index / (count - 1);
    final bass = 0.34 + 0.42 * (0.5 + 0.5 * math.sin(time * 2.15));
    final mid = 0.22 + 0.38 * (0.5 + 0.5 * math.sin(time * 3.35 + index * 0.41));
    final high = 0.16 + 0.28 * (0.5 + 0.5 * math.sin(time * 4.8 + index * 0.63));
    final beatPhase = math.sin(time * math.pi * 2 * 1.72);
    final beat = math.pow(math.max(0.0, beatPhase), 7).toDouble();
    final envelope = t < 0.28
        ? bass
        : (t < 0.68 ? mid : high);
    final sparkle = 0.08 * math.sin(time * 7.4 + index * 0.9);
    return (envelope * (0.72 + 0.28 * (1 - t)) + beat * (1.0 - t) * 0.55 + sparkle)
        .clamp(0.08, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: const ValueKey('music-spectrum-bar'),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ClipRect(
          child: CustomPaint(
            painter: _MusicSpectrumPainter(
              levels: List<double>.from(_levels),
              colorMode: widget.colorMode,
              primaryColor: widget.primaryColor,
              secondaryColor: widget.secondaryColor,
              enableGlow: _enableGlow,
              isPlaying: widget.isPlaying,
            ),
          ),
        ),
      ),
    );
  }
}

class _MusicSpectrumPainter extends CustomPainter {
  const _MusicSpectrumPainter({
    required this.levels,
    required this.colorMode,
    required this.primaryColor,
    required this.secondaryColor,
    required this.enableGlow,
    required this.isPlaying,
  });

  final List<double> levels;
  final SpectrumColorMode colorMode;
  final Color primaryColor;
  final Color secondaryColor;
  final bool enableGlow;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || levels.isEmpty) return;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final count = levels.length;
    final layout = MusicSpectrumBarLayout.compute(size.width, count);
    final barWidth = layout.barWidth;
    final gap = layout.gap;
    final startX = layout.startX;
    final minHeight = (size.height * 0.12).clamp(2.0, 5.0);
    final radius = Radius.circular(
      math.min(barWidth / 2, (barWidth * 0.45).clamp(0.4, 3.4)),
    );

    for (var i = 0; i < count; i++) {
      final level = isPlaying ? levels[i].clamp(0.06, 1.0) : 0.08;
      final barHeight = minHeight + (size.height - minHeight) * level;
      final left = startX + i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - barHeight, barWidth, barHeight),
        radius,
      );

      final paint = Paint();
      if (colorMode == SpectrumColorMode.gradient) {
        paint.shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [primaryColor, secondaryColor],
        ).createShader(rect.outerRect);
      } else {
        paint.color = primaryColor;
      }

      if (enableGlow) {
        canvas.drawRRect(
          rect.inflate(0.6),
          Paint()
            ..color = (colorMode == SpectrumColorMode.gradient
                    ? Color.lerp(primaryColor, secondaryColor, 0.45)!
                    : primaryColor)
                .withValues(alpha: 0.22)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
        );
      }
      canvas.drawRRect(rect, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MusicSpectrumPainter oldDelegate) {
    return oldDelegate.colorMode != colorMode ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.enableGlow != enableGlow ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.levels != levels;
  }
}
