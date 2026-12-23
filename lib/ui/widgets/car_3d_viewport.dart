import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_2d_silhouette.dart';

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
  Size _lastSize = Size.zero;
  double _lastScale = 1.0;
  String? _lastAssetPath;
  String? _lastCustomPath;
  PerformanceTier? _lastTier;
  bool? _lastAutoRotate;
  bool _lastForce2d = false;
  String _last3dSource = 'none';

  bool get _show2d => widget.settings.forceCar2dDisplay || _unsupported;

  @override
  void initState() {
    super.initState();
    _lastTier = widget.settings.performanceTier;
    _lastAutoRotate = widget.settings.autoRotate3d;
    _lastAssetPath = widget.settings.homeCarModel.assetPath;
    _lastCustomPath = widget.settings.customModelPath;
    _lastForce2d = widget.settings.forceCar2dDisplay;
    if (_lastForce2d) {
      _notifyModelLoaded('2d_fallback');
    }
  }

  @override
  void didUpdateWidget(covariant Car3dViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final force2d = widget.settings.forceCar2dDisplay;
    if (force2d != _lastForce2d) {
      _lastForce2d = force2d;
      if (force2d) {
        _bridge.setVisibility(false);
        _notifyModelLoaded('2d_fallback');
      } else if (_textureId != null && !_unsupported) {
        _bridge.setVisibility(widget.isVisible);
        _notifyModelLoaded(_last3dSource);
      } else if (!_unsupported) {
        _textureId = null;
      }
    }

    if (oldWidget.isVisible != widget.isVisible && !_show2d) {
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
      if (!_show2d) {
        _reloadModel();
      }
    }
  }

  void _notifyModelLoaded(String source) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onModelLoaded?.call(source);
    });
  }

  Future<void> _reloadModel() async {
    final source = await _bridge.loadModel(
      assetPath: widget.settings.homeCarModel.assetPath,
      customModelPath: widget.settings.customModelPath,
    );
    if (mounted && source != null) {
      _last3dSource = source;
      widget.onModelLoaded?.call(source);
    }
  }

  Future<void> resetCamera() => _bridge.resetCamera();

  Future<void> _ensureInitialized(Size size, double dpr) async {
    if (_show2d || _initializing || _textureId != null || _unsupported) return;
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
        });
        widget.onModelLoaded?.call(result.loadedSource);
        return;
      }
      setState(() => _textureId = result.textureId);
      _last3dSource = result.loadedSource;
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
        if (!_show2d && _textureId == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _ensureInitialized(size, dpr);
          });
        } else if (!_show2d &&
            ((size.width - _lastSize.width).abs() > 2 ||
                (size.height - _lastSize.height).abs() > 2)) {
          _lastSize = size;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _bridge.resize(size.width.round(), size.height.round(), dpr);
            }
          });
        }

        if (_show2d) {
          return Car2dSilhouette(
            settings: widget.settings,
            animate: widget.isVisible,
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
