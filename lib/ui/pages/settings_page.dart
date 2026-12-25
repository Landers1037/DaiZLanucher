import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/clock_wallpaper.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/theme_color_picker.dart';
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

class _SettingsPageState extends State<SettingsPage> {
  final SystemBridge _systemBridge = SystemBridge();
  final MediaBridge _mediaBridge = MediaBridge();
  late final TextEditingController _customExtraKeysController;
  Timer? _deferredInfoTimer;
  DateTime? _lastDiagnosticsLoadedAt;
  SystemMemoryInfo? _memoryInfo;
  MediaDiagnostics? _mediaDiagnostics;
  bool _hasAudioPermission = false;

  @override
  void initState() {
    super.initState();
    _customExtraKeysController = TextEditingController(
      text: widget.settings.customArtworkExtraKeysText,
    );
    if (widget.isVisible) {
      _scheduleDeferredInfoLoad();
    }
  }

  @override
  void dispose() {
    _deferredInfoTimer?.cancel();
    _customExtraKeysController.dispose();
    super.dispose();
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
        final last = _lastDiagnosticsLoadedAt;
        if (last == null ||
            DateTime.now().difference(last) >= const Duration(seconds: 10)) {
          _loadMediaDiagnostics();
        }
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

  Future<void> _requestAudioPermission() async {
    final granted = await _mediaBridge.requestAudioPermission();
    if (!mounted) return;
    setState(() => _hasAudioPermission = granted);
    ScaffoldMessenger.of(context).showSnackBar(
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存封面扩展字段配置')),
    );
  }

  Future<void> _showMediaDiagnosticsDialog() async {
    await _loadMediaDiagnostics();
    if (!mounted) return;
    await showDialog<void>(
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已更新左侧时钟壁纸')),
    );
  }

  Future<void> _pickCustomGlb() async {
    final path = await _systemBridge.pickGlbModel();
    if (path == null || !mounted) return;
    await widget.settings.setCustomModelPath(path);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已导入自定义 .glb 车模，切回主页即可查看')),
      );
    }
  }

  Future<void> _showDockBadgeDialog() async {
    final result = await showDialog<String>(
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
    final selected = await showDialog<CityPreset>(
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

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final preset = s.theme;
    final accent = preset.accent;

    final items = <WidgetBuilder>[
      (_) => _buildHeader(s, accent),
      (_) => _buildDefaultEntryCard(s, accent),
      (_) => _buildThemeAndCornerCard(s, accent),
      (_) => _buildWeatherCard(s, accent),
      (_) => _buildAppLibraryLayoutCard(s, accent),
      (_) => _buildPerformanceCard(s, accent),
      (_) => _buildBackgroundSettingsCard(s, accent),
      (_) => _buildClockWallpaperSettingsCard(s, accent),
      (_) => _buildHomeCarModelSettingsCard(s, accent),
      (_) => _buildArtworkSettingsCard(s, accent),
      (_) => _buildMediaDiagnosticsCard(s, accent),
    ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s.cornerRadius),
        color: preset.surfaceBase,
      ),
      child: ListView.separated(
        padding: const EdgeInsets.all(18),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, index) => _KeepAliveSettingsItem(
          builder: items[index],
        ),
      ),
    );
  }

  Widget _buildHeader(LauncherSettingsController s, Color accent) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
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
      ),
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
          SwitchListTile.adaptive(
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
          SwitchListTile.adaptive(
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
          SwitchListTile.adaptive(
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
            SwitchListTile.adaptive(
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
                ScaffoldMessenger.of(context).showSnackBar(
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
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('使用 2D 车辆展示', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              '开启后主页固定显示流线型 2D 车身与边缘跑马灯，方便在支持 3D 的设备上调试',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12),
            ),
            value: s.forceCar2dDisplay,
            activeTrackColor: accent,
            onChanged: (v) => s.setForceCar2dDisplay(v),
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
            '选择主页右下角展示的卡片，默认保持当前快捷APP入口',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: HomeBottomCardMode.values.map((mode) {
              final selected = mode == s.homeBottomCardMode;
              final isLast = mode == HomeBottomCardMode.values.last;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 10),
                  child: InkWell(
                    key: ValueKey('home-card-mode-${mode.key}'),
                    onTap: () => s.setHomeBottomCardMode(mode),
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
                            switch (mode) {
                              HomeBottomCardMode.quickApps => Icons.apps_rounded,
                              HomeBottomCardMode.musicCard => Icons.album_rounded,
                            },
                            color: selected ? accent : Colors.white60,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            mode.label,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                              fontSize: 14,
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
        ],
      ),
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
            '当默认封面设为「唱片机」时生效；设为「大（全宽）」时将在播放器上方占满宽度居中显示',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: TurntableCoverSize.values.map((sizeOption) {
              final selected = sizeOption == s.turntableCoverSize;
              final isLast = sizeOption == TurntableCoverSize.values.last;
              final enabled = s.musicPlayerStyle == MusicPlayerStyle.vinyl &&
                  s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable;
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
                    s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable;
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
                      s.defaultArtworkStyle == DefaultArtworkStyle.vinylTurntable;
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
}

class _KeepAliveSettingsItem extends StatefulWidget {
  const _KeepAliveSettingsItem({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_KeepAliveSettingsItem> createState() => _KeepAliveSettingsItemState();
}

class _KeepAliveSettingsItemState extends State<_KeepAliveSettingsItem>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(child: widget.builder(context));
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
    ScaffoldMessenger.of(context).showSnackBar(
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
