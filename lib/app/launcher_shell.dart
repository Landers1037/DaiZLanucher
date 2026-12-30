import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/music/builtin_music_nav.dart';
import 'package:daiz_launcher/services/builtin_music_player.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/pages/app_library_page.dart';
import 'package:daiz_launcher/ui/pages/builtin_music_player_page.dart';
import 'package:daiz_launcher/ui/pages/dashboard_page.dart';
import 'package:daiz_launcher/ui/pages/home_3d_page.dart';
import 'package:daiz_launcher/ui/pages/settings_page.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/left_dock.dart';

class LauncherShell extends StatefulWidget {
  const LauncherShell({
    super.key,
    required this.settings,
    this.weatherService,
  });

  final LauncherSettingsController settings;
  final WeatherService? weatherService;

  @override
  State<LauncherShell> createState() => _LauncherShellState();
}

class _WeatherUiState {
  const _WeatherUiState({
    required this.weather,
    required this.loading,
  });

  final WeatherSnapshot? weather;
  final bool loading;
}

class _LauncherShellState extends State<LauncherShell> with WidgetsBindingObserver {
  late final WeatherService _weatherService = widget.weatherService ?? WeatherService();
  final SystemBridge _systemBridge = SystemBridge();
  final Car3dBridge _car3dBridge = Car3dBridge();
  final VehicleBridge _vehicleBridge = VehicleBridge();

  late LauncherTab _activeTab;
  late final ValueNotifier<LauncherTab> _activeTabNotifier;
  late final List<ValueNotifier<bool>> _tabVisibleNotifiers;
  final ValueNotifier<_WeatherUiState> _weatherNotifier = ValueNotifier(
    const _WeatherUiState(weather: null, loading: false),
  );
  late final List<Widget> _cachedTabPages;

  bool _appForeground = true;
  bool _leftForeground = false;
  Timer? _weatherTimer;
  MusicSource _lastMusicSource = MusicSource.kuwo;
  String _lastProxyKey = LxDownloadProxy.ghProxyOrg.key;
  final MediaBridge _mediaBridge = MediaBridge();
  bool? _lastCarInfoRefreshEnabled;
  int? _lastCarInfoRefreshIntervalMs;

  LauncherTab _tabForDefaultEntry([DefaultEntryPage? page]) {
    switch (page ?? widget.settings.defaultEntryPage) {
      case DefaultEntryPage.home:
        return LauncherTab.home;
      case DefaultEntryPage.dashboard:
        return LauncherTab.dashboard;
      case DefaultEntryPage.apps:
        return LauncherTab.apps;
    }
  }

  void _syncVisibilityNotifiers() {
    for (final tab in LauncherTab.values) {
      final visible = _appForeground && _activeTab == tab;
      if (_tabVisibleNotifiers[tab.index].value != visible) {
        _tabVisibleNotifiers[tab.index].value = visible;
      }
    }
  }

  void _selectTab(LauncherTab next) {
    if (_activeTab == next) return;
    _activeTab = next;
    _activeTabNotifier.value = next;
    _syncVisibilityNotifiers();
    _car3dBridge.setVisibility(next == LauncherTab.home && _appForeground);
    _syncCarInfoRefreshPolicy();
  }

  void _goToDefaultEntry() {
    final next = _tabForDefaultEntry();
    _activeTab = next;
    _activeTabNotifier.value = next;
    _syncVisibilityNotifiers();
    _car3dBridge.setVisibility(next == LauncherTab.home && _appForeground);
    _syncCarInfoRefreshPolicy();
  }

  void _syncCarInfoRefreshPolicy() {
    final onDesktop =
        _activeTab == LauncherTab.home || _activeTab == LauncherTab.dashboard;
    final enabled = _appForeground && onDesktop;
    final intervalMs = widget.settings.carInfoRefreshIntervalMs;
    if (_lastCarInfoRefreshEnabled == enabled &&
        _lastCarInfoRefreshIntervalMs == intervalMs) {
      return;
    }
    _lastCarInfoRefreshEnabled = enabled;
    _lastCarInfoRefreshIntervalMs = intervalMs;
    unawaited(
      _vehicleBridge.setCarInfoRefreshPolicy(
        enabled: enabled,
        intervalMs: intervalMs,
      ),
    );
  }

  void _onReturnedToLauncher() {
    if (!mounted) return;
    if (SystemBridge.consumeInternalReturn()) return;
    _leftForeground = false;
    _appForeground = true;
    _goToDefaultEntry();
  }

  @override
  void initState() {
    super.initState();
    _activeTab = _tabForDefaultEntry();
    _activeTabNotifier = ValueNotifier<LauncherTab>(_activeTab);
    _tabVisibleNotifiers = List<ValueNotifier<bool>>.generate(
      LauncherTab.values.length,
      (i) => ValueNotifier<bool>(i == _activeTab.index && _appForeground),
    );

    _cachedTabPages = [
      RepaintBoundary(
        child: _TabPageSlot(
          settings: widget.settings,
          visibleListenable: _tabVisibleNotifiers[LauncherTab.home.index],
          extraListenable: _weatherNotifier,
          builder: (context, isVisible) => Home3dPage(
            settings: widget.settings,
            isVisible: isVisible,
            weather: _weatherNotifier.value.weather,
            onGoDashboard: () => _selectTab(LauncherTab.dashboard),
            onGoSettings: () => _selectTab(LauncherTab.settings),
          ),
        ),
      ),
      RepaintBoundary(
        child: _TabPageSlot(
          settings: widget.settings,
          visibleListenable: _tabVisibleNotifiers[LauncherTab.dashboard.index],
          extraListenable: _weatherNotifier,
          builder: (context, isVisible) => DashboardPage(
            settings: widget.settings,
            isVisible: isVisible,
            weather: _weatherNotifier.value.weather,
            weatherLoading: _weatherNotifier.value.loading,
            onRefreshWeather: _refreshWeather,
            onOpenWeatherSettings: () => _selectTab(LauncherTab.settings),
          ),
        ),
      ),
      RepaintBoundary(
        child: _TabPageSlot(
          settings: widget.settings,
          visibleListenable: _tabVisibleNotifiers[LauncherTab.settings.index],
          builder: (context, isVisible) => SettingsPage(
            settings: widget.settings,
            isVisible: isVisible,
            weatherService: _weatherService,
            onCityChanged: _refreshWeather,
          ),
        ),
      ),
      RepaintBoundary(
        child: _TabPageSlot(
          settings: widget.settings,
          visibleListenable: _tabVisibleNotifiers[LauncherTab.apps.index],
          builder: (context, isVisible) => AppLibraryPage(
            settings: widget.settings,
            isVisible: isVisible,
          ),
        ),
      ),
    ];

    WidgetsBinding.instance.addObserver(this);
    _lastMusicSource = widget.settings.musicSource;
    _lastProxyKey = widget.settings.lxDownloadProxy.key;
    widget.settings.addListener(_onSettingsChanged);
    if (widget.settings.useBuiltinMusic) {
      unawaited(BuiltinMusicPlayer.instance.ensureReady(widget.settings));
    }
    BuiltinMusicNav.visible.addListener(_onBuiltinPlayerVisibility);
    SystemBridge.setLauncherReturnHandler(_onReturnedToLauncher);
    _restoreDiagHttpServerIfNeeded();
    _restoreDebugLogIfNeeded();
    _syncCarInfoRefreshPolicy();
    _initWeather();
    _weatherTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (widget.settings.showWeather && _appForeground) {
        _refreshWeather();
      }
    });
  }

  Future<void> _restoreDiagHttpServerIfNeeded() async {
    if (!widget.settings.diagHttpServerEnabled) return;
    await _vehicleBridge.startDiagHttpServer();
  }

  Future<void> _restoreDebugLogIfNeeded() async {
    await _systemBridge.setDebugLogEnabled(widget.settings.debugLogEnabled);
  }

  Future<void> _initWeather() async {
    final cached = await _weatherService.loadCachedWeather();
    if (mounted && cached != null) {
      _weatherNotifier.value = _WeatherUiState(
        weather: cached,
        loading: _weatherNotifier.value.loading,
      );
    }
    if (widget.settings.showWeather) {
      await _refreshWeather();
    }
  }

  Future<void> _refreshWeather() async {
    if (_weatherNotifier.value.loading) return;
    _weatherNotifier.value = _WeatherUiState(
      weather: _weatherNotifier.value.weather,
      loading: true,
    );
    final fresh = await _weatherService.fetchWeather(
      cityName: widget.settings.weatherCity,
      lat: widget.settings.weatherLat,
      lon: widget.settings.weatherLon,
    );
    if (!mounted) return;
    _weatherNotifier.value = _WeatherUiState(
      weather: fresh ?? _weatherNotifier.value.weather,
      loading: false,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appForeground = false;
      _leftForeground = true;
      _syncVisibilityNotifiers();
      _syncCarInfoRefreshPolicy();
      _car3dBridge.onBackgrounded();
      if (widget.settings.performanceTier == PerformanceTier.low) {
        PaintingBinding.instance.imageCache.clear();
      }
    } else if (state == AppLifecycleState.resumed) {
      _appForeground = true;
      if (_leftForeground) {
        _leftForeground = false;
        if (!SystemBridge.consumeInternalReturn()) {
          _goToDefaultEntry();
          return;
        }
      }
      _syncVisibilityNotifiers();
      _car3dBridge.setVisibility(_activeTab == LauncherTab.home);
      _syncCarInfoRefreshPolicy();
    }
  }

  void _onBuiltinPlayerVisibility() {
    if (mounted) setState(() {});
  }

  void _onSettingsChanged() {
    final next = widget.settings.musicSource;
    if (next != _lastMusicSource) {
      final previous = _lastMusicSource;
      _lastMusicSource = next;
      if (next == MusicSource.builtin) {
        unawaited(_pauseKuwoIfPlaying());
        unawaited(BuiltinMusicPlayer.instance.ensureReady(widget.settings));
      } else if (previous == MusicSource.builtin) {
        BuiltinMusicNav.close();
        unawaited(BuiltinMusicPlayer.instance.pause());
      }
    }
    final proxyKey = widget.settings.lxDownloadProxy.key;
    if (proxyKey != _lastProxyKey) {
      _lastProxyKey = proxyKey;
      if (widget.settings.useBuiltinMusic) {
        unawaited(BuiltinMusicPlayer.instance.reloadSource(widget.settings));
      }
    }
    _syncCarInfoRefreshPolicy();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    unawaited(
      _vehicleBridge.setCarInfoRefreshPolicy(
        enabled: false,
        intervalMs: widget.settings.carInfoRefreshIntervalMs,
      ),
    );
    BuiltinMusicNav.visible.removeListener(_onBuiltinPlayerVisibility);
    SystemBridge.setLauncherReturnHandler(null);
    _weatherTimer?.cancel();
    _activeTabNotifier.dispose();
    for (final notifier in _tabVisibleNotifiers) {
      notifier.dispose();
    }
    _weatherNotifier.dispose();
    super.dispose();
  }

  Future<void> _openSystemSettings() async {
    final ok = await _systemBridge.openSystemSettings();
    if (!ok && mounted) {
      showLauncherSnackBar(context,
        const SnackBar(content: Text('无法打开系统设置')),
      );
    }
  }

  Future<void> _pauseKuwoIfPlaying() async {
    final state = await _mediaBridge.getMediaState();
    if (state.isPlaying) {
      await _mediaBridge.playPause();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (BuiltinMusicNav.visible.value) {
          BuiltinMusicNav.close();
          return;
        }
        final defaultTab = _tabForDefaultEntry();
        if (!didPop && _activeTab != defaultTab) {
          _selectTab(defaultTab);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            SafeArea(
              child: Row(
                children: [
                  ListenableBuilder(
                    listenable: Listenable.merge([widget.settings, _activeTabNotifier]),
                    builder: (context, _) => LeftDock(
                      settings: widget.settings,
                      activeTab: _activeTabNotifier.value,
                      onSelectTab: _selectTab,
                      onOpenSystemSettings: _openSystemSettings,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
                      child: ValueListenableBuilder<LauncherTab>(
                        valueListenable: _activeTabNotifier,
                        builder: (context, activeTab, _) => IndexedStack(
                          index: activeTab.index,
                          children: _cachedTabPages,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (BuiltinMusicNav.visible.value)
              Positioned.fill(
                child: BuiltinMusicPlayerPage(settings: widget.settings),
              ),
          ],
        ),
      ),
    );
  }
}

/// 仅在自身可见性变化，或当前可见且设置/天气变更时重建对应页面；
/// 页面隐藏期间的设置与天气变化将在下次切回时同步。
class _TabPageSlot extends StatefulWidget {
  const _TabPageSlot({
    required this.settings,
    required this.visibleListenable,
    required this.builder,
    this.extraListenable,
  });

  final LauncherSettingsController settings;
  final ValueListenable<bool> visibleListenable;
  final ValueListenable<Object?>? extraListenable;
  final Widget Function(BuildContext context, bool isVisible) builder;

  @override
  State<_TabPageSlot> createState() => _TabPageSlotState();
}

class _TabPageSlotState extends State<_TabPageSlot> {
  Widget? _cachedChild;
  bool _dirty = true;

  @override
  void initState() {
    super.initState();
    widget.visibleListenable.addListener(_onVisibilityChanged);
    widget.settings.addListener(_onDependencyChanged);
    widget.extraListenable?.addListener(_onDependencyChanged);
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    setState(() {
      _dirty = true;
    });
  }

  void _onDependencyChanged() {
    if (!mounted) return;
    if (!widget.visibleListenable.value) {
      _dirty = true;
      return;
    }
    setState(() {
      _dirty = true;
    });
  }

  @override
  void dispose() {
    widget.visibleListenable.removeListener(_onVisibilityChanged);
    widget.settings.removeListener(_onDependencyChanged);
    widget.extraListenable?.removeListener(_onDependencyChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dirty || _cachedChild == null) {
      _cachedChild = widget.builder(context, widget.visibleListenable.value);
      _dirty = false;
    }
    return _cachedChild!;
  }
}
