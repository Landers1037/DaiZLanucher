import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/launcher_background.dart';

class AppLibraryPage extends StatefulWidget {
  const AppLibraryPage({
    super.key,
    required this.settings,
  });

  final LauncherSettingsController settings;

  @override
  State<AppLibraryPage> createState() => _AppLibraryPageState();
}

class _AppLibraryPageState extends State<AppLibraryPage> {
  final SystemBridge _systemBridge = SystemBridge();
  final TextEditingController _searchController = TextEditingController();

  List<InstalledAppItem> _allApps = const [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    setState(() => _loading = true);
    final apps = await _systemBridge.getInstalledApps();
    if (!mounted) return;
    setState(() {
      _allApps = apps;
      _loading = false;
    });
  }

  Future<void> _openApp(InstalledAppItem item) async {
    final ok = await _systemBridge.launchApp(item.packageName);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开 ${item.label}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final accent = s.themePreset.accent;
    final filtered = _query.trim().isEmpty
        ? _allApps
        : _allApps
            .where((a) =>
                a.label.toLowerCase().contains(_query.trim().toLowerCase()) ||
                a.packageName.toLowerCase().contains(_query.trim().toLowerCase()))
            .toList();

    return ClipRRect(
      borderRadius: BorderRadius.circular(s.cornerRadius),
      child: LauncherBackground(
        preset: s.appsBgPreset,
        customImagePath: s.appsBgImagePath,
        dimOpacity: s.bgDimOpacity,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              CarSurfaceCard(
                settings: s,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                alpha: 0.72,
                child: Row(
                  children: [
                    Icon(Icons.apps_rounded, color: accent),
                    const SizedBox(width: 10),
                    Text(
                      '全部应用 (${filtered.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: '搜索应用名称...',
                            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.48)),
                            prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Colors.white70),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 18, color: Colors.white70),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.08),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular((s.cornerRadius - 4).clamp(6.0, 24.0)),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      tooltip: '刷新应用列表',
                      onPressed: _loading ? null : _loadApps,
                      icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: accent))
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              _allApps.isEmpty ? '暂无可启动应用（需在 Android 真机/模拟器运行）' : '未找到匹配应用',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 15),
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final cols = (constraints.maxWidth / 128).floor().clamp(3, 7);
                              return GridView.builder(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12,
                                  childAspectRatio: 0.94,
                                ),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final app = filtered[index];
                                  return _AppTile(
                                    app: app,
                                    settings: s,
                                    onTap: () => _openApp(app),
                                  );
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({
    required this.app,
    required this.settings,
    required this.onTap,
  });

  final InstalledAppItem app;
  final LauncherSettingsController settings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);
    final hasIconFile = app.iconPath.isNotEmpty && File(app.iconPath).existsSync();

    return Material(
      color: settings.themePreset.surfaceCard.withValues(alpha: 0.66),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular((settings.cornerRadius - 4).clamp(6.0, 22.0)),
                child: hasIconFile
                    ? Image.file(
                        File(app.iconPath),
                        width: 52,
                        height: 52,
                        cacheWidth: 96,
                        cacheHeight: 96,
                        fit: BoxFit.cover,
                      )
                    : Icon(
                        Icons.android_rounded,
                        size: 48,
                        color: settings.themePreset.accent,
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                app.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
