import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/clock_wallpaper.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/theme_color_picker.dart';
import 'package:daiz_launcher/ui/widgets/vehicle_status_icons.dart';
import 'package:daiz_launcher/ui/widgets/vinyl_turntable_cover.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    this.isVisible = true,
    required this.weatherService,
    required this.onCityChanged,
  });

  final LauncherSettingsController settings;
  final bool isVisible;
  final WeatherService weatherService;
  final VoidCallback onCityChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

enum _SettingsTab {
  basic('settings-tab-basic', '基础设置'),
  appearance('settings-tab-appearance', '外观时钟'),
  home('settings-tab-home', '主页车辆'),
  music('settings-tab-music', '音乐封面'),
  diag('settings-tab-diag', '诊断调试');

  const _SettingsTab(this.keyName, this.label);

  final String keyName;
  final String label;
}

class _SettingsPageState extends State<SettingsPage> with WidgetsBindingObserver {
  final SystemBridge _systemBridge = SystemBridge();
  final MediaBridge _mediaBridge = MediaBridge();
  final VehicleBridge _vehicleBridge = VehicleBridge();
  late final TextEditingController _customExtraKeysController;
  late final TextEditingController _customCanActionsController;
  late final List<ScrollController> _tabScrollControllers;
  final Map<_SettingsTab, double> _tabScrollOffsets = {};
  Timer? _deferredInfoTimer;
  DateTime? _lastDiagnosticsLoadedAt;
  DateTime? _lastVehicleDiagLoadedAt;
  SystemMemoryInfo? _memoryInfo;
  MediaDiagnostics? _mediaDiagnostics;
  VehicleDiagnostics? _vehicleDiagnostics;
  DiagHttpServerStatus? _diagHttpStatus;
  bool _hasAudioPermission = false;
  bool _hasLocationPermission = false;
  bool _hasWriteSettingsPermission = false;
  bool _diagHttpBusy = false;
  bool _updateBusy = false;
  int _updateReceived = 0;
  int _updateTotal = 0;
  _SettingsTab _activeTab = _SettingsTab.basic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _customExtraKeysController = TextEditingController(
      text: widget.settings.customArtworkExtraKeysText,
    );
    _customCanActionsController = TextEditingController(
      text: widget.settings.customCanActionsText,
    );
    _tabScrollControllers = List<ScrollController>.generate(
      _SettingsTab.values.length,
      (_) => ScrollController(),
    );
    if (widget.isVisible) {
      _scheduleDeferredInfoLoad();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deferredInfoTimer?.cancel();
    _customExtraKeysController.dispose();
    _customCanActionsController.dispose();
    for (final controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isVisible) {
      _loadWriteSettingsPermission();
      _loadVehicleDiagnostics();
    }
  }

  void _selectSettingsTab(_SettingsTab tab) {
    if (_activeTab == tab) return;
    final currentController = _tabScrollControllers[_activeTab.index];
    if (currentController.hasClients) {
      _tabScrollOffsets[_activeTab] = currentController.offset;
    }
    setState(() => _activeTab = tab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nextController = _tabScrollControllers[tab.index];
      if (!nextController.hasClients) return;
      final saved = _tabScrollOffsets[tab] ?? 0;
      final maxExtent = nextController.position.maxScrollExtent;
      nextController.jumpTo(saved.clamp(0.0, maxExtent));
    });
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isVisible && widget.isVisible) {
      _scheduleDeferredInfoLoad();
    } else if (oldWidget.isVisible && !widget.isVisible) {
      _deferredInfoTimer?.cancel();
      _deferredInfoTimer = null;
    }
  }

  void _scheduleDeferredInfoLoad() {
    _deferredInfoTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isVisible) return;
      _deferredInfoTimer?.cancel();
      _deferredInfoTimer = Timer(const Duration(milliseconds: 280), () {
        if (!mounted || !widget.isVisible) return;
        _loadMemory();
        _loadAudioPermission();
        _loadLocationPermission();
        _loadWriteSettingsPermission();
        final last = _lastDiagnosticsLoadedAt;
        if (last == null ||
            DateTime.now().difference(last) >= const Duration(seconds: 10)) {
          _loadMediaDiagnostics();
        }
        final lastVehicle = _lastVehicleDiagLoadedAt;
        if (lastVehicle == null ||
            DateTime.now().difference(lastVehicle) >= const Duration(seconds: 10)) {
          _loadVehicleDiagnostics();
        }
        _loadDiagHttpStatus();
      });
    });
  }

  Future<void> _loadMemory() async {
    final mem = await _systemBridge.getMemoryInfo();
    if (mounted) setState(() => _memoryInfo = mem);
  }

  Future<void> _loadMediaDiagnostics() async {
    final diag = await _mediaBridge.getMediaDiagnostics();
    _lastDiagnosticsLoadedAt = DateTime.now();
    if (mounted) setState(() => _mediaDiagnostics = diag);
  }

  Future<void> _loadAudioPermission() async {
    final granted = await _mediaBridge.hasAudioPermission();
    if (mounted) setState(() => _hasAudioPermission = granted);
  }

  Future<void> _loadLocationPermission() async {
    final granted = await _vehicleBridge.hasLocationPermission();
    if (mounted) setState(() => _hasLocationPermission = granted);
  }

  Future<void> _loadWriteSettingsPermission() async {
    final granted = await _vehicleBridge.hasWriteSettingsPermission();
    if (mounted) setState(() => _hasWriteSettingsPermission = granted);
  }

  Future<void> _loadVehicleDiagnostics() async {
    final diag = await _vehicleBridge.getDiagnostics();
    _lastVehicleDiagLoadedAt = DateTime.now();
    if (mounted) {
      setState(() {
        _vehicleDiagnostics = diag;
        if (diag != null) {
          _hasLocationPermission = diag.hasLocationPermission;
          _hasWriteSettingsPermission = diag.hasWriteSettingsPermission;
        }
      });
    }
  }

  Future<void> _requestLocationPermission() async {
    final granted = await _vehicleBridge.requestLocationPermission();
    if (!mounted) return;
    setState(() => _hasLocationPermission = granted);
    await _loadVehicleDiagnostics();
    if (!mounted) return;
    showLauncherSnackBar(context,
      SnackBar(
        content: Text(
          granted ? '已授予定位权限，GPS 车速兜底已就绪' : '未授予定位权限，将仅依赖 CAN 车速',
        ),
      ),
    );
  }

  Future<void> _requestWriteSettingsPermission() async {
    if (_hasWriteSettingsPermission) {
      await _loadWriteSettingsPermission();
      await _loadVehicleDiagnostics();
      if (!mounted) return;
      showLauncherSnackBar(context,
        SnackBar(
          content: Text(
            _hasWriteSettingsPermission
                ? '已允许修改系统设置，车辆信息查询会自动重试'
                : '仍未允许修改系统设置，车辆信息查询可能停在协议未就绪',
          ),
        ),
      );
      return;
    }
    final opened = await _vehicleBridge.openWriteSettings();
    if (!mounted) return;
    showLauncherSnackBar(context,
      SnackBar(
        content: Text(
          opened
              ? '请在系统页允许本应用修改系统设置，返回桌面后会自动重试车辆信息查询'
              : '无法打开修改系统设置页，请到系统设置中手动授权',
        ),
      ),
    );
  }

  Future<void> _loadDiagHttpStatus() async {
    final status = await _vehicleBridge.getDiagHttpServerStatus();
    if (mounted) setState(() => _diagHttpStatus = status);
  }

  Future<void> _toggleDiagHttpServer(bool enabled) async {
    if (_diagHttpBusy) return;
    setState(() => _diagHttpBusy = true);
    try {
      if (enabled) {
        await widget.settings.setDiagHttpServerEnabled(true);
        final status = await _vehicleBridge.startDiagHttpServer();
        if (!mounted) return;
        setState(() => _diagHttpStatus = status);
        if (!status.running) {
          await widget.settings.setDiagHttpServerEnabled(false);
          if (!mounted) return;
          showLauncherSnackBar(context,
            SnackBar(
              content: Text(
                status.error.isNotEmpty ? status.error : 'HTTP 传输服务启动失败',
              ),
            ),
          );
        }
      } else {
        await widget.settings.setDiagHttpServerEnabled(false);
        final status = await _vehicleBridge.stopDiagHttpServer();
        if (!mounted) return;
        setState(() => _diagHttpStatus = status);
      }
    } finally {
      if (mounted) setState(() => _diagHttpBusy = false);
    }
  }

  Future<void> _copyDiagHttpUrl() async {
    final urls = _diagHttpStatus?.urls ?? const <String>[];
    if (urls.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: urls.first));
    if (!mounted) return;
    showLauncherSnackBar(context,
      SnackBar(content: Text('已复制访问地址：${urls.first}')),
    );
  }

  Future<void> _setCarInfoRefreshInterval(int intervalMs) async {
    await widget.settings.setCarInfoRefreshIntervalMs(intervalMs);
  }

  Future<void> _toggleGpsSpeedFallback(bool enabled) async {
    await widget.settings.setGpsSpeedFallbackEnabled(enabled);
    await _vehicleBridge.setGpsFallbackEnabled(enabled);
    if (enabled && !_hasLocationPermission) {
      await _requestLocationPermission();
    } else {
      await _loadVehicleDiagnostics();
    }
  }

  Future<void> _saveCustomCanActions() async {
    await widget.settings.setCustomCanActions(_customCanActionsController.text);
    _customCanActionsController.text = widget.settings.customCanActionsText;
    await _vehicleBridge.setCustomActions(widget.settings.customCanActions);
    await _loadVehicleDiagnostics();
    if (!mounted) return;
    showLauncherSnackBar(context,
      const SnackBar(content: Text('已更新自定义 CAN 广播监听列表')),
    );
  }

  Future<void> _toggleDebugLog(bool enabled) async {
    await widget.settings.setDebugLogEnabled(enabled);
    await _systemBridge.setDebugLogEnabled(enabled);
    if (!mounted) return;
    showLauncherSnackBar(
      context,
      SnackBar(content: Text(enabled ? '已开启 DEBUG 日志' : '已关闭 DEBUG 日志')),
    );
  }

  Future<void> _showDebugLogDialog() async {
    if (!mounted) return;
    await showLauncherDialog<void>(
      context: context,
      builder: (_) => _DebugLogDialog(
        systemBridge: _systemBridge,
        accent: widget.settings.theme.accent,
        surfaceColor: widget.settings.theme.surfaceCard,
        cornerRadius: widget.settings.cornerRadius,
      ),
    );
  }

  Future<void> _showVehicleDiagnosticsDialog() async {
    if (!mounted) return;
    await showLauncherDialog<void>(
      context: context,
      builder: (_) => _VehicleDiagnosticsDialog(
        vehicleBridge: _vehicleBridge,
        accent: widget.settings.theme.accent,
        surfaceColor: widget.settings.theme.surfaceCard,
        cornerRadius: widget.settings.cornerRadius,
      ),
    );
  }

  Future<void> _requestAudioPermission() async {
    final granted = await _mediaBridge.requestAudioPermission();
    if (!mounted) return;
    setState(() => _hasAudioPermission = granted);
    showLauncherSnackBar(context,
      SnackBar(
        content: Text(
          granted ? '已授权音频频谱采集' : '未授权时将使用模拟律动频谱',
        ),
      ),
    );
  }

  Future<void> _selectMediaChannel(MediaControlChannel channel) async {
    await _mediaBridge.setMediaControlChannel(channel.key);
    await _loadMediaDiagnostics();
  }

  Future<void> _selectArtworkSource(MediaArtworkSource source) async {
    await widget.settings.setArtworkFetchSource(source);
    await _mediaBridge.setArtworkFetchConfig(
      source: source.key,
      customExtraKeys: widget.settings.customArtworkExtraKeys,
    );
    await _loadMediaDiagnostics();
  }

  Future<void> _saveCustomArtworkExtraKeys() async {
    await widget.settings.setCustomArtworkExtraKeys(_customExtraKeysController.text);
    _customExtraKeysController.text = widget.settings.customArtworkExtraKeysText;
    await _mediaBridge.setArtworkFetchConfig(
      source: widget.settings.artworkFetchSource.key,
      customExtraKeys: widget.settings.customArtworkExtraKeys,
    );
    await _loadMediaDiagnostics();
    if (!mounted) return;
    showLauncherSnackBar(context,
      const SnackBar(content: Text('已保存封面扩展字段配置')),
    );
  }

  Future<void> _showMediaDiagnosticsDialog() async {
    await _loadMediaDiagnostics();
    if (!mounted) return;
    await showLauncherDialog<void>(
      context: context,
      builder: (_) => _MediaDiagnosticsDialog(
        mediaBridge: _mediaBridge,
        initialDiagnostics: _mediaDiagnostics,
        accent: widget.settings.theme.accent,
        surfaceColor: widget.settings.theme.surfaceCard,
        cornerRadius: widget.settings.cornerRadius,
      ),
    );
    await _loadMediaDiagnostics();
  }

  Future<void> _pickWallpaper(bool isHome) async {
    final path = await _systemBridge.pickWallpaper(isHome ? 'home' : 'apps');
    if (path == null || !mounted) return;
    if (isHome) {
      await widget.settings.setHomeBackground(
        BackgroundPreset.customImage,
        customPath: path,
      );
    } else {
      await widget.settings.setAppsBackground(
        BackgroundPreset.customImage,
        customPath: path,
      );
    }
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

  Future<void> _pickCustomGlb() async {
    final path = await _systemBridge.pickGlbModel();
    if (path == null || !mounted) return;
    await widget.settings.setCustomModelPath(path);
    if (mounted) {
      showLauncherSnackBar(context,
        const SnackBar(content: Text('已导入自定义 .glb 车模，切回主页即可查看')),
      );
    }
  }

  Future<void> _showDockBadgeDialog() async {
    final result = await showLauncherDialog<String>(
      context: context,
      builder: (_) => _DockBadgeDialog(
        initialText: widget.settings.dockBadgeText,
        surfaceColor: widget.settings.theme.surfaceCard,
        cornerRadius: widget.settings.cornerRadius,
      ),
    );
    if (result == null || !mounted) return;
    await widget.settings.setDockBadgeText(result);
  }

  Future<void> _showThemeColorPicker() async {
    final selected = await showThemeColorPickerDialog(
      context: context,
      initialAccent: widget.settings.theme.accent,
      initialSurfaceBase: widget.settings.theme.surfaceBase,
      initialSurfaceCard: widget.settings.theme.surfaceCard,
      surfaceColor: widget.settings.theme.surfaceCard,
      cornerRadius: widget.settings.cornerRadius,
    );
    if (selected == null || !mounted) return;
    await widget.settings.setCustomThemePalette(
      accent: selected.accent,
      surfaceBase: selected.surfaceBase,
      surfaceCard: selected.surfaceCard,
    );
  }

  Future<void> _showTurntableColorPicker() async {
    final selected = await showTurntableColorPickerDialog(
      context: context,
      initialDiscColor: widget.settings.turntableDiscColor,
      initialBaseColor: widget.settings.turntableBaseColor,
      accent: widget.settings.theme.accent,
      surfaceColor: widget.settings.theme.surfaceCard,
      cornerRadius: widget.settings.cornerRadius,
    );
    if (selected == null || !mounted) return;
    await widget.settings.setCustomTurntableColors(
      discColor: selected.discColor,
      baseColor: selected.baseColor,
    );
  }

  Future<void> _showSpectrumColorPicker() async {
    final selected = await showSpectrumColorPickerDialog(
      context: context,
      initialMode: widget.settings.spectrumColorMode,
      initialPrimaryColor: widget.settings.spectrumPrimaryColor,
      initialSecondaryColor: widget.settings.spectrumSecondaryColor,
      surfaceColor: widget.settings.theme.surfaceCard,
      cornerRadius: widget.settings.cornerRadius,
    );
    if (selected == null || !mounted) return;
    await widget.settings.setCustomSpectrumColors(
      mode: selected.mode,
      primaryColor: selected.primaryColor,
      secondaryColor: selected.secondaryColor,
    );
  }

  Future<void> _showCityPickerDialog() async {
    final selected = await showLauncherDialog<CityPreset>(
      context: context,
      builder: (_) => _CityPickerDialog(
        currentCity: widget.settings.weatherCity,
        accent: widget.settings.theme.accent,
        surfaceColor: widget.settings.theme.surfaceCard,
        cornerRadius: widget.settings.cornerRadius,
        weatherService: widget.weatherService,
      ),
    );
    if (selected == null || !mounted) return;
    await widget.settings.setWeatherCity(selected.name, selected.lat, selected.lon);
    widget.onCityChanged();
  }

  List<WidgetBuilder> _itemsForTab(
    _SettingsTab tab,
    LauncherSettingsController s,
    Color accent,
  ) {
    switch (tab) {
      case _SettingsTab.basic:
        return [
          (_) => _buildDefaultEntryCard(s, accent),
          (_) => _buildMusicSourceCard(s, accent),
          (_) => _buildThemeAndCornerCard(s, accent),
          (_) => _buildWeatherCard(s, accent),
          (_) => _buildAppLibraryLayoutCard(s, accent),
          (_) => _buildPerformanceCard(s, accent),
          (_) => _buildAppUpdateCard(s, accent),
        ];
      case _SettingsTab.appearance:
        return [
          (_) => _buildBackgroundSettingsCard(s, accent),
          (_) => _buildClockWallpaperSettingsCard(s, accent),
        ];
      case _SettingsTab.home:
        return [
          (_) => _buildHomeCarModelSettingsCard(s, accent),
        ];
      case _SettingsTab.music:
        return [
          (_) => _buildArtworkSettingsCard(s, accent),
        ];
      case _SettingsTab.diag:
        return [
          (_) => _buildDebugLogCard(s, accent),
          (_) => _buildMediaDiagnosticsCard(s, accent),
          (_) => _buildVehicleDiagnosticsCard(s, accent),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final preset = s.theme;
    final accent = preset.accent;
    final items = _itemsForTab(_activeTab, s, accent);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s.cornerRadius),
        color: preset.surfaceBase,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
            child: Column(
              children: [
                _buildHeader(s, accent),
                const SizedBox(height: 14),
                _SettingsTabBar(
                  activeTab: _activeTab,
                  accent: accent,
                  radius: s.cornerRadius,
                  onSelect: _selectSettingsTab,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: ValueKey('settings-tab-scroll-${_activeTab.keyName}'),
              controller: _tabScrollControllers[_activeTab.index],
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, index) => RepaintBoundary(
                child: items[index](context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(LauncherSettingsController s, Color accent) {
    return Row(
      children: [
        const Text(
          '桌面设置',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        OutlinedButton.icon(
          onPressed: () => _systemBridge.openHomeSettings(),
          icon: Icon(Icons.home_outlined, size: 18, color: accent),
          label: Text('设为系统默认桌面', style: TextStyle(color: accent)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: accent.withValues(alpha: 0.5)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(s.cornerRadius),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDefaultEntryCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.login_rounded, title: '默认入口', accent: accent),
          const SizedBox(height: 8),
          Text(
            '打开桌面或从其他应用返回桌面后停留的页面',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: DefaultEntryPage.values.map((page) {
              final selected = page == s.defaultEntryPage;
              final isLast = page == DefaultEntryPage.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('default-entry-${page.key}'),
                    onTap: () => s.setDefaultEntryPage(page),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(s.cornerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            switch (page) {
                              DefaultEntryPage.home => Icons.directions_car_filled_rounded,
                              DefaultEntryPage.dashboard => Icons.dashboard_rounded,
                              DefaultEntryPage.apps => Icons.apps_rounded,
                            },
                            color: selected ? accent : Colors.white60,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            page.label,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildMusicSourceCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.library_music_rounded, title: '音乐来源', accent: accent),
          const SizedBox(height: 8),
          Text(
            '默认使用车机酷我音乐。选择内置音乐后，打开入口、主页和桌面播控都会切到内置播放器。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: MusicSource.values.map((source) {
              final selected = source == s.musicSource;
              final isLast = source == MusicSource.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('music-source-${source.key}'),
                    onTap: () => s.setMusicSource(source),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(s.cornerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            source == MusicSource.kuwo
                                ? Icons.album_rounded
                                : Icons.library_music_rounded,
                            color: selected ? accent : Colors.white60,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            source.label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            source.description,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (s.useBuiltinMusic) ...[
            const SizedBox(height: 16),
            const Text(
              '音源下载代理',
              style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '用于下载 LX 整合音源脚本。当前代理不可用时，可改选另外两个。',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            Row(
              children: LxDownloadProxy.values.map((proxy) {
                final selected = proxy == s.lxDownloadProxy;
                final isLast = proxy == LxDownloadProxy.values.last;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: isLast ? 0 : 10),
                    child: InkWell(
                      key: ValueKey('lx-download-proxy-${proxy.key}'),
                      onTap: () => s.setLxDownloadProxy(proxy),
                      borderRadius: BorderRadius.circular(s.cornerRadius),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(s.cornerRadius),
                          border: Border.all(
                            color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        child: Text(
                          proxy.label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThemeAndCornerCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.palette_outlined, title: '主题配色与圆角大小', accent: accent),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ...LauncherThemePreset.values.map((item) {
                final selected = !s.useCustomTheme && item == s.themePreset;
                return InkWell(
                  onTap: () => s.setThemePreset(item),
                  borderRadius: BorderRadius.circular(s.cornerRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: selected
                          ? item.accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(s.cornerRadius),
                      border: Border.all(
                        color: selected ? item.accent : Colors.white.withValues(alpha: 0.12),
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: item.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.label,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              InkWell(
                key: const ValueKey('theme-custom-color'),
                onTap: _showThemeColorPicker,
                borderRadius: BorderRadius.circular(s.cornerRadius),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: s.useCustomTheme
                        ? accent.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    border: Border.all(
                      color: s.useCustomTheme ? accent : Colors.white.withValues(alpha: 0.12),
                      width: s.useCustomTheme ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: s.useCustomTheme
                              ? null
                              : const SweepGradient(
                                  colors: [
                                    Color(0xFFFF4D4D),
                                    Color(0xFFFFD84D),
                                    Color(0xFF3DDC84),
                                    Color(0xFF38BDF8),
                                    Color(0xFF8B7CFF),
                                    Color(0xFFFF4D4D),
                                  ],
                                ),
                          color: s.useCustomTheme ? s.theme.accent : null,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        s.useCustomTheme
                            ? '自定义 ${colorToHex(s.theme.accent)}'
                            : '色盘自定义',
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Text('圆角大小', style: TextStyle(color: Colors.white, fontSize: 14)),
              const Spacer(),
              Text(
                '${s.cornerRadius.round()} dp',
                style: TextStyle(color: accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('corner-radius-slider'),
            value: s.cornerRadius,
            min: 8,
            max: 28,
            divisions: 20,
            activeColor: accent,
            onChanged: (v) => s.setCornerRadius(v, persist: false),
            onChangeEnd: (v) => s.setCornerRadius(v),
          ),
          LauncherSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('使用 24 小时制时钟', style: TextStyle(color: Colors.white)),
            value: s.use24Hour,
            activeTrackColor: accent,
            onChanged: (v) => s.setUse24Hour(v),
          ),
          const Divider(color: Colors.white12),
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('左侧 Dock 标识文本：', style: TextStyle(color: Colors.white, fontSize: 14)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.dockBadgeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: accent, fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.tonalIcon(
                onPressed: _showDockBadgeDialog,
                icon: const Icon(Icons.edit_rounded, size: 16),
                label: const Text('自定义文本'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.wb_sunny_outlined, title: '天气设置', accent: accent),
          const SizedBox(height: 8),
          LauncherSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('在主页与桌面显示天气', style: TextStyle(color: Colors.white)),
            value: s.showWeather,
            activeTrackColor: accent,
            onChanged: (v) => s.setShowWeather(v),
          ),
          const SizedBox(height: 8),
          const Text('天气显示格式', style: TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: WeatherDisplayFormat.values.map((fmt) {
              final selected = fmt == s.weatherFormat;
              return ChoiceChip(
                label: Text(fmt.label),
                selected: selected,
                selectedColor: accent.withValues(alpha: 0.28),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.14),
                ),
                onSelected: (_) => s.setWeatherFormat(fmt),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Text('天气城市位置：', style: TextStyle(color: Colors.white, fontSize: 14)),
              const SizedBox(width: 6),
              Text(
                s.weatherCity,
                style: TextStyle(color: accent, fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _showCityPickerDialog,
                icon: const Icon(Icons.location_city_rounded, size: 17),
                label: const Text('切换城市'),
              ),
            ],
          ),
          LauncherSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('使用华氏度 (°F)', style: TextStyle(color: Colors.white)),
            value: s.useFahrenheit,
            activeTrackColor: accent,
            onChanged: (v) => s.setUseFahrenheit(v),
          ),
        ],
      ),
    );
  }

  Widget _buildAppLibraryLayoutCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.view_carousel_outlined,
            title: '应用库切换方式',
            accent: accent,
          ),
          const SizedBox(height: 12),
          Row(
            children: AppLibraryLayoutMode.values.map((mode) {
              final selected = mode == s.appLibraryLayout;
              final isLast = mode == AppLibraryLayoutMode.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    onTap: () => s.setAppLibraryLayout(mode),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(s.cornerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            mode == AppLibraryLayoutMode.verticalScroll
                                ? Icons.swap_vert_rounded
                                : Icons.view_carousel_rounded,
                            color: selected ? accent : Colors.white60,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  mode.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  mode.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.65),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPerformanceCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SectionTitle(icon: Icons.speed_rounded, title: '性能设置（2GB 车机优化）', accent: accent),
              const Spacer(),
              if (_memoryInfo != null)
                Text(
                  '可用内存 ${_memoryInfo!.availMemMb} / ${_memoryInfo!.totalMemMb} MB',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...PerformanceTier.values.map((tier) {
            final selected = tier == s.performanceTier;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => s.setPerformanceTier(tier),
                borderRadius: BorderRadius.circular(s.cornerRadius),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    border: Border.all(
                      color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: selected ? accent : Colors.white54,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tier.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tier.description,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (s.performanceTier == PerformanceTier.high)
            LauncherSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('高档模式开启 3D 车模慢速自动巡航旋转', style: TextStyle(color: Colors.white)),
              value: s.autoRotate3d,
              activeTrackColor: accent,
              onChanged: (v) => s.setAutoRotate3d(v),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                _loadMemory();
                showLauncherSnackBar(context,
                  const SnackBar(content: Text('已清理图片内存缓存')),
                );
              },
              icon: Icon(Icons.cleaning_services_rounded, size: 16, color: accent),
              label: Text('立即释放图片缓存', style: TextStyle(color: accent)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _checkForUpdate() async {
    if (_updateBusy) return;
    final confirmed = await showLauncherDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: widget.settings.theme.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
        ),
        title: const Text('下载更新', style: TextStyle(color: Colors.white)),
        content: const Text(
          '将从互联网下载最新安装包，下载完成后会立刻打开安装界面。是否继续？',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            key: const ValueKey('update-confirm-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('update-confirm-download'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('下载'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _updateBusy = true;
      _updateReceived = 0;
      _updateTotal = 0;
    });

    final progress = ValueNotifier<UpdateDownloadProgress>(
      const UpdateDownloadProgress(received: 0, total: 0),
    );
    StreamSubscription<UpdateDownloadProgress>? subscription;
    var dialogOpen = true;
    final dialogShown = Completer<void>();
    final dialogFuture = showLauncherDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!dialogShown.isCompleted) dialogShown.complete();
        });
        return ValueListenableBuilder<UpdateDownloadProgress>(
          valueListenable: progress,
          builder: (context, value, _) {
            final fraction = value.fraction;
            final percent = fraction == null ? null : (fraction * 100).clamp(0, 100);
            return AlertDialog(
              backgroundColor: widget.settings.theme.surfaceCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(widget.settings.cornerRadius),
              ),
              title: const Text('正在下载更新包', style: TextStyle(color: Colors.white)),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(
                      value: fraction,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(widget.settings.theme.accent),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      percent == null
                          ? '已下载 ${_formatUpdateBytes(value.received)}'
                          : '${percent.toStringAsFixed(0)}%  ·  ${_formatUpdateBytes(value.received)} / ${_formatUpdateBytes(value.total)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() => dialogOpen = false);
    await dialogShown.future;

    try {
      subscription = _systemBridge.updateDownloadProgressStream.listen((event) {
        progress.value = event;
        if (!mounted) return;
        setState(() {
          _updateReceived = event.received;
          _updateTotal = event.total;
        });
      });
      await _systemBridge.downloadUpdateApk();
      if (dialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await dialogFuture;
      if (!mounted) return;
      final installed = await _systemBridge.installUpdateApk();
      if (!mounted) return;
      showLauncherSnackBar(
        context,
        SnackBar(
          content: Text(installed ? '已打开安装界面' : '无法打开安装界面，请允许安装未知应用后重试'),
        ),
      );
    } on UpdateDownloadException catch (error) {
      if (dialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await dialogFuture;
      if (!mounted) return;
      showLauncherSnackBar(context, SnackBar(content: Text(error.message)));
    } catch (_) {
      if (dialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await dialogFuture;
      if (!mounted) return;
      showLauncherSnackBar(
        context,
        const SnackBar(content: Text('下载更新包失败')),
      );
    } finally {
      await subscription?.cancel();
      progress.dispose();
      if (mounted) {
        setState(() => _updateBusy = false);
      }
    }
  }

  String _formatUpdateBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _buildAppUpdateCard(LauncherSettingsController s, Color accent) {
    final fraction = _updateTotal > 0 ? (_updateReceived / _updateTotal).clamp(0.0, 1.0) : null;
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.system_update_alt_rounded, title: '应用更新', accent: accent),
          const SizedBox(height: 8),
          Text(
            '从互联网下载最新安装包。每次点击都会重新下载，完成后立即提示安装。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          if (_updateBusy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
            const SizedBox(height: 8),
            Text(
              _updateTotal > 0
                  ? '正在下载 ${_formatUpdateBytes(_updateReceived)} / ${_formatUpdateBytes(_updateTotal)}'
                  : '正在连接更新服务器…',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const ValueKey('settings-check-update'),
              onPressed: _updateBusy ? null : _checkForUpdate,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(_updateBusy ? '正在下载' : '检查更新'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackgroundSettingsCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.wallpaper_rounded, title: '桌面背景', accent: accent),
          const SizedBox(height: 12),
          _BackgroundPickerRow(
            title: '主页 3D 模型后背景',
            currentPreset: s.homeBgPreset,
            accent: accent,
            radius: s.cornerRadius,
            onSelectPreset: (p) => s.setHomeBackground(p),
            onPickLocalImage: () => _pickWallpaper(true),
          ),
          const SizedBox(height: 16),
          _BackgroundPickerRow(
            title: '应用库背景图',
            currentPreset: s.appsBgPreset,
            accent: accent,
            radius: s.cornerRadius,
            onSelectPreset: (p) => s.setAppsBackground(p),
            onPickLocalImage: () => _pickWallpaper(false),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Text('背景暗度遮罩', style: TextStyle(color: Colors.white, fontSize: 13.5)),
              const Spacer(),
              Text('${(s.bgDimOpacity * 100).round()}%', style: TextStyle(color: accent)),
            ],
          ),
          Slider(
            key: const ValueKey('bg-dim-slider'),
            value: s.bgDimOpacity,
            min: 0.05,
            max: 0.75,
            activeColor: accent,
            onChanged: (v) => s.setBgDimOpacity(v, persist: false),
            onChangeEnd: (v) => s.setBgDimOpacity(v),
          ),
        ],
      ),
    );
  }

  Widget _buildClockWallpaperSettingsCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.access_time_rounded, title: '时钟壁纸与字体', accent: accent),
          const SizedBox(height: 12),
          _ClockWallpaperPicker(
            settings: s,
            accent: accent,
            radius: s.cornerRadius,
            onPickLocalImage: _pickClockWallpaper,
            onRestoreDefault: () => s.restoreDefaultClockWallpaper(),
            onSelectBuiltin: s.setClockBuiltinWallpaper,
          ),
          const SizedBox(height: 16),
          _ClockFontControls(settings: s, accent: accent),
          const SizedBox(height: 12),
          LauncherSwitchListTile(
            key: const ValueKey('dashboard-clock-vehicle-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('桌面时钟卡片下方展示车辆信息', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              '开启后在分屏桌面左侧时钟天气下方用圆角卡片展示车辆信息，显示项开关与主页独立',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.dashboardClockShowVehicleInfo,
            activeTrackColor: accent,
            onChanged: (v) => s.setDashboardClockShowVehicleInfo(v),
          ),
          if (s.dashboardClockShowVehicleInfo) ...[
            const SizedBox(height: 8),
            _VehicleItemTogglesPanel(
              panelKey: const ValueKey('dashboard-vehicle-items-panel'),
              settings: s,
              accent: accent,
              title: '桌面时钟车辆信息显示项',
              subtitle: '这里的开关仅作用于分屏桌面时钟卡片，与主页「车辆信息卡片」相互独立',
              keyPrefix: 'dashboard-vehicle-item',
              resetKey: const ValueKey('dashboard-vehicle-items-reset'),
              isItemVisible: s.isDashboardVehicleItemVisible,
              onToggleItem: s.setDashboardVehicleItemVisible,
              onResetAll: s.resetDashboardVehicleItemsVisible,
            ),
          ],
          const SizedBox(height: 14),
          const Divider(color: Colors.white12),
          const SizedBox(height: 12),
          _HomeClockFontControls(settings: s, accent: accent),
        ],
      ),
    );
  }

  Widget _buildHomeCarModelSettingsCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.directions_car_filled_outlined,
            title: '主页车辆模型设置',
            accent: accent,
          ),
          const SizedBox(height: 12),
          ...HomeCarModel.values.map((car) {
            final selected = s.customModelPath == null && car == s.homeCarModel;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => s.setHomeCarModel(car),
                borderRadius: BorderRadius.circular(s.cornerRadius),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    border: Border.all(
                      color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: selected ? accent : Colors.white54,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              car.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              car.subtitle,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          LauncherSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('使用 2D 车辆展示', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              '开启后主页固定显示 2D 车身轮廓与边缘跑马灯，可在下方切换轿车、SUV、MPV 或跑车',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.forceCar2dDisplay,
            activeTrackColor: accent,
            onChanged: (v) => s.setForceCar2dDisplay(v),
          ),
          const SizedBox(height: 8),
          const Text(
            '2D 车辆轮廓',
            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '仅作用于主页 2D 展示，与上方 3D 车模选择相互独立',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
          ),
          const SizedBox(height: 10),
          ...HomeCar2dSilhouette.values.map((silhouette) {
            final selected = silhouette == s.homeCar2dSilhouette;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                key: ValueKey('home-2d-silhouette-${silhouette.key}'),
                onTap: () => s.setHomeCar2dSilhouette(silhouette),
                borderRadius: BorderRadius.circular(s.cornerRadius),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    border: Border.all(
                      color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: selected ? accent : Colors.white54,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              silhouette.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              silhouette.subtitle,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          const Text(
            '2D 轮廓配色',
            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '默认跟随全局主题；选择固定预置后，轮廓、跑马灯和前后灯不再随主题变化',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: HomeCar2dPalette.values.map((palette) {
              final selected = palette == s.homeCar2dPalette;
              final chipColor = palette.previewColor(accent);
              return InkWell(
                key: ValueKey('home-2d-palette-${palette.key}'),
                onTap: () => s.setHomeCar2dPalette(palette),
                borderRadius: BorderRadius.circular(s.cornerRadius),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? chipColor.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    border: Border.all(
                      color: selected ? chipColor : Colors.white.withValues(alpha: 0.12),
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: chipColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        palette.label,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('自定义 3D 车模文件 (.glb)', style: TextStyle(color: Colors.white, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(
                      s.customModelPath ?? '当前使用内置车模：${s.homeCarModel.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (s.customModelPath != null)
                TextButton(
                  onPressed: () => s.setCustomModelPath(null),
                  child: const Text('恢复默认'),
                ),
              FilledButton.tonal(
                onPressed: _pickCustomGlb,
                child: const Text('导入 .glb'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(color: Colors.white12),
          const SizedBox(height: 12),
          _SectionTitle(
            icon: Icons.dashboard_customize_outlined,
            title: '主页卡片设置',
            accent: accent,
          ),
          const SizedBox(height: 8),
          Text(
            '点亮的卡片会显示在主页，可同时开启多张',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: HomeBottomCardMode.values.map((mode) {
                final selected = s.isHomeCardVisible(mode);
                final isLast = mode == HomeBottomCardMode.values.last;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: isLast ? 0 : 10),
                    child: InkWell(
                      key: ValueKey('home-card-mode-${mode.key}'),
                      onTap: () => s.toggleHomeCardVisible(mode),
                      borderRadius: BorderRadius.circular(s.cornerRadius),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(s.cornerRadius),
                          border: Border.all(
                            color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              switch (mode) {
                                HomeBottomCardMode.quickApps => Icons.apps_rounded,
                                HomeBottomCardMode.musicCard => Icons.album_rounded,
                                HomeBottomCardMode.vehicleCard => Icons.directions_car_filled_rounded,
                              },
                              color: selected ? accent : Colors.white60,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              mode.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              mode.description,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          _buildHomeQuickAppsPanel(s, accent),
          const SizedBox(height: 14),
          _buildVehicleCardItemToggles(s, accent),
        ],
      ),
    );
  }

  Future<void> _openHomeQuickAppPicker() async {
    await showLauncherDialog<void>(
      context: context,
      builder: (_) => _HomeQuickAppPickerDialog(
        settings: widget.settings,
        systemBridge: _systemBridge,
      ),
    );
  }

  Widget _buildHomeQuickAppsPanel(LauncherSettingsController s, Color accent) {
    final apps = s.homeQuickApps;
    final canAdd = apps.length < LauncherSettingsController.maxHomeQuickApps;
    return Container(
      key: const ValueKey('home-quick-apps-panel'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(s.cornerRadius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '快捷APP入口',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.homeShowQuickApps
                          ? '从应用列表自定义主页快捷入口，最多 ${LauncherSettingsController.maxHomeQuickApps} 个'
                          : '可提前配置快捷入口，点亮「快捷APP」后显示在主页',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '已选 ${apps.length}/${LauncherSettingsController.maxHomeQuickApps}',
                key: const ValueKey('home-quick-apps-count'),
                style: TextStyle(
                  color: accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (apps.isEmpty)
            Text(
              '尚未选择快捷应用，点亮后主页将不显示入口',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final app in apps)
                  InputChip(
                    key: ValueKey('home-quick-app-chip-${app.packageName}'),
                    label: Text(app.label),
                    deleteIcon: Icon(
                      Icons.close_rounded,
                      key: ValueKey('home-quick-app-remove-${app.packageName}'),
                      size: 16,
                    ),
                    onDeleted: () => s.removeHomeQuickApp(app.packageName),
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    labelStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
                    deleteIconColor: Colors.white70,
                  ),
              ],
            ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const ValueKey('home-quick-app-add'),
              onPressed: canAdd ? _openHomeQuickAppPicker : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(canAdd ? '从应用列表添加' : '已达上限 4 个'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleCardItemToggles(LauncherSettingsController s, Color accent) {
    return _VehicleItemTogglesPanel(
      panelKey: const ValueKey('vehicle-card-items-panel'),
      settings: s,
      accent: accent,
      title: '车辆信息卡片显示项',
      subtitle: s.homeShowVehicleCard
          ? '可自由开启或关闭主页「车辆信息卡片」中展示的各项数据'
          : '可提前配置主页「车辆信息卡片」要展示的数据项（点亮车辆信息卡片后生效）',
      keyPrefix: 'vehicle-item',
      resetKey: const ValueKey('vehicle-items-reset'),
      isItemVisible: s.isVehicleCardItemVisible,
      onToggleItem: s.setVehicleCardItemVisible,
      onResetAll: s.resetVehicleCardItemsVisible,
    );
  }

  String _formatArtworkOrigin(String origin) {
    if (origin.isEmpty) return '暂无命中';
    if (origin == 'media_session_bitmap') return '媒体会话内嵌 Bitmap';
    if (origin == 'media_session_uri') return '媒体会话封面 URI';
    if (origin == 'notification_icon') return '通知栏标准图标 (largeIcon)';
    if (origin == 'notification_remote_views') return '通知栏自定义布局 (RemoteViews)';
    if (origin == 'default_only') return '强制使用默认封面';
    if (origin.startsWith('kuwo_broadcast_extra:')) {
      final key = origin.substring('kuwo_broadcast_extra:'.length);
      return '酷我广播扩展字段 ($key)';
    }
    return origin;
  }

  Widget _buildArtworkSettingsCard(LauncherSettingsController s, Color accent) {
    final diag = _mediaDiagnostics;
    final selectedSource = s.artworkFetchSource;
    final innerRadius = (s.cornerRadius - 4).clamp(6.0, 20.0);

    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.album_rounded,
            title: '音乐播放器与封面设置',
            accent: accent,
          ),
          const SizedBox(height: 8),
          Text(
            '可切换播放器样式、封面抓取通道或填写广播/通知扩展字段测试抓取效果；未抓到封面时自动展示所选默认封面。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          const Text(
            '播放器样式',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: MusicPlayerStyle.values.map((style) {
              final selected = style == s.musicPlayerStyle;
              final isLast = style == MusicPlayerStyle.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('player-style-${style.key}'),
                    onTap: () => s.setMusicPlayerStyle(style),
                    borderRadius: BorderRadius.circular(innerRadius),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(innerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 52,
                            height: 52,
                            child: style == MusicPlayerStyle.vinyl
                                ? VinylTurntableCover(
                                    accent: accent,
                                    isPlaying: false,
                                    isVisible: false,
                                    cornerRadius: 10,
                                    discColor: s.turntableDiscColor,
                                    baseColor: s.turntableBaseColor,
                                  )
                                : Container(
                                    padding: const EdgeInsets.fromLTRB(5, 10, 5, 8),
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.12),
                                      ),
                                    ),
                                    child: MusicSpectrumBar(
                                      isPlaying: false,
                                      isVisible: false,
                                      colorMode: s.spectrumColorMode,
                                      primaryColor: s.spectrumPrimaryColor,
                                      secondaryColor: s.spectrumSecondaryColor,
                                      performanceTier: PerformanceTier.low,
                                      height: 32,
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  style.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  style.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (s.musicPlayerStyle == MusicPlayerStyle.vinyl) ...[
            const SizedBox(height: 12),
            const Text(
              '歌曲封面样式',
              style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '切换抓到歌曲封面时的桌面播放器展示样式；未抓到封面时仍显示下方默认封面',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                for (var row = 0; row < 2; row++) ...[
                  if (row > 0) const SizedBox(height: 10),
                  Row(
                    children: [
                      for (var col = 0; col < 2; col++) ...[
                        if (col > 0) const SizedBox(width: 10),
                        Expanded(
                          child: _buildVinylArtworkStyleOption(
                            style: VinylArtworkDisplayStyle.values[row * 2 + col],
                            settings: s,
                            accent: accent,
                            innerRadius: innerRadius,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ],
          if (s.musicPlayerStyle == MusicPlayerStyle.spectrum) ...[
            const SizedBox(height: 12),
            const Text(
              '频谱条颜色',
              style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '选择预设配色，或打开色盘自定义纯色 / 渐变色',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ...SpectrumColorPreset.values.map((item) {
                  final selected = !s.useCustomSpectrumColor && item == s.spectrumColorPreset;
                  return InkWell(
                    key: ValueKey('spectrum-color-${item.key}'),
                    onTap: () => s.setSpectrumColorPreset(item),
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(s.cornerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: item.mode == SpectrumColorMode.gradient
                                  ? LinearGradient(
                                      colors: item == SpectrumColorPreset.followTheme
                                          ? [s.theme.accentDeep, s.theme.accent]
                                          : [item.primaryColor, item.secondaryColor],
                                    )
                                  : null,
                              color: item.mode == SpectrumColorMode.solid
                                  ? item.primaryColor
                                  : null,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            item.label,
                            style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                InkWell(
                  key: const ValueKey('spectrum-custom-color'),
                  onTap: _showSpectrumColorPicker,
                  borderRadius: BorderRadius.circular(s.cornerRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: s.useCustomSpectrumColor
                          ? accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(s.cornerRadius),
                      border: Border.all(
                        color: s.useCustomSpectrumColor
                            ? accent
                            : Colors.white.withValues(alpha: 0.12),
                        width: s.useCustomSpectrumColor ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: s.useCustomSpectrumColor &&
                                    s.spectrumColorMode == SpectrumColorMode.gradient
                                ? LinearGradient(
                                    colors: [
                                      s.spectrumPrimaryColor,
                                      s.spectrumSecondaryColor,
                                    ],
                                  )
                                : (s.useCustomSpectrumColor
                                    ? null
                                    : const SweepGradient(
                                        colors: [
                                          Color(0xFFEF4444),
                                          Color(0xFFF59E0B),
                                          Color(0xFF10B981),
                                          Color(0xFF38BDF8),
                                          Color(0xFFA855F7),
                                          Color(0xFFEF4444),
                                        ],
                                      )),
                            color: s.useCustomSpectrumColor &&
                                    s.spectrumColorMode == SpectrumColorMode.solid
                                ? s.spectrumPrimaryColor
                                : null,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          s.useCustomSpectrumColor
                              ? (s.spectrumColorMode == SpectrumColorMode.solid
                                  ? '自定义 ${colorToHex(s.spectrumPrimaryColor)}'
                                  : '自定义渐变 ${colorToHex(s.spectrumPrimaryColor)}')
                              : '色盘自定义',
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(innerRadius),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MusicSpectrumBar(
                    isPlaying: true,
                    isVisible: widget.isVisible,
                    colorMode: s.spectrumColorMode,
                    primaryColor: s.spectrumPrimaryColor,
                    secondaryColor: s.spectrumSecondaryColor,
                    performanceTier: s.performanceTier,
                    height: 36,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _hasAudioPermission
                              ? '已授权音频频谱采集，播放时将跟随真实音乐律动'
                              : '未授权音频采集时将使用模拟律动；授权后可显示真实频谱',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!_hasAudioPermission)
                        FilledButton.tonal(
                          key: const ValueKey('request-audio-permission'),
                          onPressed: _requestAudioPermission,
                          child: const Text('授权频谱'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '频谱封面样式',
              style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '切换频谱播放器的封面展示样式；未抓到封面时，除「无封面」外回退下方默认封面',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                for (var row = 0; row < 2; row++) ...[
                  if (row > 0) const SizedBox(height: 10),
                  Row(
                    children: [
                      for (var col = 0; col < 2; col++) ...[
                        if (col > 0) const SizedBox(width: 10),
                        Expanded(
                          child: _buildSpectrumArtworkStyleOption(
                            style: SpectrumArtworkDisplayStyle.values[row * 2 + col],
                            settings: s,
                            accent: accent,
                            innerRadius: innerRadius,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            LauncherSwitchListTile(
              key: const ValueKey('spectrum-background-blur-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                '开启频谱背景模糊',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '全屏封面和沉浸式封面时，在频谱后方增加高斯模糊以凸显频谱；关闭后不再模糊',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
              ),
              value: s.spectrumBackgroundBlurEnabled,
              activeTrackColor: accent,
              onChanged: (v) => s.setSpectrumBackgroundBlurEnabled(v),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(color: Colors.white12),
          const SizedBox(height: 10),
          const Text(
            '封面抓取策略',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: MediaArtworkSource.values.map((src) {
              final selected = src == selectedSource;
              return ChoiceChip(
                key: ValueKey('artwork-source-${src.key}'),
                label: Text(src.label),
                selected: selected,
                selectedColor: accent.withValues(alpha: 0.28),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.14),
                ),
                onSelected: (_) => _selectArtworkSource(src),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(innerRadius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  selectedSource.description,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12.5),
                ),
                if (diag != null && diag.lastArtworkOrigin.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '当前命中来源：${_formatArtworkOrigin(diag.lastArtworkOrigin)}',
                    style: TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '自定义扩展字段名（多个用逗号分隔）',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('artwork-custom-extra-keys'),
                  controller: _customExtraKeysController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '例如：play_music_pic, cover_url, album_art',
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 12.5),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: accent),
                    ),
                  ),
                  onSubmitted: (_) => _saveCustomArtworkExtraKeys(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                key: const ValueKey('save-artwork-extra-keys'),
                onPressed: _saveCustomArtworkExtraKeys,
                child: const Text('保存字段'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '已内置自动尝试：play_music_pic, music_pic, album_pic, pic, pic_url, cover, cover_url, img, image, artwork。可在“打开媒体诊断详情”中查看播放器实际发出的字段名。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.56), fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          const Divider(color: Colors.white12),
          const SizedBox(height: 10),
          const Text(
            '默认封面',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: DefaultArtworkStyle.values.map((style) {
              final selected = style == s.defaultArtworkStyle;
              final isLast = style == DefaultArtworkStyle.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('default-artwork-${style.key}'),
                    onTap: () => s.setDefaultArtworkStyle(style),
                    borderRadius: BorderRadius.circular(innerRadius),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(innerRadius),
                        border: Border.all(
                          color: selected ? accent : Colors.white.withValues(alpha: 0.12),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 52,
                            height: 52,
                            child: style == DefaultArtworkStyle.vinylTurntable
                                ? VinylTurntableCover(
                                    accent: accent,
                                    isPlaying: false,
                                    isVisible: false,
                                    cornerRadius: 10,
                                    discColor: s.turntableDiscColor,
                                    baseColor: s.turntableBaseColor,
                                  )
                                : Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.12),
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.album_rounded,
                                      size: 28,
                                      color: accent.withValues(alpha: 0.8),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  style.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  style.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          const Text(
            '唱片机大小',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '当默认封面设为「唱片机」或歌曲封面设为「唱片封面」时生效；设为「大（全宽）」时将在播放器上方占满宽度居中显示',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: TurntableCoverSize.values.map((sizeOption) {
              final selected = sizeOption == s.turntableCoverSize;
              final isLast = sizeOption == TurntableCoverSize.values.last;
              final enabled = s.musicPlayerStyle == MusicPlayerStyle.vinyl &&
                  (s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable ||
                      s.vinylArtworkStyle == VinylArtworkDisplayStyle.vinylDisc);
              final opacityFactor = enabled ? 1.0 : 0.45;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('turntable-size-${sizeOption.key}'),
                    onTap: enabled ? () => s.setTurntableCoverSize(sizeOption) : null,
                    borderRadius: BorderRadius.circular(innerRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(
                        color: selected && enabled
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05 * opacityFactor),
                        borderRadius: BorderRadius.circular(innerRadius),
                        border: Border.all(
                          color: selected && enabled
                              ? accent
                              : Colors.white.withValues(alpha: 0.12 * opacityFactor),
                          width: selected && enabled ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sizeOption.label,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: opacityFactor),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            sizeOption.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62 * opacityFactor),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          const Text(
            '唱片机颜色',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '选择预设唱片颜色，或打开色盘自由调节唱片盘面与底座颜色',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ...VinylTurntablePreset.values.map((item) {
                final selected = !s.useCustomTurntableColor && item == s.turntableColorPreset;
                final enabled = s.musicPlayerStyle == MusicPlayerStyle.vinyl &&
                    (s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable ||
                        s.vinylArtworkStyle == VinylArtworkDisplayStyle.vinylDisc);
                final opacityFactor = enabled ? 1.0 : 0.45;
                return InkWell(
                  key: ValueKey('turntable-color-${item.key}'),
                  onTap: enabled ? () => s.setTurntableColorPreset(item) : null,
                  borderRadius: BorderRadius.circular(s.cornerRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: selected && enabled
                          ? accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.06 * opacityFactor),
                      borderRadius: BorderRadius.circular(s.cornerRadius),
                      border: Border.all(
                        color: selected && enabled
                            ? accent
                            : Colors.white.withValues(alpha: 0.12 * opacityFactor),
                        width: selected && enabled ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: item.discColor.withValues(alpha: opacityFactor),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.4 * opacityFactor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.label,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: opacityFactor),
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              Builder(
                builder: (context) {
                  final enabled = s.musicPlayerStyle == MusicPlayerStyle.vinyl &&
                      (s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable ||
                          s.vinylArtworkStyle == VinylArtworkDisplayStyle.vinylDisc);
                  final opacityFactor = enabled ? 1.0 : 0.45;
                  return InkWell(
                    key: const ValueKey('turntable-custom-color'),
                    onTap: enabled ? _showTurntableColorPicker : null,
                    borderRadius: BorderRadius.circular(s.cornerRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: s.useCustomTurntableColor
                            ? accent.withValues(alpha: 0.22 * opacityFactor)
                            : Colors.white.withValues(alpha: 0.06 * opacityFactor),
                        borderRadius: BorderRadius.circular(s.cornerRadius),
                        border: Border.all(
                          color: s.useCustomTurntableColor
                              ? accent.withValues(alpha: opacityFactor)
                              : Colors.white.withValues(alpha: 0.12 * opacityFactor),
                          width: s.useCustomTurntableColor ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: s.useCustomTurntableColor
                                  ? null
                                  : SweepGradient(
                                      colors: [
                                        const Color(0xFFEF4444).withValues(alpha: opacityFactor),
                                        const Color(0xFFF59E0B).withValues(alpha: opacityFactor),
                                        const Color(0xFF10B981).withValues(alpha: opacityFactor),
                                        const Color(0xFF38BDF8).withValues(alpha: opacityFactor),
                                        const Color(0xFFA855F7).withValues(alpha: opacityFactor),
                                        const Color(0xFFEF4444).withValues(alpha: opacityFactor),
                                      ],
                                    ),
                              color: s.useCustomTurntableColor
                                  ? s.turntableDiscColor.withValues(alpha: opacityFactor)
                                  : null,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.4 * opacityFactor),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.useCustomTurntableColor
                                ? '自定义 ${colorToHex(s.turntableDiscColor)}'
                                : '色盘自定义',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: opacityFactor),
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVinylArtworkStyleOption({
    required VinylArtworkDisplayStyle style,
    required LauncherSettingsController settings,
    required Color accent,
    required double innerRadius,
  }) {
    final selected = style == settings.vinylArtworkStyle;
    return InkWell(
      key: ValueKey('vinyl-artwork-${style.key}'),
      onTap: () => settings.setVinylArtworkStyle(style),
      borderRadius: BorderRadius.circular(innerRadius),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(innerRadius),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.12),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: _buildVinylArtworkStylePreview(style, settings, accent),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    style.label,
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
            const SizedBox(height: 6),
            Text(
              style.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpectrumArtworkStyleOption({
    required SpectrumArtworkDisplayStyle style,
    required LauncherSettingsController settings,
    required Color accent,
    required double innerRadius,
  }) {
    final selected = style == settings.spectrumArtworkStyle;
    return InkWell(
      key: ValueKey('spectrum-artwork-${style.key}'),
      onTap: () => settings.setSpectrumArtworkStyle(style),
      borderRadius: BorderRadius.circular(innerRadius),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(innerRadius),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.12),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: _buildSpectrumArtworkStylePreview(style, accent),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    style.label,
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
            const SizedBox(height: 6),
            Text(
              style.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpectrumArtworkStylePreview(
    SpectrumArtworkDisplayStyle style,
    Color accent,
  ) {
    switch (style) {
      case SpectrumArtworkDisplayStyle.none:
        return Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 3.5,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                height: 2.5,
                width: 16,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        );
      case SpectrumArtworkDisplayStyle.standard:
        return Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Icon(Icons.music_note_rounded, size: 10, color: Colors.black87),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      height: 2.5,
                      width: 10,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      case SpectrumArtworkDisplayStyle.fullscreen:
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent.withValues(alpha: 0.9), accent.withValues(alpha: 0.45)],
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.bottomCenter,
                  padding: const EdgeInsets.fromLTRB(3, 0, 3, 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final h in const [6.0, 10.0, 7.0, 12.0, 8.0])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 0.6),
                            child: Container(
                              height: h,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                height: 2.5,
                width: 24,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        );
      case SpectrumArtworkDisplayStyle.immersive:
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [accent.withValues(alpha: 0.95), accent.withValues(alpha: 0.38)],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x66000000),
                      Color(0x22000000),
                      Color(0x99000000),
                    ],
                  ),
                ),
                child: SizedBox.expand(),
              ),
              Positioned(
                left: 5,
                right: 5,
                bottom: 5,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final h in const [5.0, 8.0, 6.0, 9.0, 7.0])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 0.6),
                              child: Container(
                                height: h,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 10,
                      height: 7,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildVinylArtworkStylePreview(
    VinylArtworkDisplayStyle style,
    LauncherSettingsController s,
    Color accent,
  ) {
    switch (style) {
      case VinylArtworkDisplayStyle.standard:
        return Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Icon(Icons.music_note_rounded, size: 10, color: Colors.black87),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      height: 2.5,
                      width: 10,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      case VinylArtworkDisplayStyle.vinylDisc:
        return Stack(
          children: [
            VinylTurntableCover(
              accent: accent,
              isPlaying: false,
              isVisible: false,
              cornerRadius: 8,
              discColor: s.turntableDiscColor,
              baseColor: s.turntableBaseColor,
            ),
            Positioned(
              left: 11,
              top: 13.5,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accent, Color.lerp(accent, Colors.white, 0.45)!],
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 0.8),
                ),
                child: const Icon(Icons.music_note_rounded, size: 8, color: Colors.black87),
              ),
            ),
          ],
        );
      case VinylArtworkDisplayStyle.fullscreen:
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            children: [
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [accent.withValues(alpha: 0.9), accent.withValues(alpha: 0.45)],
                      ),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Icon(Icons.album_rounded, size: 14, color: Colors.black87),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                height: 2.5,
                width: 24,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        );
      case VinylArtworkDisplayStyle.immersive:
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [accent.withValues(alpha: 0.95), accent.withValues(alpha: 0.38)],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x66000000),
                      Color(0x22000000),
                      Color(0x99000000),
                    ],
                  ),
                ),
                child: SizedBox.expand(),
              ),
              Positioned(
                left: 5,
                right: 5,
                bottom: 5,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 10,
                      height: 7,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildDebugLogCard(LauncherSettingsController s, Color accent) {
    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.article_outlined, title: 'DEBUG 日志', accent: accent),
          const SizedBox(height: 8),
          Text(
            '开启后会记录打开 WiFi、系统设置、应用库应用，以及桌面车辆信息查询的完整过程，包括失败原因和异常堆栈，方便事后分析。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          LauncherSwitchListTile(
            key: const ValueKey('debug-log-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('开启 DEBUG 日志', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              s.debugLogEnabled
                  ? '已开启：启动失败或车辆信息查询过程会写入本地日志'
                  : '默认关闭。分析启动失败或车辆信息刷新前请先打开此开关，再复现问题',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.debugLogEnabled,
            activeTrackColor: accent,
            onChanged: _toggleDebugLog,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              key: const ValueKey('open-debug-logs'),
              onPressed: _showDebugLogDialog,
              icon: const Icon(Icons.receipt_long_rounded, size: 17),
              label: const Text('查看 DEBUG 日志'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaDiagnosticsCard(LauncherSettingsController s, Color accent) {
    final diag = _mediaDiagnostics;
    final currentChannel = MediaControlChannel.fromKey(diag?.preferredChannel);
    final verifiedChannel = diag != null && diag.verifiedChannel.isNotEmpty
        ? MediaControlChannel.fromKey(diag.verifiedChannel).label
        : null;

    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SectionTitle(
                icon: Icons.music_note_rounded,
                title: '媒体诊断与播控通道（酷我车机）',
                accent: accent,
              ),
              const Spacer(),
              IconButton(
                tooltip: '刷新媒体诊断',
                onPressed: _loadMediaDiagnostics,
                icon: Icon(Icons.refresh_rounded, size: 18, color: accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '自动模式会优先向酷我车机发送车载广播，播控未生效时自动尝试系统媒体键与媒体会话并记住可用通道。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: MediaControlChannel.values.map((channel) {
              final selected = channel == currentChannel;
              return ChoiceChip(
                key: ValueKey('media-channel-${channel.key}'),
                label: Text(channel.label),
                selected: selected,
                selectedColor: accent.withValues(alpha: 0.28),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.14),
                ),
                onSelected: (_) => _selectMediaChannel(channel),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular((s.cornerRadius - 4).clamp(6.0, 20.0)),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  diag == null
                      ? '当前环境暂无原生诊断数据（可在 Android 车机上查看实时状态）'
                      : '通知权限：${diag.hasPermission ? "已授权" : "未授权"} · '
                          '活跃会话：${diag.activeSessions.length} · '
                          '酷我广播收包：${diag.kuwoBroadcast.receivedCount}',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                if (verifiedChannel != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '已记住有效通道：$verifiedChannel',
                    style: TextStyle(color: accent, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ],
                if (diag != null && diag.lastCommandSummary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '最近播控：${diag.lastCommandSummary}',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              key: const ValueKey('open-media-diagnostics'),
              onPressed: _showMediaDiagnosticsDialog,
              icon: const Icon(Icons.bug_report_outlined, size: 17),
              label: const Text('打开媒体诊断详情'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleDiagnosticsCard(LauncherSettingsController s, Color accent) {
    final diag = _vehicleDiagnostics;
    final innerRadius = (s.cornerRadius - 4).clamp(6.0, 20.0);
    final snap = diag?.snapshot ?? VehicleSnapshot.empty();
    final speedDisplay = snap.speedKmh != null
        ? '${snap.speedKmh!.round()} km/h (${snap.speedSource.toUpperCase()})'
        : '-- km/h';

    return CarSurfaceCard(
      settings: s,
      enableBlur: false,
      clipBehavior: Clip.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SectionTitle(
                icon: Icons.directions_car_filled_rounded,
                title: '车辆 CAN 探测与诊断（K2001N / 睿志诚）',
                accent: accent,
              ),
              const Spacer(),
              IconButton(
                tooltip: '刷新车辆 CAN 诊断',
                onPressed: _loadVehicleDiagnostics,
                icon: Icon(Icons.refresh_rounded, size: 18, color: accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '连接原厂 CanService AIDL，并监听系统 CAN 广播、SystemProperties 与睿志诚 0x2E 帧。主页和分屏桌面会通过 CanService 发送原厂 0x41 查询帧以持续更新车速、手刹和总里程；启动器仍不占用 MCU 串口，也不发送控制指令。无 CAN 车速时支持 GPS 车速兜底。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          LauncherSwitchListTile(
            key: const ValueKey('gps-speed-fallback-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('GPS 车速兜底', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              _hasLocationPermission
                  ? '已授予定位权限：CAN 未上报车速时自动用 GPS 补齐'
                  : '开启后若 CAN 盒无车速报文，可通过车机 GPS 获取实时车速',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.gpsSpeedFallbackEnabled,
            activeTrackColor: accent,
            onChanged: _toggleGpsSpeedFallback,
          ),
          const SizedBox(height: 8),
          const Text(
            '车辆信息刷新频率',
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            '仅在主页和分屏桌面按所选间隔请求车辆信息；进入设置页或应用库后会暂停。',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: LauncherSettingsController.carInfoRefreshIntervalOptions.map((intervalMs) {
              final selected = intervalMs == s.carInfoRefreshIntervalMs;
              final seconds = intervalMs ~/ 1000;
              return ChoiceChip(
                key: ValueKey('car-info-refresh-$intervalMs'),
                label: Text('$seconds 秒'),
                selected: selected,
                selectedColor: accent.withValues(alpha: 0.28),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.14),
                ),
                onSelected: (_) => _setCarInfoRefreshInterval(intervalMs),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          LauncherSwitchListTile(
            key: const ValueKey('diag-http-server-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('HTTP 传输服务', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              s.diagHttpServerEnabled
                  ? '已开启：同一局域网可用浏览器下载 CAN 诊断数据包'
                  : '开启后可用同一局域网浏览器下载 CAN 诊断包，无需 USB 传数据',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.diagHttpServerEnabled,
            activeTrackColor: accent,
            onChanged: _diagHttpBusy ? null : _toggleDiagHttpServer,
          ),
          if (s.diagHttpServerEnabled) _buildDiagHttpStatusPanel(accent, innerRadius),
          Row(
            children: [
              Text(
                _hasLocationPermission ? '定位权限：已授权' : '定位权限：未授权',
                style: TextStyle(
                  color: _hasLocationPermission ? const Color(0xFF34D399) : Colors.white70,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                key: const ValueKey('request-location-permission'),
                onPressed: _requestLocationPermission,
                icon: const Icon(Icons.gps_fixed_rounded, size: 16),
                label: Text(_hasLocationPermission ? '重新检测定位' : '授权定位权限'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _hasWriteSettingsPermission ? '修改系统设置：已授权' : '修改系统设置：未授权',
                  style: TextStyle(
                    color: _hasWriteSettingsPermission ? const Color(0xFF34D399) : Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('request-write-settings'),
                onPressed: _requestWriteSettingsPermission,
                icon: const Icon(Icons.settings_suggest_rounded, size: 16),
                label: Text(_hasWriteSettingsPermission ? '重新检测' : '授权修改系统设置'),
              ),
            ],
          ),
          if (!_hasWriteSettingsPermission) ...[
            const SizedBox(height: 4),
            Text(
              '未授权时桌面无法重建 CanService 功能对象，车辆信息查询可能一直停在协议未就绪。请停车后打开授权，返回桌面后会自动重试。',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(innerRadius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  diag == null
                      ? '当前环境暂无原生车辆数据（请在 K2001N Android 车机上查看实时抓包）'
                      : '广播接收：${diag.receiverRegistered ? "已注册(${diag.listeningActionCount}路)" : "未启动"} · '
                          '收包计数：${diag.receivedBroadcastCount} · '
                          '系统 CAN 包：${diag.detectedCanPackages.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                if (diag != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'CanService AIDL：${diag.aidlBound ? "已连接" : "未连接"} · '
                    '鉴权 ${diag.aidlAuthOk ? "成功" : "未完成"}'
                    '${diag.aidlAuthLabel.isNotEmpty ? "(${diag.aidlAuthLabel})" : ""} · '
                    '收包 ${diag.aidlPacketCount}'
                    '${diag.aidlLastPacketType.isNotEmpty ? " · ${diag.aidlLastPacketType}" : ""}',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12.5),
                  ),
                  if (diag.aidlLastError.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'AIDL 状态：${diag.aidlLastError}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    '当前解析：车速 $speedDisplay · 挡位 ${snap.effectiveGearLabel} · '
                    '电压 ${snap.batteryVoltage != null ? "${snap.batteryVoltage!.toStringAsFixed(1)}V" : "--"} · '
                    '转速 ${snap.rpm ?? "--"}'
                    '${snap.handbrakeEngaged == null ? "" : " · 手刹 ${snap.handbrakeEngaged! ? "拉起" : "放下"}"}',
                    style: TextStyle(color: accent, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  if (diag.lastBroadcastAction.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '最近广播：${diag.lastBroadcastAction}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '自定义追加监听的 CAN 广播 Action（逗号或换行分隔）',
            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('custom-can-actions-input'),
                  controller: _customCanActionsController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '例如：com.nwd.canbus.DATA, com.xyauto.CAR_INFO',
                    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 12.5),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(innerRadius),
                      borderSide: BorderSide(color: accent),
                    ),
                  ),
                  onSubmitted: (_) => _saveCustomCanActions(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                key: const ValueKey('save-custom-can-actions'),
                onPressed: _saveCustomCanActions,
                child: const Text('保存 Action'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                key: const ValueKey('clear-vehicle-logs'),
                onPressed: () async {
                  await _vehicleBridge.clearLogs();
                  await _loadVehicleDiagnostics();
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('清空日志'),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                key: const ValueKey('open-vehicle-diagnostics'),
                onPressed: _showVehicleDiagnosticsDialog,
                icon: const Icon(Icons.developer_board_rounded, size: 17),
                label: const Text('打开 CAN 诊断详情'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDiagHttpStatusPanel(
    Color accent,
    double innerRadius,
  ) {
    final status = _diagHttpStatus;
    final urls = status?.urls ?? const <String>[];
    final rootPath = status?.rootPath ?? '';
    final error = status?.error ?? '';
    final running = status?.running ?? false;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(innerRadius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              running ? 'HTTP 服务已启动' : (_diagHttpBusy ? '正在启动 HTTP 服务…' : 'HTTP 服务未运行'),
              style: TextStyle(
                color: running ? const Color(0xFF34D399) : Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (urls.isEmpty)
              Text(
                '未检测到局域网地址，请先连接 WiFi 或热点后再用手机/电脑访问',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12.5),
              )
            else
              ...urls.map(
                (url) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: SelectableText(
                    url,
                    key: ValueKey('diag-http-url-$url'),
                    style: TextStyle(color: accent, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (rootPath.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '服务目录：$rootPath',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              '请先在「CAN 诊断详情」中导出分析包，再用浏览器打开上方地址下载。',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12),
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                error,
                style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12),
              ),
            ],
            if (urls.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('copy-diag-http-url'),
                  onPressed: _copyDiagHttpUrl,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('复制地址'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsTabBar extends StatefulWidget {
  const _SettingsTabBar({
    required this.activeTab,
    required this.accent,
    required this.radius,
    required this.onSelect,
  });

  final _SettingsTab activeTab;
  final Color accent;
  final double radius;
  final ValueChanged<_SettingsTab> onSelect;

  @override
  State<_SettingsTabBar> createState() => _SettingsTabBarState();
}

class _SettingsTabBarState extends State<_SettingsTabBar> {
  static const double _minTabWidth = 104;
  static const double _tabGap = 8;
  static const double _arrowSize = 40;
  static const double _arrowGap = 8;

  final ScrollController _controller = ScrollController();
  bool _overflow = false;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  double get _tabsMinWidth =>
      _SettingsTab.values.length * _minTabWidth +
      (_SettingsTab.values.length - 1) * _tabGap;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncArrowState);
  }

  @override
  void didUpdateWidget(covariant _SettingsTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTab != widget.activeTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureActiveTabVisible());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncArrowState);
    _controller.dispose();
    super.dispose();
  }

  void _syncArrowState() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final canLeft = position.pixels > 1;
    final canRight = position.pixels < position.maxScrollExtent - 1;
    if (canLeft == _canScrollLeft && canRight == _canScrollRight) return;
    setState(() {
      _canScrollLeft = canLeft;
      _canScrollRight = canRight;
    });
  }

  void _scheduleArrowSync({bool revealActiveTab = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncArrowState();
      if (revealActiveTab) {
        _ensureActiveTabVisible();
      }
    });
  }

  Future<void> _scrollBy(double delta) async {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    await _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _ensureActiveTabVisible() {
    if (!_overflow || !_controller.hasClients) return;
    final index = widget.activeTab.index;
    final start = index * (_minTabWidth + _tabGap);
    final end = start + _minTabWidth;
    final viewStart = _controller.offset;
    final viewEnd = viewStart + _controller.position.viewportDimension;
    if (start < viewStart) {
      _controller.jumpTo(start.clamp(0.0, _controller.position.maxScrollExtent));
    } else if (end > viewEnd) {
      _controller.jumpTo(
        (end - _controller.position.viewportDimension)
            .clamp(0.0, _controller.position.maxScrollExtent),
      );
    }
  }

  Widget _buildTabButton(_SettingsTab tab) {
    return _SettingsTabButton(
      key: ValueKey(tab.keyName),
      tab: tab,
      selected: widget.activeTab == tab,
      accent: widget.accent,
      radius: widget.radius,
      onTap: () => widget.onSelect(tab),
    );
  }

  Widget _buildExpandedTabs() {
    return Row(
      children: [
        for (var i = 0; i < _SettingsTab.values.length; i++) ...[
          if (i > 0) const SizedBox(width: _tabGap),
          Expanded(child: _buildTabButton(_SettingsTab.values[i])),
        ],
      ],
    );
  }

  Widget _buildOverflowTabs() {
    return Row(
      children: [
        _SettingsTabArrow(
          key: const ValueKey('settings-tab-arrow-left'),
          icon: Icons.chevron_left_rounded,
          enabled: _canScrollLeft,
          accent: widget.accent,
          radius: widget.radius,
          onTap: () => _scrollBy(-(_minTabWidth + _tabGap) * 2),
        ),
        const SizedBox(width: _arrowGap),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('settings-tab-bar-scroll'),
            controller: _controller,
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _SettingsTab.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: _tabGap),
                  SizedBox(
                    width: _minTabWidth,
                    child: _buildTabButton(_SettingsTab.values[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: _arrowGap),
        _SettingsTabArrow(
          key: const ValueKey('settings-tab-arrow-right'),
          icon: Icons.chevron_right_rounded,
          enabled: _canScrollRight,
          accent: widget.accent,
          radius: widget.radius,
          onTap: () => _scrollBy((_minTabWidth + _tabGap) * 2),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final overflow = constraints.maxWidth < _tabsMinWidth;
        final becameOverflow = overflow && !_overflow;
        if (becameOverflow) {
          _canScrollLeft = false;
          _canScrollRight = true;
        }
        _overflow = overflow;
        if (overflow) {
          _scheduleArrowSync(revealActiveTab: becameOverflow);
        } else {
          _canScrollLeft = false;
          _canScrollRight = false;
        }
        return overflow ? _buildOverflowTabs() : _buildExpandedTabs();
      },
    );
  }
}

class _SettingsTabArrow extends StatelessWidget {
  const _SettingsTabArrow({
    super.key,
    required this.icon,
    required this.enabled,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(radius),
          child: Ink(
            width: _SettingsTabBarState._arrowSize,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: enabled
                    ? accent.withValues(alpha: 0.55)
                    : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Icon(icon, color: enabled ? accent : Colors.white54, size: 26),
          ),
        ),
      ),
    );
  }
}

class _SettingsTabButton extends StatelessWidget {
  const _SettingsTabButton({
    super.key,
    required this.tab,
    required this.selected,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  final _SettingsTab tab;
  final bool selected;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Ink(
          height: 44,
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: selected ? accent : Colors.white.withValues(alpha: 0.12),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Center(
            child: Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white.withValues(alpha: 0.78),
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title, required this.accent});

  final IconData icon;
  final String title;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: accent, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _BackgroundPickerRow extends StatelessWidget {
  const _BackgroundPickerRow({
    required this.title,
    required this.currentPreset,
    required this.accent,
    required this.radius,
    required this.onSelectPreset,
    required this.onPickLocalImage,
  });

  final String title;
  final BackgroundPreset currentPreset;
  final Color accent;
  final double radius;
  final ValueChanged<BackgroundPreset> onSelectPreset;
  final VoidCallback onPickLocalImage;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 14)),
            const Spacer(),
            TextButton.icon(
              onPressed: onPickLocalImage,
              icon: Icon(Icons.photo_library_outlined, size: 16, color: accent),
              label: Text('从本机相册选图', style: TextStyle(color: accent, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: BackgroundPreset.values
              .where((p) => p != BackgroundPreset.customImage)
              .map((preset) {
            final selected = preset == currentPreset;
            return InkWell(
              onTap: () => onSelectPreset(preset),
              borderRadius: BorderRadius.circular(radius),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: preset.gradientColors),
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: selected ? accent : Colors.white.withValues(alpha: 0.2),
                    width: selected ? 2 : 1,
                  ),
                ),
                child: Text(
                  preset.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (currentPreset == BackgroundPreset.customImage)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '当前正在使用自定义本地壁纸',
              style: TextStyle(color: accent, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _ClockWallpaperPicker extends StatelessWidget {
  const _ClockWallpaperPicker({
    required this.settings,
    required this.accent,
    required this.radius,
    required this.onPickLocalImage,
    required this.onRestoreDefault,
    required this.onSelectBuiltin,
  });

  final LauncherSettingsController settings;
  final Color accent;
  final double radius;
  final VoidCallback onPickLocalImage;
  final VoidCallback onRestoreDefault;
  final ValueChanged<ClockBuiltinWallpaper> onSelectBuiltin;

  String _statusText() {
    if (settings.hasCustomClockWallpaper) {
      return '当前使用自定义时钟壁纸，已自动铺满组件背景';
    }
    if (settings.isDefaultClockWallpaper) {
      return '当前使用默认壁纸，已自动铺满组件背景';
    }
    return '当前使用内置壁纸「${settings.clockBuiltinWallpaper.label}」，已自动铺满组件背景';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '桌面左侧时钟壁纸',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
            if (!settings.isDefaultClockWallpaper)
              TextButton(
                onPressed: onRestoreDefault,
                child: const Text('恢复默认'),
              ),
            TextButton.icon(
              onPressed: onPickLocalImage,
              icon: Icon(Icons.photo_library_outlined, size: 16, color: accent),
              label: Text('从本机相册选图', style: TextStyle(color: accent, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: ClockBuiltinWallpaper.values.map((wallpaper) {
            final selected = !settings.hasCustomClockWallpaper &&
                settings.clockBuiltinWallpaper.key == wallpaper.key;
            return ClockBuiltinWallpaperThumb(
              wallpaper: wallpaper,
              selected: selected,
              accent: accent,
              radius: (radius - 4).clamp(6.0, 18.0),
              onTap: () => onSelectBuiltin(wallpaper),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            height: 148,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClockWallpaperBackdrop(
                  settings: settings,
                  cacheWidth: settings.performanceTier == PerformanceTier.high ? 640 : 480,
                  filterQuality: settings.performanceTier == PerformanceTier.high
                      ? FilterQuality.medium
                      : FilterQuality.low,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x33000000), Color(0x99000000)],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                    child: Text(
                      '12:34',
                      key: const ValueKey('clock-font-preview'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: settings.clockFontSize.clamp(28.0, 52.0),
                        fontWeight: settings.clockFontWeightValue,
                        letterSpacing: 1.5,
                        height: 1.0,
                        shadows: const [Shadow(color: Colors.black54, blurRadius: 10)],
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      _statusText(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ClockFontControls extends StatelessWidget {
  const _ClockFontControls({required this.settings, required this.accent});

  final LauncherSettingsController settings;
  final Color accent;

  static const _weightLabels = {
    200: '极细',
    300: '细',
    400: '常规',
    500: '中等',
    600: '半粗',
    700: '粗',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('时钟字体大小', style: TextStyle(color: Colors.white, fontSize: 14)),
            const Spacer(),
            Text(
              '${settings.clockFontSize.round()}',
              style: TextStyle(color: accent, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Slider(
          key: const ValueKey('clock-font-size-slider'),
          value: settings.clockFontSize,
          min: LauncherSettingsController.minClockFontSize,
          max: LauncherSettingsController.maxClockFontSize,
          divisions: 26,
          activeColor: accent,
          onChanged: (value) => settings.setClockFontSize(value, persist: false),
          onChangeEnd: (value) => settings.setClockFontSize(value),
        ),
        const SizedBox(height: 4),
        const Text('时钟字体粗细', style: TextStyle(color: Colors.white, fontSize: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: LauncherSettingsController.clockFontWeightOptions.map((weight) {
            final selected = weight == settings.clockFontWeight;
            return ChoiceChip(
              key: ValueKey('clock-font-weight-$weight'),
              label: Text(_weightLabels[weight] ?? '$weight'),
              selected: selected,
              selectedColor: accent.withValues(alpha: 0.28),
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              labelStyle: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 12.5,
                fontWeight: FontWeight.values.firstWhere(
                  (item) => item.value == weight,
                  orElse: () => FontWeight.w400,
                ),
              ),
              side: BorderSide(
                color: selected ? accent : Colors.white.withValues(alpha: 0.14),
              ),
              onSelected: (_) => settings.setClockFontWeight(weight),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _HomeClockFontControls extends StatelessWidget {
  const _HomeClockFontControls({required this.settings, required this.accent});

  final LauncherSettingsController settings;
  final Color accent;

  static const _weightLabels = _ClockFontControls._weightLabels;

  @override
  Widget build(BuildContext context) {
    final innerRadius = (settings.cornerRadius - 4).clamp(6.0, 20.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '主页左上角时间样式',
          style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(innerRadius),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: settings.homeBgPreset.gradientColors,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(innerRadius),
            color: Colors.black.withValues(alpha: settings.bgDimOpacity * 0.6),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '18:32',
                key: const ValueKey('home-clock-font-preview'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: settings.homeClockFontSize.clamp(24.0, 56.0),
                  fontWeight: settings.homeClockFontWeightValue,
                  letterSpacing: 1.5,
                  height: 1.0,
                  shadows: const [Shadow(color: Colors.black38, blurRadius: 10)],
                ),
              ),
              const SizedBox(width: 14),
              Text(
                '周四 · 12/24',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.86),
                  fontSize: 13,
                  fontWeight: settings.homeClockFontWeight >= 500
                      ? settings.homeClockFontWeightValue
                      : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('主页时间字体大小', style: TextStyle(color: Colors.white, fontSize: 14)),
            const Spacer(),
            Text(
              '${settings.homeClockFontSize.round()}',
              style: TextStyle(color: accent, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Slider(
          key: const ValueKey('home-clock-font-size-slider'),
          value: settings.homeClockFontSize,
          min: LauncherSettingsController.minHomeClockFontSize,
          max: LauncherSettingsController.maxHomeClockFontSize,
          divisions: 26,
          activeColor: accent,
          onChanged: (value) => settings.setHomeClockFontSize(value, persist: false),
          onChangeEnd: (value) => settings.setHomeClockFontSize(value),
        ),
        const SizedBox(height: 4),
        const Text('主页时间字体粗细', style: TextStyle(color: Colors.white, fontSize: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: LauncherSettingsController.clockFontWeightOptions.map((weight) {
            final selected = weight == settings.homeClockFontWeight;
            return ChoiceChip(
              key: ValueKey('home-clock-font-weight-$weight'),
              label: Text(_weightLabels[weight] ?? '$weight'),
              selected: selected,
              selectedColor: accent.withValues(alpha: 0.28),
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              labelStyle: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 12.5,
                fontWeight: FontWeight.values.firstWhere(
                  (item) => item.value == weight,
                  orElse: () => FontWeight.w400,
                ),
              ),
              side: BorderSide(
                color: selected ? accent : Colors.white.withValues(alpha: 0.14),
              ),
              onSelected: (_) => settings.setHomeClockFontWeight(weight),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _DockBadgeDialog extends StatefulWidget {
  const _DockBadgeDialog({
    required this.initialText,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final String initialText;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<_DockBadgeDialog> createState() => _DockBadgeDialogState();
}

class _DockBadgeDialogState extends State<_DockBadgeDialog> {
  static const _presets = ['CAR', 'TIGUAN', '途观', 'PORSCHE', 'AUTO'];
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      title: const Text('自定义左侧标识文本', style: TextStyle(color: Colors.white)),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _ctrl,
                maxLength: 12,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: '例如：CAR、TIGUAN、途观',
                  hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
                  counterStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.08),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '常用预设：',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _presets.map((label) {
                  return ActionChip(
                    label: Text(label),
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                    onPressed: () {
                      _ctrl.text = label;
                      _ctrl.selection = TextSelection.collapsed(offset: label.length);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('CAR'),
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _CityPickerDialog extends StatefulWidget {
  const _CityPickerDialog({
    required this.currentCity,
    required this.accent,
    required this.surfaceColor,
    required this.cornerRadius,
    required this.weatherService,
  });

  final String currentCity;
  final Color accent;
  final Color surfaceColor;
  final double cornerRadius;
  final WeatherService weatherService;

  @override
  State<_CityPickerDialog> createState() => _CityPickerDialogState();
}

class _CityPickerDialogState extends State<_CityPickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<CityPreset> _results = WeatherService.builtinCities;
  bool _searching = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      title: const Text('选择天气城市', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 460,
        height: 360,
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: '输入中文城市名搜索（如：苏州、成都、三亚）',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.08),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (val) async {
                final local = WeatherService.filterLocalCities(val);
                setState(() {
                  _results = local;
                  _searching = local.isEmpty && val.trim().length >= 2;
                });
                if (local.isEmpty && val.trim().length >= 2) {
                  final remote = await widget.weatherService.searchCities(val);
                  if (mounted) {
                    setState(() {
                      _results = remote;
                      _searching = false;
                    });
                  }
                }
              },
            ),
            const SizedBox(height: 12),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: _results.length,
                  separatorBuilder: (_, _) =>
                      Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
                  itemBuilder: (_, index) {
                    final city = _results[index];
                    final selected = city.name == widget.currentCity;
                    return ListTile(
                      title: Text(city.name, style: const TextStyle(color: Colors.white)),
                      subtitle: city.province.isNotEmpty
                          ? Text(
                              city.province,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
                            )
                          : null,
                      trailing: selected
                          ? Icon(Icons.check_circle_rounded, color: widget.accent)
                          : null,
                      onTap: () => Navigator.of(context).pop(city),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _MediaDiagnosticsDialog extends StatefulWidget {
  const _MediaDiagnosticsDialog({
    required this.mediaBridge,
    required this.initialDiagnostics,
    required this.accent,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final MediaBridge mediaBridge;
  final MediaDiagnostics? initialDiagnostics;
  final Color accent;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<_MediaDiagnosticsDialog> createState() => _MediaDiagnosticsDialogState();
}

class _MediaDiagnosticsDialogState extends State<_MediaDiagnosticsDialog> {
  MediaDiagnostics? _diag;
  String _testCommand = 'playPause';
  String? _testingChannel;
  bool _loading = false;

  static const _testCommands = [
    ('playPause', '播放/暂停'),
    ('pause', '暂停'),
    ('play', '播放'),
    ('next', '下一首'),
    ('previous', '上一首'),
  ];

  @override
  void initState() {
    super.initState();
    _diag = widget.initialDiagnostics;
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    final latest = await widget.mediaBridge.getMediaDiagnostics();
    if (!mounted) return;
    setState(() {
      _diag = latest ?? _diag;
      _loading = false;
    });
  }

  Future<void> _runChannelTest(MediaControlChannel channel) async {
    setState(() => _testingChannel = channel.key);
    await widget.mediaBridge.testMediaChannel(channel.key, _testCommand);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await _refresh();
    if (mounted) setState(() => _testingChannel = null);
  }

  Future<void> _copyReport() async {
    final report = _diag?.toReportText();
    if (report == null || report.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    showLauncherSnackBar(context,
      const SnackBar(content: Text('已复制媒体诊断信息')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final diag = _diag;
    final screen = MediaQuery.of(context).size;
    final maxWidth = (screen.width - 48).clamp(320.0, 720.0);
    final maxHeight = (screen.height - 140).clamp(220.0, 500.0);

    return AlertDialog(
      backgroundColor: widget.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      title: Row(
        children: [
          Icon(Icons.bug_report_outlined, color: widget.accent, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '媒体诊断与通道测试',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
          if (_loading)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: widget.accent),
            )
          else
            IconButton(
              tooltip: '刷新',
              onPressed: _refresh,
              icon: Icon(Icons.refresh_rounded, color: widget.accent, size: 20),
            ),
        ],
      ),
      content: SizedBox(
        width: maxWidth,
        height: maxHeight,
        child: diag == null
            ? const Center(
                child: Text(
                  '未获取到诊断数据，请点击右上角刷新重试',
                  style: TextStyle(color: Colors.white70),
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DiagBlock(
                      title: '1. 通道测试（逐条验证哪条能控制酷我）',
                      accent: widget.accent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _testCommands.map((item) {
                              final selected = _testCommand == item.$1;
                              return ChoiceChip(
                                label: Text(item.$2),
                                selected: selected,
                                selectedColor: widget.accent.withValues(alpha: 0.28),
                                backgroundColor: Colors.white.withValues(alpha: 0.06),
                                labelStyle: TextStyle(
                                  color: selected ? Colors.white : Colors.white70,
                                  fontSize: 12,
                                ),
                                side: BorderSide(
                                  color: selected
                                      ? widget.accent
                                      : Colors.white.withValues(alpha: 0.14),
                                ),
                                onSelected: (_) => setState(() => _testCommand = item.$1),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              MediaControlChannel.kuwoBroadcast,
                              MediaControlChannel.mediaKey,
                              MediaControlChannel.transportControls,
                            ].map((ch) {
                              final busy = _testingChannel == ch.key;
                              return FilledButton.tonal(
                                key: ValueKey('test-media-${ch.key}'),
                                onPressed: _testingChannel != null
                                    ? null
                                    : () => _runChannelTest(ch),
                                child: Text(busy ? '测试中...' : '测：${ch.label}'),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '当前策略：${MediaControlChannel.fromKey(diag.preferredChannel).label} · '
                            '已记住有效通道：${diag.verifiedChannel.isEmpty ? "无" : MediaControlChannel.fromKey(diag.verifiedChannel).label}',
                            style: TextStyle(color: widget.accent, fontSize: 12.5),
                          ),
                          if (diag.lastCommandSummary.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '最近执行：${diag.lastCommandSummary}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _DiagBlock(
                      title: '2. 权限与酷我安装信息',
                      accent: widget.accent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _DiagLine(
                            '通知使用权',
                            diag.hasPermission ? '已授权' : '未授权',
                          ),
                          _DiagLine(
                            '监听服务连接',
                            diag.serviceConnected ? '已连接' : '未连接（依赖系统重绑）',
                          ),
                          _DiagLine(
                            '系统音频激活',
                            diag.isSystemMusicActive ? '播放中' : '空闲',
                          ),
                          _DiagLine(
                            '封面抓取策略',
                            MediaArtworkSource.fromKey(diag.artworkSource).label,
                          ),
                          _DiagLine(
                            '封面命中来源',
                            diag.lastArtworkOrigin.ifEmpty('暂无'),
                          ),
                          _DiagLine(
                            '自定义扩展键',
                            diag.customArtworkExtraKeys.isEmpty
                                ? '(未设置)'
                                : diag.customArtworkExtraKeys.join(', '),
                          ),
                          _DiagLine(
                            '酷我安装包',
                            diag.kuwoBroadcast.installedApps.isEmpty
                                ? '未检测到已知酷我包名'
                                : diag.kuwoBroadcast.installedApps
                                    .map((e) =>
                                        '${e.packageName} v${e.versionName} (${e.versionCode})')
                                    .join('\n'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _DiagBlock(
                      title: '3. 酷我车载广播 (PLAYER_STATUS / MEDIA_BUTTON)',
                      accent: widget.accent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _DiagLine('接收器注册', diag.kuwoBroadcast.registered ? '已注册' : '未注册'),
                          _DiagLine('收包计数', '${diag.kuwoBroadcast.receivedCount}'),
                          _DiagLine(
                            '最近 Action / 状态',
                            '${diag.kuwoBroadcast.lastAction.isEmpty ? "无" : diag.kuwoBroadcast.lastAction} · ${diag.kuwoBroadcast.statusName}',
                          ),
                          _DiagLine('歌名', diag.kuwoBroadcast.title.ifEmpty('(空)')),
                          _DiagLine('歌手', diag.kuwoBroadcast.artist.ifEmpty('(空)')),
                          _DiagLine('专辑', diag.kuwoBroadcast.album.ifEmpty('(空)')),
                          _DiagLine(
                            '广播扩展键',
                            diag.kuwoBroadcast.extraKeys.isEmpty
                                ? '(空)'
                                : diag.kuwoBroadcast.extraKeys.join(', '),
                          ),
                          if (diag.kuwoBroadcast.extraPreviews.isNotEmpty)
                            _DiagLine(
                              '扩展键预览',
                              diag.kuwoBroadcast.extraPreviews.entries
                                  .map((e) => '${e.key}=${e.value}')
                                  .join('\n'),
                            ),
                          _DiagLine(
                            '最近发送',
                            diag.kuwoBroadcast.lastSentCommand.isEmpty
                                ? '无'
                                : '${diag.kuwoBroadcast.lastSentCommand} -> ${diag.kuwoBroadcast.lastSentTargets}',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _DiagBlock(
                      title: '4. 媒体会话 (${diag.activeSessions.length})',
                      accent: widget.accent,
                      child: diag.activeSessions.isEmpty
                          ? const Text('无活跃 MediaSession', style: TextStyle(color: Colors.white60, fontSize: 12.5))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: diag.activeSessions.map((s) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    '${s.packageName}${s.isPreferred ? " [当前选中]" : ""}\n'
                                    '状态: ${s.playbackState} | 进度: ${s.positionMs}/${s.durationMs}ms\n'
                                    'Actions: ${s.actions}\n'
                                    '封面: Bitmap=${s.hasBitmap} | URI=${s.artUri.ifEmpty("(空)")}\n'
                                    '歌名: ${s.title.ifEmpty("(空)")} | 歌手: ${s.artist.ifEmpty("(空)")} | 专辑: ${s.album.ifEmpty("(空)")}',
                                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    const SizedBox(height: 10),
                    _DiagBlock(
                      title: '5. 通知监听缓存 (${diag.notifications.length})',
                      accent: widget.accent,
                      child: diag.notifications.isEmpty
                          ? const Text('无媒体通知缓存', style: TextStyle(color: Colors.white60, fontSize: 12.5))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: diag.notifications.map((n) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    '${n.packageName} (MediaStyle=${n.isMediaStyle}, Token=${n.hasSessionToken}, Icon封面=${n.hasIconArtwork}, RemoteViews封面=${n.hasRemoteViewsArtwork})\n'
                                    '布局: largeIcon=${n.hasLargeIcon}, contentView=${n.hasContentView}, bigView=${n.hasBigContentView}\n'
                                    'Extras键: ${n.extraKeys.isEmpty ? "(空)" : n.extraKeys.join(", ")}\n'
                                    '歌名: ${n.title.ifEmpty("(空)")} | 歌手: ${n.artist.ifEmpty("(空)")} | 歌词提示: ${n.lyricHint.ifEmpty("(空)")}',
                                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        if (diag != null)
          TextButton.icon(
            onPressed: _copyReport,
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('复制诊断'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _DiagBlock extends StatelessWidget {
  const _DiagBlock({
    required this.title,
    required this.accent,
    required this.child,
  });

  final String title;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _DiagLine extends StatelessWidget {
  const _DiagLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              '$label：',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

extension _DiagStringExt on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _VehicleItemTogglesPanel extends StatelessWidget {
  const _VehicleItemTogglesPanel({
    required this.panelKey,
    required this.settings,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.keyPrefix,
    required this.resetKey,
    required this.isItemVisible,
    required this.onToggleItem,
    required this.onResetAll,
  });

  final Key panelKey;
  final LauncherSettingsController settings;
  final Color accent;
  final String title;
  final String subtitle;
  final String keyPrefix;
  final Key resetKey;
  final bool Function(VehicleCardItem item) isItemVisible;
  final Future<void> Function(VehicleCardItem item, bool visible) onToggleItem;
  final Future<void> Function() onResetAll;

  @override
  Widget build(BuildContext context) {
    final innerRadius = (settings.cornerRadius - 4).clamp(6.0, 20.0);
    final hasAnyDisabled = VehicleCardItem.values.any((item) => !isItemVisible(item));

    return Container(
      key: panelKey,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(innerRadius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, size: 17, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (hasAnyDisabled)
                TextButton(
                  key: resetKey,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: onResetAll,
                  child: const Text('全部开启', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 500;
              final tileWidth = twoCols
                  ? (constraints.maxWidth - 10) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 10,
                runSpacing: 8,
                children: VehicleCardItem.values.map((item) {
                  final enabled = isItemVisible(item);
                  final iconColor = enabled ? accent : Colors.white38;
                  final icon = switch (item) {
                    VehicleCardItem.speed => Icons.speed_rounded,
                    VehicleCardItem.doors => Icons.sensor_door_outlined,
                    VehicleCardItem.rpm => Icons.av_timer_rounded,
                    VehicleCardItem.fuelConsumption => Icons.local_gas_station_rounded,
                    VehicleCardItem.mileage => Icons.route_rounded,
                    VehicleCardItem.handbrake ||
                    VehicleCardItem.driverSeatbelt ||
                    VehicleCardItem.acInfo =>
                      null,
                  };
                  return SizedBox(
                    width: tileWidth,
                    child: InkWell(
                      key: ValueKey('$keyPrefix-tile-${item.key}'),
                      onTap: () => onToggleItem(item, !enabled),
                      borderRadius: BorderRadius.circular(
                        (innerRadius - 2).clamp(6.0, 14.0),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: enabled
                              ? accent.withValues(alpha: 0.1)
                              : Colors.white.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(
                            (innerRadius - 2).clamp(6.0, 14.0),
                          ),
                          border: Border.all(
                            color: enabled
                                ? accent.withValues(alpha: 0.36)
                                : Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (item == VehicleCardItem.handbrake)
                              VehicleStatusIcon(
                                kind: VehicleStatusIconKind.handbrake,
                                color: iconColor,
                                size: 18,
                              )
                            else if (item == VehicleCardItem.driverSeatbelt)
                              VehicleStatusIcon(
                                kind: VehicleStatusIconKind.seatbelt,
                                color: iconColor,
                                size: 18,
                              )
                            else if (item == VehicleCardItem.acInfo)
                              VehicleStatusIcon(
                                kind: VehicleStatusIconKind.ac,
                                color: iconColor,
                                size: 18,
                              )
                            else
                              Icon(
                                icon ?? Icons.circle_outlined,
                                size: 18,
                                color: iconColor,
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: enabled ? Colors.white : Colors.white60,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    item.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.5),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              key: ValueKey('$keyPrefix-switch-${item.key}'),
                              value: enabled,
                              activeTrackColor: accent,
                              onChanged: (v) => onToggleItem(item, v),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _VehicleDiagnosticsDialog extends StatefulWidget {
  const _VehicleDiagnosticsDialog({
    required this.vehicleBridge,
    required this.accent,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final VehicleBridge vehicleBridge;
  final Color accent;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<_VehicleDiagnosticsDialog> createState() => _VehicleDiagnosticsDialogState();
}

class _VehicleDiagListItem {
  const _VehicleDiagListItem.header(this.title)
      : kind = _VehicleDiagListKind.header,
        label = '',
        value = '';

  const _VehicleDiagListItem.line(this.label, this.value)
      : kind = _VehicleDiagListKind.line,
        title = '';

  const _VehicleDiagListItem.text(this.value)
      : kind = _VehicleDiagListKind.text,
        title = '',
        label = '';

  const _VehicleDiagListItem.gap()
      : kind = _VehicleDiagListKind.gap,
        title = '',
        label = '',
        value = '';

  final _VehicleDiagListKind kind;
  final String title;
  final String label;
  final String value;
}

enum _VehicleDiagListKind { header, line, text, gap }

class _VehicleDiagnosticsDialogState extends State<_VehicleDiagnosticsDialog> {
  VehicleDiagnostics? _diag;
  List<_VehicleDiagListItem> _rows = const [];
  bool _loading = false;
  bool _exporting = false;
  bool _probeModeEnabled = false;
  String? _exportMessage;

  @override
  void dispose() {
    if (_probeModeEnabled) {
      widget.vehicleBridge.setProbeMode(false);
    }
    super.dispose();
  }

  Future<void> _export() async {
    setState(() {
      _exporting = true;
      _exportMessage = '正在生成诊断报告，请稍候…';
      _rebuildRows();
    });
    String message;
    try {
      final path = await widget.vehicleBridge.exportAnalysis();
      message = path == null ? '当前平台不支持导出' : '已导出：$path';
    } on PlatformException catch (e) {
      message = '导出失败：${e.message ?? e.code}';
    }
    if (!mounted) return;
    setState(() {
      _exporting = false;
      _exportMessage = message;
      _rebuildRows();
    });
  }

  Future<void> _ensureProbeMode() async {
    if (_probeModeEnabled) return;
    await widget.vehicleBridge.setProbeMode(true);
    _probeModeEnabled = true;
  }

  Future<void> _refresh() async {
    if (_loading || _exporting) return;
    setState(() => _loading = true);
    await _ensureProbeMode();
    final latest = await widget.vehicleBridge.getDiagnostics();
    if (!mounted) return;
    setState(() {
      _diag = latest ?? _diag;
      _loading = false;
      _rebuildRows();
    });
  }

  Future<void> _clearLogs() async {
    await widget.vehicleBridge.clearLogs();
    if (_diag == null) return;
    await _refresh();
  }

  void _rebuildRows() {
    final rows = <_VehicleDiagListItem>[];
    final exportMessage = _exportMessage;
    if (exportMessage != null && exportMessage.isNotEmpty) {
      rows.add(_VehicleDiagListItem.text(exportMessage));
      rows.add(const _VehicleDiagListItem.gap());
    }

    final diag = _diag;
    if (diag == null) {
      _rows = rows;
      return;
    }

    final snap = diag.snapshot;
    rows.add(const _VehicleDiagListItem.header('1. 当前解析状态快照'));
    rows.add(_VehicleDiagListItem.line(
      '广播接收器',
      diag.receiverRegistered ? '已注册 (${diag.listeningActionCount} 路)' : '未注册',
    ));
    rows.add(_VehicleDiagListItem.line(
      'CanService AIDL',
      '连接=${diag.aidlBound}, 鉴权=${diag.aidlAuthOk}'
      '${diag.aidlAuthLabel.isNotEmpty ? "(${diag.aidlAuthLabel})" : ""}, '
      '收包=${diag.aidlPacketCount}'
      '${diag.aidlLastPacketType.isNotEmpty ? ", 最近=${diag.aidlLastPacketType}" : ""}'
      '${diag.aidlLastError.isNotEmpty ? ", 状态=${diag.aidlLastError}" : ""}',
    ));
    rows.add(_VehicleDiagListItem.line('CAN 活跃来源', diag.activeSource.ifEmpty('暂无命中')));
    rows.add(_VehicleDiagListItem.line(
      '车速',
      snap.speedKmh != null ? '${snap.speedKmh} km/h (${snap.speedSource})' : '--',
    ));
    rows.add(_VehicleDiagListItem.line(
      '挡位 / 倒车',
      '${snap.effectiveGearLabel} / 倒车=${snap.isReverse}',
    ));
    rows.add(_VehicleDiagListItem.line(
      '手刹',
      snap.handbrakeEngaged == null
          ? '暂无手刹状态'
          : (snap.handbrakeEngaged! ? '已拉起' : '已放下'),
    ));
    rows.add(_VehicleDiagListItem.line(
      '车门状态',
      snap.hasAnyOpenDoor
          ? '未关：${snap.openDoorsList.join(' · ')}'
          : (snap.hasDoorData ? '全部已关' : '暂无车门报文'),
    ));
    rows.add(_VehicleDiagListItem.line(
      '电瓶电压 / 转速',
      '${snap.batteryVoltage ?? "--"} V / ${snap.rpm ?? "--"} rpm',
    ));
    rows.add(_VehicleDiagListItem.line(
      '室外温度 / 油耗',
      '${snap.outdoorTempC ?? "--"} °C / ${snap.fuelConsumption ?? "--"} L/100km',
    ));
    rows.add(_VehicleDiagListItem.line(
      'GPS 兜底状态',
      '开关=${diag.gpsFallbackEnabled}, 权限=${diag.hasLocationPermission}, 运行=${diag.gpsActive}',
    ));
    rows.add(const _VehicleDiagListItem.gap());

    rows.add(_VehicleDiagListItem.header('2. 系统 CAN/MCU 包名 (${diag.detectedCanPackages.length})'));
    if (diag.detectedCanPackages.isEmpty) {
      rows.add(const _VehicleDiagListItem.text('未扫描到已知 CAN/MCU 系统包名'));
    } else {
      for (final pkg in diag.detectedCanPackages) {
        rows.add(_VehicleDiagListItem.text(pkg));
      }
    }
    rows.add(const _VehicleDiagListItem.gap());

    rows.add(_VehicleDiagListItem.header('3. 只读 SystemProperties (${diag.systemProperties.length})'));
    if (diag.systemProperties.isEmpty) {
      rows.add(const _VehicleDiagListItem.text('未读取到匹配属性'));
    } else {
      for (final entry in diag.systemProperties.entries) {
        rows.add(_VehicleDiagListItem.line(entry.key, entry.value));
      }
    }
    rows.add(const _VehicleDiagListItem.gap());

    rows.add(_VehicleDiagListItem.header('4. 最近捕获广播与睿志诚 0x2E 报文 (${diag.logs.length})'));
    if (diag.logs.isEmpty) {
      rows.add(const _VehicleDiagListItem.text(
        '暂无捕获记录。可在车机上尝试开关车门、挂倒挡或打开原车车辆信息App 后刷新查看。',
      ));
    } else {
      for (final entry in diag.logs.take(30)) {
        rows.add(_VehicleDiagListItem.text(
          '[${_formatTs(entry.timestampMs)}][${entry.source}] ${entry.action}\n'
          '${entry.summary}${entry.hex.isNotEmpty ? "\nHEX: ${entry.hex}" : ""}',
        ));
      }
    }
    rows.add(const _VehicleDiagListItem.gap());

    rows.add(const _VehicleDiagListItem.header('5. NWD 原厂接口探测'));
    final probeText = diag.probeText.ifEmpty('暂无探测结果');
    for (final line in probeText.split('\n')) {
      rows.add(_VehicleDiagListItem.text(line.isEmpty ? ' ' : line));
    }

    _rows = rows;
  }

  Widget _buildDiagRow(_VehicleDiagListItem item) {
    switch (item.kind) {
      case _VehicleDiagListKind.header:
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Text(
            item.title,
            style: TextStyle(
              color: widget.accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      case _VehicleDiagListKind.line:
        return _DiagLine(item.label, item.value);
      case _VehicleDiagListKind.text:
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            item.value,
            style: TextStyle(
              color: item.value == _exportMessage ? widget.accent : Colors.white70,
              fontSize: 12,
            ),
          ),
        );
      case _VehicleDiagListKind.gap:
        return const SizedBox(height: 10);
    }
  }

  Future<void> _copyReport() async {
    final report = _diag?.reportText ?? '';
    if (report.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    showLauncherSnackBar(context,
      const SnackBar(content: Text('已复制 K2001N CAN 诊断报告')),
    );
  }

  String _formatTs(int ms) {
    if (ms <= 0) return '--:--:--';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}:'
        '${dt.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final diag = _diag;
    final screen = MediaQuery.of(context).size;
    final maxWidth = (screen.width - 48).clamp(320.0, 740.0);
    final maxHeight = (screen.height - 140).clamp(220.0, 520.0);

    return AlertDialog(
      backgroundColor: widget.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      title: Row(
        children: [
          Icon(Icons.developer_board_rounded, color: widget.accent, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'K2001N / 睿志诚 CAN 诊断详情',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
          if (_loading)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: widget.accent),
            )
          else
            IconButton(
              key: const ValueKey('refresh-vehicle-diagnostics'),
              tooltip: '刷新',
              onPressed: _refresh,
              icon: Icon(Icons.refresh_rounded, color: widget.accent, size: 20),
            ),
        ],
      ),
      content: SizedBox(
        width: maxWidth,
        height: maxHeight,
        child: diag == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _loading ? '正在诊断，请稍候…' : '点击刷新后开始诊断',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    if (!_loading) ...[
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        key: const ValueKey('start-vehicle-diagnostics'),
                        onPressed: _refresh,
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('开始诊断'),
                      ),
                    ],
                  ],
                ),
              )
            : ListView.builder(
                key: const ValueKey('vehicle-diagnostics-list'),
                itemCount: _rows.length,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: true,
                itemBuilder: (context, index) => _buildDiagRow(_rows[index]),
              ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('export-vehicle-analysis'),
          onPressed: _exporting ? null : _export,
          icon: const Icon(Icons.archive_rounded, size: 16),
          label: Text(_exporting ? '导出中…' : '导出分析包'),
        ),
        TextButton(
          onPressed: _clearLogs,
          child: const Text('清空日志'),
        ),
        if (diag != null && diag.reportText.isNotEmpty)
          TextButton.icon(
            key: const ValueKey('copy-vehicle-diag-report'),
            onPressed: _copyReport,
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('复制诊断'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _HomeQuickAppPickerDialog extends StatefulWidget {
  const _HomeQuickAppPickerDialog({
    required this.settings,
    required this.systemBridge,
  });

  final LauncherSettingsController settings;
  final SystemBridge systemBridge;

  @override
  State<_HomeQuickAppPickerDialog> createState() => _HomeQuickAppPickerDialogState();
}

class _HomeQuickAppPickerDialogState extends State<_HomeQuickAppPickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<InstalledAppItem> _apps = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettingsChanged);
    _loadApps();
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadApps() async {
    final apps = await widget.systemBridge.getInstalledApps();
    if (!mounted) return;
    setState(() {
      _apps = apps;
      _loading = false;
    });
  }

  Future<void> _toggleApp(HomeQuickApp app) async {
    final settings = widget.settings;
    if (settings.isHomeQuickAppSelected(app.packageName)) {
      await settings.removeHomeQuickApp(app.packageName);
      return;
    }
    final added = await settings.addHomeQuickApp(app);
    if (!added && mounted) {
      showLauncherSnackBar(context,
        const SnackBar(content: Text('快捷APP最多选择 4 个')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final accent = settings.theme.accent;
    final query = _query.trim().toLowerCase();
    final builtins = HomeQuickApp.builtinShortcuts.where((app) {
      if (query.isEmpty) return true;
      return app.label.toLowerCase().contains(query);
    }).toList();
    final installed = _apps.where((app) {
      if (query.isEmpty) return true;
      return app.label.toLowerCase().contains(query) ||
          app.packageName.toLowerCase().contains(query);
    }).toList();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return AlertDialog(
      key: const ValueKey('home-quick-app-picker'),
      backgroundColor: settings.theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(settings.cornerRadius),
      ),
      title: const Text('选择快捷APP', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 460,
        height: maxHeight.clamp(240.0, 420.0),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '已选 ${settings.homeQuickApps.length}/${LauncherSettingsController.maxHomeQuickApps}，点选添加，再次点击可取消',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('home-quick-app-search'),
              controller: _searchCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: '搜索应用名称或包名',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45)),
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.08),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        for (final app in builtins)
                          _HomeQuickAppPickerTile(
                            optionKey: ValueKey('home-quick-app-option-${app.packageName}'),
                            label: app.label,
                            subtitle: '内置快捷入口',
                            selected: settings.isHomeQuickAppSelected(app.packageName),
                            accent: accent,
                            icon: app.isDashboard
                                ? Icons.dashboard_rounded
                                : app.isAmapFallback
                                    ? Icons.navigation_rounded
                                    : Icons.music_note_rounded,
                            onTap: () => _toggleApp(app),
                          ),
                        for (final app in installed)
                          _HomeQuickAppPickerTile(
                            optionKey: ValueKey('home-quick-app-option-${app.packageName}'),
                            label: app.label,
                            subtitle: app.packageName,
                            selected: settings.isHomeQuickAppSelected(app.packageName),
                            accent: accent,
                            iconPath: app.iconPath,
                            onTap: () => _toggleApp(
                              HomeQuickApp(
                                packageName: app.packageName,
                                label: app.label,
                              ),
                            ),
                          ),
                        if (builtins.isEmpty && installed.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              '没有匹配的应用',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('home-quick-app-picker-done'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

class _HomeQuickAppPickerTile extends StatelessWidget {
  const _HomeQuickAppPickerTile({
    required this.optionKey,
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.icon,
    this.iconPath,
  });

  final Key optionKey;
  final String label;
  final String subtitle;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final IconData? icon;
  final String? iconPath;

  @override
  Widget build(BuildContext context) {
    final path = iconPath;
    final hasIconFile = path != null && path.isNotEmpty && File(path).existsSync();
    return ListTile(
      key: optionKey,
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: hasIconFile
            ? Image.file(
                File(path),
                width: 32,
                height: 32,
                cacheWidth: 64,
                cacheHeight: 64,
                fit: BoxFit.cover,
              )
            : Icon(icon ?? Icons.android_rounded, color: selected ? accent : Colors.white70),
      ),
      title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 11.5),
      ),
      trailing: Icon(
        selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
        color: selected ? accent : Colors.white38,
      ),
    );
  }
}

class _DebugLogDialog extends StatefulWidget {
  const _DebugLogDialog({
    required this.systemBridge,
    required this.accent,
    required this.surfaceColor,
    required this.cornerRadius,
  });

  final SystemBridge systemBridge;
  final Color accent;
  final Color surfaceColor;
  final double cornerRadius;

  @override
  State<_DebugLogDialog> createState() => _DebugLogDialogState();
}

class _DebugLogDialogState extends State<_DebugLogDialog> {
  bool _loading = true;
  bool _copied = false;
  String _logs = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final logs = await widget.systemBridge.getDebugLogs();
    if (!mounted) return;
    setState(() {
      _logs = logs;
      _loading = false;
      _copied = false;
    });
  }

  Future<void> _copy() async {
    if (_logs.trim().isEmpty) return;
    setState(() => _copied = true);
    try {
      await Clipboard.setData(ClipboardData(text: _logs));
    } catch (_) {}
  }

  Future<void> _clear() async {
    await widget.systemBridge.clearDebugLogs();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final maxWidth = (screen.width - 48).clamp(320.0, 720.0);
    final maxHeight = (screen.height - 140).clamp(220.0, 500.0);
    final empty = _logs.trim().isEmpty;

    return AlertDialog(
      backgroundColor: widget.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      title: Row(
        children: [
          Icon(Icons.article_outlined, color: widget.accent, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'DEBUG 日志',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
          if (_loading)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: widget.accent),
            )
          else
            IconButton(
              tooltip: '刷新',
              onPressed: _load,
              icon: Icon(Icons.refresh_rounded, color: widget.accent, size: 20),
            ),
        ],
      ),
      content: SizedBox(
        width: maxWidth,
        height: maxHeight,
        child: empty
            ? Center(
                child: Text(
                  _loading ? '正在读取日志…' : '暂无日志。请先开启 DEBUG 日志，再复现打开失败。',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_copied) ...[
                    Text(
                      '已复制 DEBUG 日志',
                      style: TextStyle(color: widget.accent, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _logs,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          height: 1.35,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('clear-debug-logs'),
          onPressed: _loading ? null : _clear,
          child: const Text('清空日志'),
        ),
        TextButton(
          key: const ValueKey('copy-debug-logs'),
          onPressed: _loading || empty ? null : _copy,
          child: const Text('复制日志'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
