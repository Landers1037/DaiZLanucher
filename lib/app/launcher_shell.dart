import 'dart:async';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/pages/app_library_page.dart';
import 'package:daiz_launcher/ui/pages/dashboard_page.dart';
import 'package:daiz_launcher/ui/pages/home_3d_page.dart';
import 'package:daiz_launcher/ui/pages/settings_page.dart';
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

class _LauncherShellState extends State<LauncherShell> with WidgetsBindingObserver {
  late final WeatherService _weatherService = widget.weatherService ?? WeatherService();
  final SystemBridge _systemBridge = SystemBridge();
  final Car3dBridge _car3dBridge = Car3dBridge();

  LauncherTab _activeTab = LauncherTab.home;
  bool _appForeground = true;
  WeatherSnapshot? _weather;
  bool _weatherLoading = false;
  Timer? _weatherTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initWeather();
    _weatherTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (widget.settings.showWeather && _appForeground) {
        _refreshWeather();
      }
    });
  }

  Future<void> _initWeather() async {
    final cached = await _weatherService.loadCachedWeather();
    if (mounted && cached != null) {
      setState(() => _weather = cached);
    }
    if (widget.settings.showWeather) {
      await _refreshWeather();
    }
  }

  Future<void> _refreshWeather() async {
    if (_weatherLoading) return;
    setState(() => _weatherLoading = true);
    final fresh = await _weatherService.fetchWeather(
      cityName: widget.settings.weatherCity,
      lat: widget.settings.weatherLat,
      lon: widget.settings.weatherLon,
    );
    if (!mounted) return;
    setState(() {
      if (fresh != null) _weather = fresh;
      _weatherLoading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appForeground = false;
      _car3dBridge.onBackgrounded();
      if (widget.settings.performanceTier == PerformanceTier.low) {
        PaintingBinding.instance.imageCache.clear();
      }
    } else if (state == AppLifecycleState.resumed) {
      _appForeground = true;
      _car3dBridge.setVisibility(_activeTab == LauncherTab.home);
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _weatherTimer?.cancel();
    super.dispose();
  }

  Future<void> _openSystemSettings() async {
    final ok = await _systemBridge.openSystemSettings();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开系统设置')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final s = widget.settings;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _activeTab != LauncherTab.home) {
              setState(() => _activeTab = LauncherTab.home);
            }
          },
          child: Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: Row(
                children: [
                  LeftDock(
                    settings: s,
                    activeTab: _activeTab,
                    onSelectTab: (tab) => setState(() => _activeTab = tab),
                    onOpenSystemSettings: _openSystemSettings,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
                      child: IndexedStack(
                        index: _activeTab.index,
                        children: [
                          Home3dPage(
                            settings: s,
                            isVisible: _activeTab == LauncherTab.home && _appForeground,
                            weather: _weather,
                            onGoDashboard: () => setState(() => _activeTab = LauncherTab.dashboard),
                            onGoSettings: () => setState(() => _activeTab = LauncherTab.settings),
                          ),
                          DashboardPage(
                            settings: s,
                            isVisible: _activeTab == LauncherTab.dashboard && _appForeground,
                            weather: _weather,
                            weatherLoading: _weatherLoading,
                            onRefreshWeather: _refreshWeather,
                            onOpenWeatherSettings: () =>
                                setState(() => _activeTab = LauncherTab.settings),
                          ),
                          SettingsPage(
                            settings: s,
                            isVisible: _activeTab == LauncherTab.settings && _appForeground,
                            weatherService: _weatherService,
                            onCityChanged: _refreshWeather,
                          ),
                          AppLibraryPage(settings: s),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
