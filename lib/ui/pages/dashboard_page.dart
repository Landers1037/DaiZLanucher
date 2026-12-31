import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/music/builtin_media_state.dart';
import 'package:daiz_launcher/music/builtin_music_nav.dart';
import 'package:daiz_launcher/music/music_cover.dart';
import 'package:daiz_launcher/services/builtin_music_player.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/clock_wallpaper.dart';
import 'package:daiz_launcher/ui/widgets/home_vehicle_card.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/vinyl_turntable_cover.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.settings,
    this.isVisible = true,
    required this.weather,
    required this.weatherLoading,
    required this.onRefreshWeather,
    required this.onOpenWeatherSettings,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final WeatherSnapshot? weather;
  final bool weatherLoading;
  final VoidCallback onRefreshWeather;
  final VoidCallback onOpenWeatherSettings;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver {
  final MediaBridge _mediaBridge = MediaBridge();
  final SystemBridge _systemBridge = SystemBridge();
  late final Stream<List<double>> _spectrumStream = _mediaBridge.spectrumStream;
  StreamSubscription<MediaPlaybackState>? _mediaSub;
  MediaPlaybackState _media = MediaPlaybackState.empty();

  Timer? _clockTimer;
  Timer? _permissionRefreshTimer;
  Timer? _deferredRefreshTimer;
  Timer? _commandRefreshTimer1;
  Timer? _commandRefreshTimer2;
  DateTime _now = DateTime.now();
  int _displayPositionMs = 0;
  int _syncTickCounter = 0;
  bool _waitingPermissionReturn = false;
  String _lastSyncedArtworkConfig = '';
  String _lastTrackKey = '';
  bool? _optimisticIsPlaying;
  DateTime? _optimisticUntil;
  bool _spectrumCaptureActive = false;
  int _spectrumCaptureEpoch = 0;
  String _builtinCoverUrl = '';
  Uint8List? _builtinCoverBytes;

  bool get _useBuiltinMusic => widget.settings.useBuiltinMusic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_onSettingsChanged);
    BuiltinMusicPlayer.instance.addListener(_onBuiltinPlayerChanged);
    _initMedia();
    _syncClockTimer();
    _syncSpectrumCapture();
  }

  bool get _effectiveIsPlaying {
    final until = _optimisticUntil;
    if (_optimisticIsPlaying != null && until != null && DateTime.now().isBefore(until)) {
      return _optimisticIsPlaying!;
    }
    return _media.isPlaying;
  }

  String _trackKeyOf(MediaPlaybackState state) =>
      '${state.packageName}|${state.title}|${state.artist}';

  int _sanitizedPositionForState(MediaPlaybackState state) {
    final pos = state.positionMs;
    if (pos < 0) return 0;
    if (state.durationMs > 0) {
      if (pos > state.durationMs + 5000) return 0;
      return pos.clamp(0, state.durationMs);
    }
    if (pos > 60 * 60 * 1000) return 0;
    return pos;
  }

  void _applyMediaState(MediaPlaybackState next) {
    final nextTrackKey = _trackKeyOf(next);
    final trackChanged = nextTrackKey != _lastTrackKey;
    _lastTrackKey = nextTrackKey;
    _displayPositionMs = _sanitizedPositionForState(next);

    if (_optimisticIsPlaying != null) {
      final until = _optimisticUntil;
      final expired = until == null || !DateTime.now().isBefore(until);
      if (next.isPlaying == _optimisticIsPlaying || expired || trackChanged) {
        _optimisticIsPlaying = null;
        _optimisticUntil = null;
      }
    }
    _media = next;
    _syncSpectrumCapture();
  }

  void _syncClockTimer() {
    if (widget.isVisible) {
      if (_clockTimer != null) return;
      _syncTickCounter = 0;
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !widget.isVisible) return;
        final isPlaying = _effectiveIsPlaying;
        setState(() {
          _now = DateTime.now();
          if (isPlaying) {
            if (_media.durationMs > 0) {
              _displayPositionMs = (_displayPositionMs + 1000).clamp(0, _media.durationMs);
            } else if (_displayPositionMs > 0) {
              _displayPositionMs = (_displayPositionMs + 1000).clamp(0, 60 * 60 * 1000);
            }
          }
        });
        _syncTickCounter = (_syncTickCounter + 1) % 3;
        if (_syncTickCounter == 0) {
          _refreshMediaState();
        }
      });
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
      _syncTickCounter = 0;
    }
  }

  void _onSettingsChanged() {
    _syncArtworkConfigIfNeeded();
    _syncSpectrumCapture();
    if (_useBuiltinMusic) {
      unawaited(BuiltinMusicPlayer.instance.ensureReady(widget.settings));
      _applyBuiltinSnapshot();
    } else {
      unawaited(_refreshMediaState());
    }
    if (mounted && widget.isVisible) setState(() {});
  }

  void _onBuiltinPlayerChanged() {
    if (!_useBuiltinMusic || !mounted) return;
    if (!widget.isVisible) {
      _applyBuiltinSnapshot();
      return;
    }
    setState(_applyBuiltinSnapshot);
  }

  void _applyBuiltinSnapshot() {
    final snapshot = BuiltinMusicPlayer.instance.snapshot;
    final coverUrl = snapshot.song?.coverUrl ?? '';
    if (coverUrl != _builtinCoverUrl) {
      _builtinCoverUrl = coverUrl;
      _builtinCoverBytes = null;
      unawaited(_loadBuiltinCover(coverUrl));
    }
    _applyMediaState(
      mediaStateFromBuiltinSnapshot(snapshot, artworkBytes: _builtinCoverBytes),
    );
  }

  Future<void> _loadBuiltinCover(String url) async {
    final bytes = await loadMusicCoverBytes(url);
    if (!mounted || url != _builtinCoverUrl) return;
    _builtinCoverBytes = bytes;
    if (!widget.isVisible) {
      _applyBuiltinSnapshot();
      return;
    }
    setState(_applyBuiltinSnapshot);
  }

  bool get _shouldCaptureSpectrum =>
      widget.isVisible &&
      widget.settings.musicPlayerStyle == MusicPlayerStyle.spectrum &&
      _effectiveIsPlaying;

  Future<void> _syncSpectrumCapture() async {
    final epoch = ++_spectrumCaptureEpoch;
    final shouldCapture = _shouldCaptureSpectrum;
    if (shouldCapture) {
      final started = await _mediaBridge.acquireSpectrumCapture(this);
      if (!mounted || epoch != _spectrumCaptureEpoch) {
        await _mediaBridge.releaseSpectrumCapture(this);
        return;
      }
      _spectrumCaptureActive = started;
      if (!started) {
        await _mediaBridge.releaseSpectrumCapture(this);
      }
    } else {
      _spectrumCaptureActive = false;
      await _mediaBridge.releaseSpectrumCapture(this);
    }
  }

  Future<void> _syncArtworkConfigIfNeeded() async {
    final source = widget.settings.artworkFetchSource.key;
    final keys = widget.settings.customArtworkExtraKeys;
    final sig = '$source|${keys.join(",")}';
    if (sig == _lastSyncedArtworkConfig) return;
    _lastSyncedArtworkConfig = sig;
    await _mediaBridge.setArtworkFetchConfig(
      source: source,
      customExtraKeys: keys,
    );
  }

  Future<void> _initMedia() async {
    await _syncArtworkConfigIfNeeded();
    if (widget.isVisible) {
      await _refreshMediaState();
    }
    _mediaSub = _mediaBridge.stream.listen((state) {
      if (!mounted || _useBuiltinMusic) return;
      if (!widget.isVisible) {
        _applyMediaState(state);
        return;
      }
      setState(() {
        _applyMediaState(state);
      });
    });
  }

  Future<void> _refreshMediaState() async {
    if (_useBuiltinMusic) {
      if (!mounted) return;
      if (!widget.isVisible) {
        _applyBuiltinSnapshot();
        return;
      }
      setState(_applyBuiltinSnapshot);
      return;
    }
    final latest = await _mediaBridge.getMediaState();
    if (!mounted) return;
    if (!widget.isVisible) {
      _applyMediaState(latest);
      return;
    }
    setState(() {
      _applyMediaState(latest);
    });
  }

  void _scheduleCommandFollowUpRefresh({
    Duration firstDelay = const Duration(milliseconds: 450),
    Duration secondDelay = const Duration(milliseconds: 1150),
  }) {
    _commandRefreshTimer1?.cancel();
    _commandRefreshTimer2?.cancel();
    _commandRefreshTimer1 = Timer(firstDelay, () {
      if (mounted && widget.isVisible) {
        _refreshMediaState();
      }
    });
    _commandRefreshTimer2 = Timer(secondDelay, () {
      if (mounted && widget.isVisible) {
        _refreshMediaState();
      }
    });
  }

  Future<void> _handlePlayPauseTap() async {
    if (_useBuiltinMusic) {
      await BuiltinMusicPlayer.instance.playPause();
      return;
    }
    final targetPlaying = !_effectiveIsPlaying;
    setState(() {
      _optimisticIsPlaying = targetPlaying;
      _optimisticUntil = DateTime.now().add(const Duration(milliseconds: 1100));
    });
    _syncSpectrumCapture();
    _scheduleCommandFollowUpRefresh(
      firstDelay: const Duration(milliseconds: 480),
      secondDelay: const Duration(milliseconds: 1150),
    );
    final sent = await _mediaBridge.playPause();
    if (!sent && mounted) {
      setState(() {
        _optimisticIsPlaying = null;
        _optimisticUntil = null;
      });
      _refreshMediaState();
    }
  }

  Future<void> _handleSkipTap({required bool next}) async {
    if (_useBuiltinMusic) {
      if (next) {
        await BuiltinMusicPlayer.instance.playNext();
      } else {
        await BuiltinMusicPlayer.instance.playPrevious();
      }
      return;
    }
    _scheduleCommandFollowUpRefresh(
      firstDelay: const Duration(milliseconds: 400),
      secondDelay: const Duration(milliseconds: 1000),
    );
    if (next) {
      await _mediaBridge.next();
    } else {
      await _mediaBridge.previous();
    }
  }

  void _scheduleDeferredMediaRefresh() {
    _deferredRefreshTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isVisible) return;
      _deferredRefreshTimer?.cancel();
      _deferredRefreshTimer = Timer(const Duration(milliseconds: 280), () {
        if (!mounted || !widget.isVisible) return;
        _refreshMediaState();
      });
    });
  }

  @override
  void didUpdateWidget(covariant DashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _syncClockTimer();
      if (widget.isVisible) {
        setState(() {
          _now = DateTime.now();
        });
        _scheduleDeferredMediaRefresh();
        _syncSpectrumCapture();
      } else {
        _deferredRefreshTimer?.cancel();
        _deferredRefreshTimer = null;
        _syncSpectrumCapture();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _mediaBridge.releaseSpectrumCapture(this);
      _spectrumCaptureActive = false;
    } else if (state == AppLifecycleState.resumed && widget.isVisible) {
      _now = DateTime.now();
      _refreshMediaState();
      _syncSpectrumCapture();
      if (_waitingPermissionReturn) {
        _waitingPermissionReturn = false;
        _permissionRefreshTimer?.cancel();
        _permissionRefreshTimer = Timer(const Duration(milliseconds: 600), () {
          if (mounted && widget.isVisible) {
            _refreshMediaState();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    BuiltinMusicPlayer.instance.removeListener(_onBuiltinPlayerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _permissionRefreshTimer?.cancel();
    _deferredRefreshTimer?.cancel();
    _commandRefreshTimer1?.cancel();
    _commandRefreshTimer2?.cancel();
    _clockTimer?.cancel();
    _mediaSub?.cancel();
    if (_spectrumCaptureActive) {
      _mediaBridge.releaseSpectrumCapture(this);
    }
    super.dispose();
  }

  Future<void> _pickClockWallpaper() async {
    final path = await _systemBridge.pickWallpaper('clock');
    if (path == null || !mounted) return;
    await widget.settings.setClockWallpaperPath(path);
    if (!mounted) return;
    showLauncherSnackBar(context,
      const SnackBar(content: Text('已更新左侧时钟壁纸')),
    );
  }

  Future<void> _openClockWallpaperPicker() async {
    await showClockWallpaperPickerDialog(
      context: context,
      settings: widget.settings,
      onPickLocalImage: _pickClockWallpaper,
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = widget.settings.theme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            preset.surfaceBase,
            preset.surfaceBase.withValues(alpha: 0.92),
          ],
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 620;
          if (isNarrow) {
            return Column(
              children: [
                Expanded(child: _buildLeftClockAndWeather()),
                const SizedBox(height: 12),
                Expanded(child: _buildRightMusicPlayer()),
              ],
            );
          }
          return Row(
            children: [
              Expanded(flex: 5, child: _buildLeftClockAndWeather()),
              const SizedBox(width: 14),
              Expanded(flex: 6, child: _buildRightMusicPlayer()),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLeftClockAndWeather() {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    final hour = settings.use24Hour
        ? _now.hour
        : (_now.hour % 12 == 0 ? 12 : _now.hour % 12);
    final amPm = settings.use24Hour ? '' : (_now.hour >= 12 ? ' PM' : ' AM');
    const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

    return ClockWallpaperCard(
      settings: settings,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部日期和制式标识
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_now.year}/${_now.month.toString().padLeft(2, '0')}/${_now.day.toString().padLeft(2, '0')} · ${weekdays[_now.weekday - 1]}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: settings.clockDateFontSize,
                        fontWeight: settings.clockFontWeightValue,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                settings.use24Hour ? '24H' : '12H',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: (settings.clockDateFontSize - 1).clamp(10.0, 16.0),
                  fontWeight: settings.clockFontWeightValue,
                ),
              ),
              IconButton(
                tooltip: '配置时钟壁纸',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: _openClockWallpaperPicker,
                icon: Icon(
                  Icons.wallpaper_rounded,
                  size: 18,
                  color: Colors.white.withValues(alpha: 0.86),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 大号时钟
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
                  key: const ValueKey('dashboard-clock-time'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: settings.clockFontSize,
                    fontWeight: settings.clockFontWeightValue,
                    letterSpacing: 2,
                    height: 1.0,
                    shadows: const [Shadow(color: Colors.black54, blurRadius: 10)],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _now.second.toString().padLeft(2, '0') + amPm,
                  key: const ValueKey('dashboard-clock-seconds'),
                  style: TextStyle(
                    color: accent.withValues(alpha: 0.9),
                    fontSize: settings.clockSecondsFontSize,
                    fontWeight: settings.clockFontWeightValue,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          Divider(color: Colors.white.withValues(alpha: 0.22), height: 1),
          const SizedBox(height: 14),

          // 天气卡片与底部车辆信息卡片区域
          Expanded(
            child: LayoutBuilder(
              builder: (context, innerConstraints) {
                final weatherWidget = settings.showWeather
                    ? _buildWeatherSection(settings, accent)
                    : _buildWeatherHiddenHint(accent);

                if (!settings.dashboardClockShowVehicleInfo) {
                  return weatherWidget;
                }

                final vehicleCard = HomeVehicleCard(
                  settings: settings,
                  isVisible: widget.isVisible,
                  keyPrefix: 'dashboard-vehicle',
                  isItemVisible: settings.isDashboardVehicleItemVisible,
                  fillWidth: true,
                  surfaceAlpha: 0.66,
                );

                if (innerConstraints.maxHeight < 175) {
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        weatherWidget,
                        const SizedBox(height: 10),
                        vehicleCard,
                      ],
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: weatherWidget,
                      ),
                    ),
                    const SizedBox(height: 10),
                    vehicleCard,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherHiddenHint(Color accent) {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.white.withValues(alpha: 0.4), size: 22),
          const SizedBox(width: 10),
          Text(
            '天气显示已关闭',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 14,
              shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: widget.onOpenWeatherSettings,
            child: Text('去开启', style: TextStyle(color: accent)),
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherSection(LauncherSettingsController settings, Color accent) {
    final w = widget.weather;
    final unit = settings.useFahrenheit ? '°F' : '°C';

    if (w == null) {
      return Row(
        children: [
          Icon(Icons.cloud_sync_rounded, color: accent, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.weatherLoading
                  ? '正在获取 ${settings.weatherCity} 实时天气...'
                  : '${settings.weatherCity} 暂无天气缓存，点击右侧刷新',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: 14,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
              ),
            ),
          ),
          IconButton(
            onPressed: widget.onRefreshWeather,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      );
    }

    final temp = w.displayTemp(settings.useFahrenheit).round();
    final apparent = w.displayApparentTemp(settings.useFahrenheit).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Icon(w.conditionIcon, color: accent, size: 38),
            const SizedBox(width: 12),
            Text(
              '$temp$unit',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 38,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    w.conditionText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                    ),
                  ),
                  if (settings.weatherFormat != WeatherDisplayFormat.compact)
                    Text(
                      '${w.cityName}${w.isCached ? " (缓存)" : ""}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 13,
                        shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '刷新天气',
              onPressed: widget.weatherLoading ? null : widget.onRefreshWeather,
              icon: widget.weatherLoading
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                    )
                  : Icon(Icons.refresh_rounded, color: Colors.white.withValues(alpha: 0.78)),
            ),
          ],
        ),
        if (settings.weatherFormat == WeatherDisplayFormat.detailed) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _WeatherMetaChip(icon: Icons.thermostat_rounded, label: '体感 $apparent$unit'),
              _WeatherMetaChip(icon: Icons.water_drop_outlined, label: '湿度 ${w.humidityPercent}%'),
              _WeatherMetaChip(
                icon: Icons.air_rounded,
                label: '风速 ${w.windSpeedKmh.toStringAsFixed(0)} km/h',
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRightMusicPlayer() {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    final radius = (settings.cornerRadius - 4).clamp(6.0, 24.0);
    final isPlaying = _effectiveIsPlaying;
    final hasDuration = _media.durationMs > 0;

    final progress = hasDuration
        ? (_displayPositionMs / _media.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final positionLabel = hasDuration
        ? _formatDuration(_displayPositionMs.clamp(0, _media.durationMs))
        : (_displayPositionMs > 0 ? _formatDuration(_displayPositionMs) : '--:--');
    final durationLabel = hasDuration ? _formatDuration(_media.durationMs) : '--:--';
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    final hasArtwork = !forceDefault && _media.artworkBytes != null;
    final usingVinylImmersiveArtwork = settings.musicPlayerStyle == MusicPlayerStyle.vinyl &&
        hasArtwork &&
        settings.vinylArtworkStyle == VinylArtworkDisplayStyle.immersive;
    final usingSpectrumImmersiveArtwork =
        settings.musicPlayerStyle == MusicPlayerStyle.spectrum &&
            hasArtwork &&
            settings.spectrumArtworkStyle == SpectrumArtworkDisplayStyle.immersive;
    final usingSpectrumFullscreenArtwork =
        settings.musicPlayerStyle == MusicPlayerStyle.spectrum &&
            hasArtwork &&
            settings.spectrumArtworkStyle == SpectrumArtworkDisplayStyle.fullscreen;
    final usingImmersiveArtwork =
        usingVinylImmersiveArtwork || usingSpectrumImmersiveArtwork;
    final spectrumHeight = MediaQuery.sizeOf(context).height < 480
        ? 28.0
        : (_media.hasPermission ? 42.0 : 32.0);

    Widget buildPlayerBody({required bool compact}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部播放器来源栏
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: ((_useBuiltinMusic || _media.isKuwo) ? accent : Colors.white).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 16,
                      color: (_useBuiltinMusic || _media.isKuwo) ? accent : Colors.white70,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _useBuiltinMusic
                          ? (_media.hasActiveMedia ? '内置音乐' : '内置音乐 · 待机')
                          : (_media.hasActiveMedia
                              ? (_media.isKuwo
                                  ? '酷我音乐'
                                  : (_media.appName.isNotEmpty ? _media.appName : '媒体播放'))
                              : '媒体播放 · 待机'),
                      style: TextStyle(
                        color: (_useBuiltinMusic || _media.isKuwo) ? accent : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                onPressed: () {
                  if (_useBuiltinMusic) {
                    BuiltinMusicNav.open();
                  } else {
                    _mediaBridge.openPlayer();
                  }
                },
                icon: Icon(Icons.open_in_new_rounded, size: 16, color: accent),
                label: Text(
                  _useBuiltinMusic ? '打开音乐' : '打开酷我',
                  style: TextStyle(color: accent, fontSize: 13),
                ),
              ),
            ],
          ),

          if (!_useBuiltinMusic && !_media.hasPermission) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_outlined, color: Colors.amber, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '需开启“通知使用权”以读取实时播放曲目',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    ),
                    onPressed: () async {
                      _waitingPermissionReturn = true;
                      await _mediaBridge.openNotificationPermission();
                    },
                    child: const Text('去授权', style: TextStyle(color: Colors.amber, fontSize: 12.5)),
                  ),
                ],
              ),
            ),
          ],

          // 封面 + 曲目信息
          Expanded(
            child: settings.musicPlayerStyle == MusicPlayerStyle.spectrum
                ? _buildSpectrumCenterSection(settings, accent, radius)
                : _buildMediaCenterSection(settings, accent, radius),
          ),

          if (settings.musicPlayerStyle == MusicPlayerStyle.spectrum &&
              !usingSpectrumFullscreenArtwork) ...[
            if (usingSpectrumImmersiveArtwork)
              _buildBlurredSpectrumOverlay(
                settings: settings,
                isPlaying: isPlaying,
                radius: radius,
                height: spectrumHeight,
              )
            else
              MusicSpectrumBar(
                isPlaying: isPlaying,
                isVisible: widget.isVisible,
                colorMode: settings.spectrumColorMode,
                primaryColor: settings.spectrumPrimaryColor,
                secondaryColor: settings.spectrumSecondaryColor,
                performanceTier: settings.performanceTier,
                spectrumStream: _spectrumStream,
                height: spectrumHeight,
              ),
            const SizedBox(height: 8),
          ],

          // 进度条与时间
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: Colors.white.withValues(alpha: 0.12),
            valueColor: AlwaysStoppedAnimation<Color>(accent),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                positionLabel,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
              ),
              Text(
                durationLabel,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 10),

          // 底部控制按钮
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _MediaControlButton(
                icon: Icons.skip_previous_rounded,
                size: 32,
                radius: radius,
                onTap: () => _handleSkipTap(next: false),
              ),
              _buildPlayPauseButton(
                accent: accent,
                radius: radius,
                isPlaying: isPlaying,
                immersive: usingImmersiveArtwork,
              ),
              _MediaControlButton(
                icon: Icons.skip_next_rounded,
                size: 32,
                radius: radius,
                onTap: () => _handleSkipTap(next: true),
              ),
            ],
          ),
        ],
      );
    }

    if (!usingImmersiveArtwork) {
      return CarSurfaceCard(
        settings: settings,
        padding: const EdgeInsets.all(18),
        child: buildPlayerBody(compact: false),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 360;
        final cardRadius = BorderRadius.circular(settings.cornerRadius);
        return Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: cardRadius,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                _media.artworkBytes!,
                key: const ValueKey('immersive-artwork-backdrop'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                gaplessPlayback: true,
                width: double.infinity,
                height: double.infinity,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xA6000000),
                      Color(0x59000000),
                      Color(0xB3000000),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(compact ? 12 : 18),
                child: buildPlayerBody(compact: compact),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPlayPauseButton({
    required Color accent,
    required double radius,
    required bool isPlaying,
    required bool immersive,
  }) {
    final borderRadius = BorderRadius.circular(radius + 6);
    final button = InkWell(
      key: const ValueKey('dashboard-play-pause-button'),
      onTap: _handlePlayPauseTap,
      borderRadius: borderRadius,
      child: SizedBox(
        width: 64,
        height: 48,
        child: Icon(
          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 34,
          color: Colors.black87,
        ),
      ),
    );

    if (!immersive) {
      return Material(
        color: accent,
        borderRadius: borderRadius,
        child: button,
      );
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Material(
          color: accent.withValues(alpha: 0.46),
          child: button,
        ),
      ),
    );
  }

  Widget _buildSpectrumCenterSection(
    LauncherSettingsController settings,
    Color accent,
    double radius,
  ) {
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    final hasArtwork = !forceDefault && _media.artworkBytes != null;
    final style = settings.spectrumArtworkStyle;
    final usingImmersiveArtwork =
        hasArtwork && style == SpectrumArtworkDisplayStyle.immersive;
    final usingFullscreenArtwork =
        hasArtwork && style == SpectrumArtworkDisplayStyle.fullscreen;
    final showSideCover = style != SpectrumArtworkDisplayStyle.none;
    final spectrumHeight = MediaQuery.sizeOf(context).height < 480
        ? 28.0
        : (_media.hasPermission ? 42.0 : 32.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (usingImmersiveArtwork) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              _buildTrackInfoColumn(accent),
              const SizedBox(height: 6),
            ],
          );
        }

        if (usingFullscreenArtwork) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: constraints.maxHeight < 180 ? 4 : 8),
              Expanded(
                child: Container(
                  key: const ValueKey('spectrum-fullscreen-artwork-container'),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        _media.artworkBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: _buildBlurredSpectrumOverlay(
                          settings: settings,
                          isPlaying: _effectiveIsPlaying,
                          radius: radius,
                          height: spectrumHeight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildTrackInfoColumn(accent),
              const SizedBox(height: 6),
            ],
          );
        }

        final showCompactRowThumb =
            showSideCover && constraints.maxHeight >= 56 && constraints.maxWidth >= 180;
        final compactThumbSize = showCompactRowThumb
            ? (constraints.maxHeight - 8).clamp(44.0, 84.0).clamp(44.0, constraints.maxWidth * 0.28)
            : 0.0;

        return Center(
          child: Row(
            children: [
              if (showCompactRowThumb) ...[
                Container(
                  key: const ValueKey('spectrum-artwork-thumb'),
                  width: compactThumbSize,
                  height: compactThumbSize,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _buildSpectrumArtworkContent(settings, accent, radius),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: _buildTrackInfoColumn(accent),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSpectrumArtworkContent(
    LauncherSettingsController settings,
    Color accent,
    double radius,
  ) {
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    if (!forceDefault && _media.artworkBytes != null) {
      return Image.memory(
        _media.artworkBytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    if (settings.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable) {
      return VinylTurntableCover(
        accent: accent,
        isPlaying: _effectiveIsPlaying,
        isVisible: widget.isVisible,
        cornerRadius: radius,
        discColor: settings.turntableDiscColor,
        baseColor: settings.turntableBaseColor,
      );
    }
    return Icon(
      Icons.album_rounded,
      key: const ValueKey('classic-artwork-icon'),
      size: _media.hasPermission ? 46 : 38,
      color: accent.withValues(alpha: 0.75),
    );
  }

  Widget _buildBlurredSpectrumOverlay({
    required LauncherSettingsController settings,
    required bool isPlaying,
    required double radius,
    required double height,
  }) {
    return ClipRRect(
      key: const ValueKey('spectrum-blur-overlay'),
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          color: Colors.black.withValues(alpha: 0.32),
          child: MusicSpectrumBar(
            isPlaying: isPlaying,
            isVisible: widget.isVisible,
            colorMode: settings.spectrumColorMode,
            primaryColor: settings.spectrumPrimaryColor,
            secondaryColor: settings.spectrumSecondaryColor,
            performanceTier: settings.performanceTier,
            spectrumStream: _spectrumStream,
            height: height,
          ),
        ),
      ),
    );
  }

  Widget _buildMediaCenterSection(
    LauncherSettingsController settings,
    Color accent,
    double radius,
  ) {
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    final hasArtwork = !forceDefault && _media.artworkBytes != null;
    final usingDefaultArtwork = !hasArtwork;
    final usingTurntable =
        (usingDefaultArtwork &&
            settings.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable) ||
        (hasArtwork && settings.vinylArtworkStyle == VinylArtworkDisplayStyle.vinylDisc);
    final usingFullscreenArtwork =
        hasArtwork && settings.vinylArtworkStyle == VinylArtworkDisplayStyle.fullscreen;
    final usingImmersiveArtwork =
        hasArtwork && settings.vinylArtworkStyle == VinylArtworkDisplayStyle.immersive;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (usingImmersiveArtwork) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              _buildTrackInfoColumn(accent),
              const SizedBox(height: 6),
            ],
          );
        }

        if (usingFullscreenArtwork && constraints.maxHeight >= 185) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Container(
                      key: const ValueKey('fullscreen-artwork-container'),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _buildArtworkContent(settings, accent, radius),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildTrackInfoColumn(accent),
              const SizedBox(height: 6),
            ],
          );
        }

        if (usingTurntable &&
            settings.turntableCoverSize == TurntableCoverSize.large &&
            constraints.maxHeight >= 185) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth,
                      maxHeight: constraints.maxWidth,
                    ),
                    child: Container(
                      key: const ValueKey('turntable-large-container'),
                      width: constraints.maxWidth,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _buildArtworkContent(settings, accent, radius),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildTrackInfoColumn(accent),
              const SizedBox(height: 6),
            ],
          );
        }

        final preferredSize = usingTurntable
            ? switch (settings.turntableCoverSize) {
                TurntableCoverSize.compact => _media.hasPermission ? 92.0 : 76.0,
                TurntableCoverSize.medium => _media.hasPermission ? 132.0 : 108.0,
                TurntableCoverSize.large => _media.hasPermission ? 116.0 : 92.0,
              }
            : (usingFullscreenArtwork
                ? (_media.hasPermission ? 116.0 : 92.0)
                : (_media.hasPermission ? 92.0 : 76.0));
        final coverSize = preferredSize
            .clamp(56.0, (constraints.maxHeight - 8).clamp(56.0, 160.0))
            .clamp(56.0, (constraints.maxWidth * 0.44).clamp(56.0, 160.0));

        return Center(
          child: Row(
            children: [
              Container(
                key: const ValueKey('turntable-side-container'),
                width: coverSize,
                height: coverSize,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                clipBehavior: Clip.antiAlias,
                child: _buildArtworkContent(settings, accent, radius),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildTrackInfoColumn(accent),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTrackInfoColumn(Color accent) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _media.title.isNotEmpty
              ? _media.title
              : (_effectiveIsPlaying ? '正在播放' : '等待音乐播放'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _media.artist.isNotEmpty
              ? (_media.album.isNotEmpty
                  ? '${_media.artist} · ${_media.album}'
                  : _media.artist)
              : (_media.album.isNotEmpty
                  ? _media.album
                  : '播放音乐后将自动同步歌名与封面'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.7),
            fontSize: 13.5,
          ),
        ),
        if (_media.lyricHint.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            _media.lyricHint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent.withValues(alpha: 0.92),
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildArtworkContent(
    LauncherSettingsController settings,
    Color accent,
    double radius,
  ) {
    final forceDefault = settings.artworkFetchSource == MediaArtworkSource.defaultOnly;
    if (!forceDefault && _media.artworkBytes != null) {
      if (settings.vinylArtworkStyle == VinylArtworkDisplayStyle.vinylDisc) {
        return VinylTurntableCover(
          accent: accent,
          isPlaying: _effectiveIsPlaying,
          isVisible: widget.isVisible,
          cornerRadius: radius,
          discColor: settings.turntableDiscColor,
          baseColor: settings.turntableBaseColor,
          artworkBytes: _media.artworkBytes,
        );
      }
      return Image.memory(
        _media.artworkBytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    if (settings.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable) {
      return VinylTurntableCover(
        accent: accent,
        isPlaying: _effectiveIsPlaying,
        isVisible: widget.isVisible,
        cornerRadius: radius,
        discColor: settings.turntableDiscColor,
        baseColor: settings.turntableBaseColor,
      );
    }
    return Icon(
      Icons.album_rounded,
      key: const ValueKey('classic-artwork-icon'),
      size: _media.hasPermission ? 46 : 38,
      color: accent.withValues(alpha: 0.75),
    );
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return '00:00';
    final totalSec = ms ~/ 1000;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class _WeatherMetaChip extends StatelessWidget {
  const _WeatherMetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Colors.white70),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

class _MediaControlButton extends StatelessWidget {
  const _MediaControlButton({
    required this.icon,
    required this.size,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final double size;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: 60,
          height: 50,
          child: Icon(icon, size: size, color: Colors.white),
        ),
      ),
    );
  }
}
