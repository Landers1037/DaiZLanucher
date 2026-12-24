import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

/// 桌面左侧时钟组件壁纸：优先自定义图，否则使用当前内置壁纸，并以 cover 铺满。
class ClockWallpaperBackdrop extends StatelessWidget {
  const ClockWallpaperBackdrop({
    super.key,
    required this.settings,
    this.cacheWidth = 960,
    this.filterQuality = FilterQuality.medium,
  });

  final LauncherSettingsController settings;
  final int cacheWidth;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    final customPath = settings.clockWallpaperPath;
    final hasCustomFile = customPath != null &&
        customPath.isNotEmpty &&
        File(customPath).existsSync();

    if (hasCustomFile) {
      return Image.file(
        File(customPath),
        key: const ValueKey('clock-wallpaper-custom'),
        fit: BoxFit.cover,
        alignment: Alignment.center,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: cacheWidth,
        filterQuality: filterQuality,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _builtinWallpaper(),
      );
    }
    return _builtinWallpaper();
  }

  Widget _builtinWallpaper() {
    final builtin = settings.clockBuiltinWallpaper;
    return Image.asset(
      builtin.assetPath,
      key: ValueKey(
        builtin.key == ClockBuiltinWallpaper.defaultWallpaper.key
            ? 'clock-wallpaper-default'
            : 'clock-wallpaper-builtin',
      ),
      fit: BoxFit.cover,
      alignment: Alignment.center,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: cacheWidth,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF87CEEB)),
    );
  }
}

class ClockWallpaperCard extends StatelessWidget {
  const ClockWallpaperCard({
    super.key,
    required this.settings,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final LauncherSettingsController settings;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);

    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: Colors.white.withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClockWallpaperBackdrop(settings: settings),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xA6000000),
                  Color(0x8A000000),
                  Color(0xB3000000),
                ],
              ),
            ),
          ),
          Padding(
            padding: padding,
            child: child,
          ),
        ],
      ),
    );
  }
}

class ClockBuiltinWallpaperThumb extends StatelessWidget {
  const ClockBuiltinWallpaperThumb({
    super.key,
    required this.wallpaper,
    required this.selected,
    required this.accent,
    required this.radius,
    required this.onTap,
    this.width = 92,
    this.height = 124,
  });

  final ClockBuiltinWallpaper wallpaper;
  final bool selected;
  final Color accent;
  final double radius;
  final VoidCallback onTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final displayWidth = width.isFinite ? width : 168.0;
    final decodeWidth = (displayWidth * dpr).round().clamp(64, 240);

    return InkWell(
      key: ValueKey('clock-builtin-${wallpaper.key}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: width.isFinite ? width : null,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.18),
                  width: selected ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                wallpaper.assetPath,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                filterQuality: FilterQuality.low,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              wallpaper.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? accent : Colors.white.withValues(alpha: 0.82),
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showClockWallpaperPickerDialog({
  required BuildContext context,
  required LauncherSettingsController settings,
  required Future<void> Function() onPickLocalImage,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final accent = settings.theme.accent;
          return AlertDialog(
            backgroundColor: settings.theme.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(settings.cornerRadius),
            ),
            title: const Text('切换时钟壁纸', style: TextStyle(color: Colors.white)),
            content: SizedBox(
              width: 560,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '内置壁纸',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                    children: ClockBuiltinWallpaper.values.map((wallpaper) {
                      final selected = !settings.hasCustomClockWallpaper &&
                          settings.clockBuiltinWallpaper.key == wallpaper.key;
                      return ClockBuiltinWallpaperThumb(
                        wallpaper: wallpaper,
                        selected: selected,
                        accent: accent,
                        radius: (settings.cornerRadius - 4).clamp(6.0, 18.0),
                        width: double.infinity,
                        height: 118,
                        onTap: () => settings.setClockBuiltinWallpaper(wallpaper),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              if (!settings.isDefaultClockWallpaper)
                TextButton(
                  onPressed: () => settings.restoreDefaultClockWallpaper(),
                  child: const Text('恢复默认'),
                ),
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await onPickLocalImage();
                },
                child: Text('从本机相册选图', style: TextStyle(color: accent)),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('完成'),
              ),
            ],
          );
        },
      );
    },
  );
}
