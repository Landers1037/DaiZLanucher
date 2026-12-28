import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_surface_card.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/launcher_background.dart';

class AppLibraryPage extends StatefulWidget {
  const AppLibraryPage({
    super.key,
    required this.settings,
    this.isVisible = true,
  });

  final LauncherSettingsController settings;
  final bool isVisible;

  @override
  State<AppLibraryPage> createState() => _AppLibraryPageState();
}

class _AppLibraryPageState extends State<AppLibraryPage> {
  final SystemBridge _systemBridge = SystemBridge();
  final TextEditingController _searchController = TextEditingController();
  final PageController _pageController = PageController();

  List<InstalledAppItem> _allApps = const [];
  String _query = '';
  bool _loading = true;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _resetPage() {
    _currentPage = 0;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
  }

  Future<void> _loadApps() async {
    setState(() => _loading = true);
    final apps = await _systemBridge.getInstalledApps();
    if (!mounted) return;
    setState(() {
      _allApps = apps;
      _loading = false;
      _resetPage();
    });
  }

  void _goToPage(int page, int pageCount) {
    final target = page.clamp(0, pageCount - 1);
    setState(() => _currentPage = target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _openApp(InstalledAppItem item) async {
    final ok = await _systemBridge.launchApp(item.packageName);
    if (!ok && mounted) {
      showLauncherSnackBar(context,
        SnackBar(content: Text('无法打开 ${item.label}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final accent = s.theme.accent;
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
                                          setState(() {
                                            _query = '';
                                            _resetPage();
                                          });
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
                              onChanged: (v) => setState(() {
                                _query = v;
                                _resetPage();
                              }),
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
                              if (s.appLibraryLayout == AppLibraryLayoutMode.verticalScroll) {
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
                              }

                              const indicatorBarHeight = 34.0;
                              final gridHeight =
                                  (constraints.maxHeight - indicatorBarHeight - 8).clamp(88.0, double.infinity);
                              final rows = ((gridHeight + 10) / 96).floor().clamp(1, 4);
                              final pageSize = cols * rows;
                              final pageCount = (filtered.length / pageSize).ceil().clamp(1, 999);
                              final safePage = _currentPage.clamp(0, pageCount - 1);

                              final pageInnerWidth = (constraints.maxWidth - 12).clamp(120.0, double.infinity);
                              final tileWidth = (pageInnerWidth - (cols - 1) * 12) / cols;
                              final tileHeight = (gridHeight - (rows - 1) * 12) / rows;
                              final aspect = (tileWidth / tileHeight).clamp(0.85, 2.2);

                              return Column(
                                children: [
                                  Expanded(
                                    child: PageView.builder(
                                      controller: _pageController,
                                      itemCount: pageCount,
                                      onPageChanged: (p) => setState(() => _currentPage = p),
                                      itemBuilder: (context, pageIndex) {
                                        final start = pageIndex * pageSize;
                                        final end = (start + pageSize).clamp(0, filtered.length);
                                        final pageApps = filtered.sublist(start, end);
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          child: GridView.builder(
                                            physics: const NeverScrollableScrollPhysics(),
                                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: cols,
                                              mainAxisSpacing: 12,
                                              crossAxisSpacing: 12,
                                              childAspectRatio: aspect,
                                            ),
                                            itemCount: pageApps.length,
                                            itemBuilder: (context, index) {
                                              final app = pageApps[index];
                                              return _AppTile(
                                                app: app,
                                                settings: s,
                                                onTap: () => _openApp(app),
                                              );
                                            },
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    height: indicatorBarHeight,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          visualDensity: VisualDensity.compact,
                                          tooltip: '上一页',
                                          onPressed: safePage > 0
                                              ? () => _goToPage(safePage - 1, pageCount)
                                              : null,
                                          icon: Icon(
                                            Icons.chevron_left_rounded,
                                            color: safePage > 0
                                                ? Colors.white
                                                : Colors.white.withValues(alpha: 0.25),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: List.generate(pageCount, (i) {
                                                final active = i == safePage;
                                                return GestureDetector(
                                                  onTap: () => _goToPage(i, pageCount),
                                                  child: AnimatedContainer(
                                                    duration: const Duration(milliseconds: 180),
                                                    margin: const EdgeInsets.symmetric(horizontal: 4),
                                                    width: active ? 22 : 8,
                                                    height: 8,
                                                    decoration: BoxDecoration(
                                                      color: active
                                                          ? accent
                                                          : Colors.white.withValues(alpha: 0.28),
                                                      borderRadius: BorderRadius.circular(99),
                                                    ),
                                                  ),
                                                );
                                              }),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          '${safePage + 1} / $pageCount',
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.72),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          visualDensity: VisualDensity.compact,
                                          tooltip: '下一页',
                                          onPressed: safePage < pageCount - 1
                                              ? () => _goToPage(safePage + 1, pageCount)
                                              : null,
                                          icon: Icon(
                                            Icons.chevron_right_rounded,
                                            color: safePage < pageCount - 1
                                                ? Colors.white
                                                : Colors.white.withValues(alpha: 0.25),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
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
      color: settings.theme.surfaceCard.withValues(alpha: 0.66),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxHeight < 96;
            final iconSize = compact ? 36.0 : 52.0;
            return Container(
              padding: EdgeInsets.all(compact ? 6 : 10),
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
                            width: iconSize,
                            height: iconSize,
                            cacheWidth: 96,
                            cacheHeight: 96,
                            fit: BoxFit.cover,
                          )
                        : Icon(
                            Icons.android_rounded,
                            size: compact ? 34 : 48,
                            color: settings.theme.accent,
                          ),
                  ),
                  SizedBox(height: compact ? 4 : 8),
                  Text(
                    app.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 12 : 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
