import 'dart:async';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

enum LauncherTab {
  home,
  dashboard,
  settings,
  apps,
}

class LeftDock extends StatefulWidget {
  const LeftDock({
    super.key,
    required this.settings,
    required this.activeTab,
    required this.onSelectTab,
    required this.onOpenSystemSettings,
  });

  final LauncherSettingsController settings;
  final LauncherTab activeTab;
  final ValueChanged<LauncherTab> onSelectTab;
  final VoidCallback onOpenSystemSettings;

  @override
  State<LeftDock> createState() => _LeftDockState();
}

class _LeftDockState extends State<LeftDock> {
  late Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  String _formatClock() {
    final h = widget.settings.use24Hour
        ? _now.hour
        : (_now.hour % 12 == 0 ? 12 : _now.hour % 12);
    return '${h.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final preset = widget.settings.theme;
    final radius = widget.settings.cornerRadius;

    return Container(
      width: 90,
      margin: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: preset.surfaceBase.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          Text(
            _formatClock(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: preset.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  widget.settings.dockBadgeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 310;
                return Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(
                      child: _DockButton(
                        key: const ValueKey('dock-tab-home'),
                        icon: Icons.directions_car_filled_rounded,
                        label: '主页',
                        selected: widget.activeTab == LauncherTab.home,
                        accent: preset.accent,
                        radius: (radius - 4).clamp(6.0, 24.0),
                        compact: compact,
                        onTap: () => widget.onSelectTab(LauncherTab.home),
                      ),
                    ),
                    Flexible(
                      child: _DockButton(
                        key: const ValueKey('dock-tab-dashboard'),
                        icon: Icons.dashboard_rounded,
                        label: '桌面',
                        selected: widget.activeTab == LauncherTab.dashboard,
                        accent: preset.accent,
                        radius: (radius - 4).clamp(6.0, 24.0),
                        compact: compact,
                        onTap: () => widget.onSelectTab(LauncherTab.dashboard),
                      ),
                    ),
                    Flexible(
                      child: _DockButton(
                        key: const ValueKey('dock-tab-settings'),
                        icon: Icons.tune_rounded,
                        label: '设置',
                        selected: widget.activeTab == LauncherTab.settings,
                        accent: preset.accent,
                        radius: (radius - 4).clamp(6.0, 24.0),
                        compact: compact,
                        onTap: () => widget.onSelectTab(LauncherTab.settings),
                      ),
                    ),
                    Flexible(
                      child: _DockButton(
                        icon: Icons.settings_applications_rounded,
                        label: '系统',
                        selected: false,
                        accent: preset.accent,
                        radius: (radius - 4).clamp(6.0, 24.0),
                        compact: compact,
                        onTap: widget.onOpenSystemSettings,
                      ),
                    ),
                    Flexible(
                      child: _DockButton(
                        key: const ValueKey('dock-tab-apps'),
                        icon: Icons.apps_rounded,
                        label: '应用库',
                        selected: widget.activeTab == LauncherTab.apps,
                        accent: preset.accent,
                        radius: (radius - 4).clamp(6.0, 24.0),
                        compact: compact,
                        onTap: () => widget.onSelectTab(LauncherTab.apps),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.radius,
    required this.compact,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final double radius;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent.withValues(alpha: 0.22) : Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: selected
                ? Border.all(color: accent.withValues(alpha: 0.7), width: 1.2)
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: compact ? 20 : 24,
                  color: selected ? accent : Colors.white.withValues(alpha: 0.82),
                ),
                SizedBox(height: compact ? 2 : 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: compact ? 10 : 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? Colors.white : Colors.white.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
