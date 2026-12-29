import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_3d_viewport.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/home_music_card.dart';
import 'package:daiz_launcher/ui/widgets/home_vehicle_card.dart';
import 'package:daiz_launcher/ui/widgets/launcher_background.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';

class Home3dPage extends StatefulWidget {
  const Home3dPage({
    super.key,
    required this.settings,
    required this.isVisible,
    required this.weather,
    required this.onGoDashboard,
    required this.onGoSettings,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final WeatherSnapshot? weather;
  final VoidCallback onGoDashboard;
  final VoidCallback onGoSettings;

  @override
  State<Home3dPage> createState() => _Home3dPageState();
}

class _Home3dPageState extends State<Home3dPage> with WidgetsBindingObserver {
  static const double _defaultHomeMediaCardHeight = 122;
  static const double _wifiReserveWidth = 48;
  static const double _musicPreferredWidth = 328;
  static const double _vehiclePreferredWidth = 324;

  final GlobalKey<Car3dViewportState> _viewportKey = GlobalKey<Car3dViewportState>();
  final SystemBridge _systemBridge = SystemBridge();

  Timer? _clockTimer;
  Timer? _deferredWifiTimer;
  StreamSubscription<bool>? _wifiSub;
  DateTime _now = DateTime.now();
  String _loadedSource = 'demo_suv';
  bool _wifiConnected = false;
  Map<String, String> _appIconPaths = const {};
  final GlobalKey _homeVehicleCardKey = GlobalKey();
  double _homeMusicCardHeight = _defaultHomeMediaCardHeight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncClockTimer();
    if (widget.isVisible) {
      _refreshWifiStatus();
      _loadQuickAppIcons();
    }
    _wifiSub = _systemBridge.wifiConnectedStream.listen(
      (connected) {
        if (!mounted) return;
        if (!widget.isVisible) {
          _wifiConnected = connected;
          return;
        }
        setState(() => _wifiConnected = connected);
      },
      onError: (_) {},
    );
  }

  void _syncClockTimer() {
    if (widget.isVisible) {
      if (_clockTimer != null) return;
      _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && widget.isVisible) setState(() => _now = DateTime.now());
      });
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
  }

  @override
  void didUpdateWidget(covariant Home3dPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final quickAppsChanged = oldWidget.settings.homeShowQuickApps !=
            widget.settings.homeShowQuickApps ||
        oldWidget.settings.homeQuickApps.map((app) => app.packageName).join('|') !=
            widget.settings.homeQuickApps.map((app) => app.packageName).join('|');
    if (quickAppsChanged && widget.isVisible) {
      _loadQuickAppIcons();
    }
    if (oldWidget.isVisible != widget.isVisible) {
      _syncClockTimer();
      if (widget.isVisible) {
        setState(() => _now = DateTime.now());
        _loadQuickAppIcons();
        _deferredWifiTimer?.cancel();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !widget.isVisible) return;
          _deferredWifiTimer?.cancel();
          _deferredWifiTimer = Timer(const Duration(milliseconds: 280), () {
            if (mounted && widget.isVisible) {
              _refreshWifiStatus();
            }
          });
        });
      } else {
        _deferredWifiTimer?.cancel();
        _deferredWifiTimer = null;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isVisible) {
      _now = DateTime.now();
      _refreshWifiStatus();
      _loadQuickAppIcons();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wifiSub?.cancel();
    _deferredWifiTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshWifiStatus() async {
    final connected = await _systemBridge.getWifiConnected();
    if (!mounted) return;
    setState(() => _wifiConnected = connected);
  }

  Future<void> _openWifiSettings() async {
    final ok = await _systemBridge.openWifiSettings();
    if (!ok && mounted) {
      showLauncherSnackBar(context,
        const SnackBar(content: Text('无法打开系统 WiFi 设置')),
      );
    }
  }

  String _timeStr() {
    final h = widget.settings.use24Hour
        ? _now.hour
        : (_now.hour % 12 == 0 ? 12 : _now.hour % 12);
    return '${h.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
  }

  String _dateStr() {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final w = weekdays[_now.weekday - 1];
    return '$w · ${_now.month.toString().padLeft(2, '0')}/${_now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _loadQuickAppIcons() async {
    if (!widget.settings.homeShowQuickApps) return;
    final apps = await _systemBridge.getInstalledApps();
    if (!mounted) return;
    setState(() {
      _appIconPaths = {
        for (final app in apps)
          if (app.packageName.isNotEmpty && app.iconPath.isNotEmpty)
            app.packageName: app.iconPath,
      };
    });
  }

  Future<void> _launchFirstAvailable(List<String> packages, String label) async {
    for (final pkg in packages) {
      if (await _systemBridge.launchApp(pkg)) return;
    }
    if (!mounted) return;
    showLauncherSnackBar(context,
      SnackBar(content: Text('未检测到已安装的$label')),
    );
  }

  Future<void> _openQuickApp(HomeQuickApp app) async {
    if (app.isDashboard) {
      widget.onGoDashboard();
      return;
    }
    if (app.isAmapFallback) {
      await _launchFirstAvailable(
        const ['com.autonavi.amapauto', 'com.autonavi.minimap'],
        app.label,
      );
      return;
    }
    if (app.isKuwoFallback) {
      await _launchFirstAvailable(
        const ['cn.kuwo.kwmusiccas', 'cn.kuwo.kwmusiccar', 'cn.kuwo.player', 'cn.kuwo.music'],
        app.label,
      );
      return;
    }
    final ok = await _systemBridge.launchApp(app.packageName);
    if (!ok && mounted) {
      showLauncherSnackBar(context,
        SnackBar(content: Text('无法打开 ${app.label}')),
      );
    }
  }

  IconData _quickAppIcon(HomeQuickApp app) {
    if (app.isDashboard) return Icons.dashboard_rounded;
    if (app.isAmapFallback) return Icons.navigation_rounded;
    if (app.isKuwoFallback) return Icons.music_note_rounded;
    return Icons.apps_rounded;
  }

  Widget _buildHomeCards() {
    final settings = widget.settings;
    final showMusic = settings.homeShowMusicCard;
    final showVehicle = settings.homeShowVehicleCard;
    final showQuickApps = settings.homeShowQuickApps;

    return LayoutBuilder(
      builder: (context, constraints) {
        final mediaWidth = _preferredMediaCardsWidth(
          showMusic: showMusic,
          showVehicle: showVehicle,
        );
        final canShareBottomRow = mediaWidth <=
            (constraints.maxWidth - _wifiReserveWidth - 12);
        final liftMediaCards = (showMusic || showVehicle) &&
            (showQuickApps || !canShareBottomRow);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (liftMediaCards) ...[
              _buildHomeMediaCards(),
              const SizedBox(height: 10),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _WifiStatusButton(
                  settings: settings,
                  connected: _wifiConnected,
                  onTap: _openWifiSettings,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: showQuickApps
                        ? _buildHomeQuickApps()
                        : liftMediaCards
                            ? const SizedBox.shrink()
                            : _buildHomeMediaCards(),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  double _preferredMediaCardsWidth({
    required bool showMusic,
    required bool showVehicle,
  }) {
    var width = 0.0;
    if (showMusic) width += _musicPreferredWidth;
    if (showVehicle) width += _vehiclePreferredWidth;
    if (showMusic && showVehicle) width += 10;
    return width;
  }

  Widget _buildHomeMediaCards() {
    final settings = widget.settings;
    final showMusic = settings.homeShowMusicCard;
    final showVehicle = settings.homeShowVehicleCard;
    if (!showMusic && !showVehicle) return const SizedBox.shrink();

    if (showMusic) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncHomeMusicCardHeight();
      });
    }

    final musicCard = showMusic
        ? HomeMusicCard(
            settings: settings,
            isVisible: widget.isVisible,
            height: _homeMusicCardHeight,
          )
        : null;
    final vehicleCard = showVehicle
        ? HomeVehicleCard(
            key: _homeVehicleCardKey,
            settings: settings,
            isVisible: widget.isVisible,
          )
        : null;

    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 10,
      runSpacing: 8,
      children: [
        ?musicCard,
        ?vehicleCard,
      ],
    );
  }

  void _syncHomeMusicCardHeight() {
    var nextHeight = _defaultHomeMediaCardHeight;
    if (widget.settings.homeShowVehicleCard) {
      final box =
          _homeVehicleCardKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        nextHeight = box.size.height;
      }
    }
    if ((nextHeight - _homeMusicCardHeight).abs() < 0.5) return;
    setState(() => _homeMusicCardHeight = nextHeight);
  }

  Widget _buildHomeQuickApps() {
    final settings = widget.settings;
    return Wrap(
      key: const ValueKey('home-quick-apps'),
      alignment: WrapAlignment.end,
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final app in settings.homeQuickApps)
          _QuickActionPill(
            key: ValueKey('home-quick-app-${app.packageName}'),
            settings: settings,
            icon: _quickAppIcon(app),
            iconPath: app.isBuiltin ? null : _appIconPaths[app.packageName],
            label: app.label,
            accentHighlight: app.isDashboard,
            onTap: () => _openQuickApp(app),
          ),
      ],
    );
  }

  bool get _isUsing2dView =>
      widget.settings.forceCar2dDisplay || _loadedSource == '2d_fallback';

  String _modelLabel() {
    if (_loadedSource == 'custom_file' && widget.settings.customModelPath != null) {
      return '已载入自定义 3D 模型';
    }
    if (_loadedSource == 'demo_suv') {
      return '途观 SUV 演示模型';
    }
    return widget.settings.homeCarModel.label;
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.settings.cornerRadius;
    final accent = widget.settings.theme.accent;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: LauncherBackground(
        preset: widget.settings.homeBgPreset,
        customImagePath: widget.settings.homeBgImagePath,
        dimOpacity: widget.settings.bgDimOpacity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 中央透明背景 3D 途观视口
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Car3dViewport(
                  key: _viewportKey,
                  settings: widget.settings,
                  isVisible: widget.isVisible,
                  onModelLoaded: (src) {
                    if (mounted) setState(() => _loadedSource = src);
                  },
                ),
              ),
            ),

            // 左上角车机时钟与天气轻提示（参考图1）
            Positioned(
              top: 22,
              left: 26,
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _timeStr(),
                      key: const ValueKey('home-clock-time'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: widget.settings.homeClockFontSize,
                        fontWeight: widget.settings.homeClockFontWeightValue,
                        height: 1.0,
                        letterSpacing: 1.5,
                        shadows: const [Shadow(color: Colors.black38, blurRadius: 12)],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          _dateStr(),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: widget.settings.homeClockDateFontSize,
                            fontWeight: widget.settings.homeClockFontWeight >= 500
                                ? widget.settings.homeClockFontWeightValue
                                : FontWeight.w500,
                            shadows: const [Shadow(color: Colors.black38, blurRadius: 8)],
                          ),
                        ),
                        if (widget.settings.showWeather && widget.weather != null) ...[
                          const SizedBox(width: 14),
                          Icon(
                            widget.weather!.conditionIcon,
                            size: widget.settings.homeClockDateFontSize,
                            color: accent,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${widget.weather!.displayTemp(widget.settings.useFahrenheit).round()}° ${widget.weather!.conditionText}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: widget.settings.homeClockWeatherFontSize,
                              fontWeight: widget.settings.homeClockFontWeight >= 500
                                  ? widget.settings.homeClockFontWeightValue
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // 右上角模型标签与重置视角按钮（仅 3D 视图时展示）
            if (!_isUsing2dView)
              Positioned(
                top: 22,
                right: 22,
                child: Row(
                  children: [
                    CarSurfaceCard(
                      settings: widget.settings,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      alpha: 0.56,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.view_in_ar_rounded, size: 16, color: accent),
                          const SizedBox(width: 6),
                          Text(
                            _modelLabel(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _PillIconButton(
                      settings: widget.settings,
                      icon: Icons.center_focus_strong_rounded,
                      tooltip: '重置视角',
                      onTap: () => _viewportKey.currentState?.resetCamera(),
                    ),
                  ],
                ),
              ),

            // 底部快捷条：可同时展示多张已点亮卡片
            Positioned(
              left: 24,
              right: 24,
              bottom: 18,
              child: _buildHomeCards(),
            ),
          ],
        ),
      ),
    );
  }
}

class _PillIconButton extends StatelessWidget {
  const _PillIconButton({
    required this.settings,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final LauncherSettingsController settings;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: settings.theme.surfaceCard.withValues(alpha: 0.62),
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ),
      ),
    );
  }
}

class _WifiStatusButton extends StatelessWidget {
  const _WifiStatusButton({
    required this.settings,
    required this.connected,
    required this.onTap,
  });

  final LauncherSettingsController settings;
  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);
    final accent = settings.theme.accent;
    return Tooltip(
      message: connected ? 'WiFi 已连接，打开系统设置' : 'WiFi 未连接，打开系统设置',
      child: Material(
        color: settings.theme.surfaceCard.withValues(alpha: 0.68),
        borderRadius: radius,
        child: InkWell(
          key: const ValueKey('home-wifi-status'),
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Icon(
              connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
              size: 18,
              color: connected ? accent : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({
    super.key,
    required this.settings,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconPath,
    this.accentHighlight = false,
  });

  final LauncherSettingsController settings;
  final IconData icon;
  final String? iconPath;
  final String label;
  final VoidCallback onTap;
  final bool accentHighlight;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);
    final accent = settings.theme.accent;
    final path = iconPath;
    final hasIconFile = path != null && path.isNotEmpty && File(path).existsSync();
    return Material(
      color: accentHighlight
          ? accent.withValues(alpha: 0.28)
          : settings.theme.surfaceCard.withValues(alpha: 0.68),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 168),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: accentHighlight
                  ? accent.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasIconFile)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.file(
                    File(path),
                    width: 16,
                    height: 16,
                    cacheWidth: 48,
                    cacheHeight: 48,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Icon(icon, size: 16, color: accentHighlight ? Colors.white : accent),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
