import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class Car3dViewport extends StatefulWidget {
  const Car3dViewport({
    super.key,
    required this.settings,
    required this.isVisible,
    this.onModelLoaded,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final ValueChanged<String>? onModelLoaded;

  @override
  State<Car3dViewport> createState() => Car3dViewportState();
}

class Car3dViewportState extends State<Car3dViewport> {
  final Car3dBridge _bridge = Car3dBridge();

  int? _textureId;
  bool _initializing = false;
  bool _unsupported = false;
  String? _fallbackReason;
  Size _lastSize = Size.zero;
  double _lastScale = 1.0;
  String? _lastAssetPath;
  String? _lastCustomPath;
  PerformanceTier? _lastTier;
  bool? _lastAutoRotate;

  @override
  void initState() {
    super.initState();
    _lastTier = widget.settings.performanceTier;
    _lastAutoRotate = widget.settings.autoRotate3d;
    _lastAssetPath = widget.settings.homeCarModel.assetPath;
    _lastCustomPath = widget.settings.customModelPath;
  }

  @override
  void didUpdateWidget(covariant Car3dViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _bridge.setVisibility(widget.isVisible);
    }

    final nextTier = widget.settings.performanceTier;
    final nextAutoRotate = widget.settings.autoRotate3d;
    if (nextTier != _lastTier || nextAutoRotate != _lastAutoRotate) {
      _lastTier = nextTier;
      _lastAutoRotate = nextAutoRotate;
      _bridge.updateSettings(
        tier: nextTier.key,
        autoRotate: nextAutoRotate,
      );
    }

    final nextAssetPath = widget.settings.homeCarModel.assetPath;
    final nextModelPath = widget.settings.customModelPath;
    if (nextAssetPath != _lastAssetPath || nextModelPath != _lastCustomPath) {
      _lastAssetPath = nextAssetPath;
      _lastCustomPath = nextModelPath;
      _reloadModel();
    }
  }

  Future<void> _reloadModel() async {
    final source = await _bridge.loadModel(
      assetPath: widget.settings.homeCarModel.assetPath,
      customModelPath: widget.settings.customModelPath,
    );
    if (mounted && source != null) {
      widget.onModelLoaded?.call(source);
    }
  }

  Future<void> resetCamera() => _bridge.resetCamera();

  Future<void> _ensureInitialized(Size size, double dpr) async {
    if (_initializing || _textureId != null || _unsupported) return;
    if (size.width < 100 || size.height < 100) return;

    _initializing = true;
    _lastSize = size;
    final result = await _bridge.init(
      width: size.width.round(),
      height: size.height.round(),
      dpr: dpr,
      tier: widget.settings.performanceTier.key,
      autoRotate: widget.settings.autoRotate3d,
      assetPath: widget.settings.homeCarModel.assetPath,
      customModelPath: widget.settings.customModelPath,
    );
    _initializing = false;

    if (!mounted) return;
    if (result != null) {
      if (!result.supported || result.textureId == null) {
        setState(() {
          _unsupported = true;
          _fallbackReason = result.reason;
        });
        widget.onModelLoaded?.call(result.loadedSource);
        return;
      }
      setState(() => _textureId = result.textureId);
      widget.onModelLoaded?.call(result.loadedSource);
      if (!widget.isVisible) {
        _bridge.setVisibility(false);
      }
    }
  }

  @override
  void dispose() {
    _bridge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (_textureId == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _ensureInitialized(size, dpr);
          });
        } else if ((size.width - _lastSize.width).abs() > 2 ||
            (size.height - _lastSize.height).abs() > 2) {
          _lastSize = size;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _bridge.resize(size.width.round(), size.height.round(), dpr);
            }
          });
        }

        if (_unsupported) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.directions_car_filled_rounded,
                  size: 88,
                  color: widget.settings.themePreset.accent.withValues(alpha: 0.78),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.settings.homeCarModel.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _fallbackReason ?? '已自动切换 2D 兼容视图（OpenGL ES 2.0）',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          );
        }

        if (_textureId == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.directions_car_rounded,
                  size: 84,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 10),
                Text(
                  '正在加载 3D 车辆视图...',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            _lastScale = 1.0;
            final nx = (details.localFocalPoint.dx / size.width).clamp(0.0, 1.0);
            final ny = (details.localFocalPoint.dy / size.height).clamp(0.0, 1.0);
            _bridge.orbitStart(nx, ny);
          },
          onScaleUpdate: (details) {
            final nx = (details.localFocalPoint.dx / size.width).clamp(0.0, 1.0);
            final ny = (details.localFocalPoint.dy / size.height).clamp(0.0, 1.0);
            _bridge.orbitUpdate(nx, ny);

            final scaleDelta = details.scale - _lastScale;
            if (scaleDelta.abs() > 0.01) {
              _bridge.zoom(-scaleDelta * 12.0);
              _lastScale = details.scale;
            }
          },
          onScaleEnd: (_) => _bridge.orbitEnd(),
          child: Texture(
            textureId: _textureId!,
            filterQuality: widget.settings.performanceTier == PerformanceTier.low
                ? FilterQuality.low
                : FilterQuality.medium,
          ),
        );
      },
    );
  }
}
