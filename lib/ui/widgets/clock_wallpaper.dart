import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';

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
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final fixedWidth = width != null && width!.isFinite ? width : null;

    Widget buildImage(double resolvedWidth) {
      final decodeWidth = (resolvedWidth * dpr).round().clamp(64, 240);
      return Container(
        width: double.infinity,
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
      );
    }

    return InkWell(
      key: ValueKey('clock-builtin-${wallpaper.key}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: fixedWidth,
        child: Column(
          mainAxisSize: height == null ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (height == null)
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final resolved = constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : 168.0;
                    return buildImage(resolved);
                  },
                ),
              )
            else
              buildImage(fixedWidth ?? 168.0),
            const SizedBox(height: 6),
            Text(
              wallpaper.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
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
  return showLauncherDialog<void>(
    context: context,
    builder: (dialogContext) => _ClockWallpaperPickerDialog(
      settings: settings,
      onPickLocalImage: onPickLocalImage,
    ),
  );
}

class _ClockWallpaperPickerDialog extends StatefulWidget {
  const _ClockWallpaperPickerDialog({
    required this.settings,
    required this.onPickLocalImage,
  });

  final LauncherSettingsController settings;
  final Future<void> Function() onPickLocalImage;

  @override
  State<_ClockWallpaperPickerDialog> createState() =>
      _ClockWallpaperPickerDialogState();
}

class _ClockWallpaperPickerDialogState
    extends State<_ClockWallpaperPickerDialog> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final dialogWidth = (screen.width - 72).clamp(280.0, 560.0);
    final maxContentHeight = (screen.height - 200).clamp(140.0, 420.0);
    final crossAxisCount = dialogWidth < 360 ? 2 : 3;

    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final s = widget.settings;
        final accent = s.theme.accent;
        return AlertDialog(
          backgroundColor: s.theme.surfaceCard,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(s.cornerRadius),
          ),
          title: const Text('切换时钟壁纸', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: dialogWidth,
            height: maxContentHeight,
            child: Column(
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
                Expanded(
                  child: Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: GridView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.only(right: 6),
                      itemCount: ClockBuiltinWallpaper.values.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.98,
                      ),
                      itemBuilder: (context, index) {
                        final wallpaper = ClockBuiltinWallpaper.values[index];
                        final selected = !s.hasCustomClockWallpaper &&
                            s.clockBuiltinWallpaper.key == wallpaper.key;
                        return ClockBuiltinWallpaperThumb(
                          wallpaper: wallpaper,
                          selected: selected,
                          accent: accent,
                          radius: (s.cornerRadius - 4).clamp(6.0, 18.0),
                          width: null,
                          height: null,
                          onTap: () => s.setClockBuiltinWallpaper(wallpaper),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (!s.isDefaultClockWallpaper)
              TextButton(
                onPressed: () => s.restoreDefaultClockWallpaper(),
                child: const Text('恢复默认'),
              ),
            TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await widget.onPickLocalImage();
              },
              child: Text('从本机相册选图', style: TextStyle(color: accent)),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('完成'),
            ),
          ],
        );
      },
    );
  }
}
