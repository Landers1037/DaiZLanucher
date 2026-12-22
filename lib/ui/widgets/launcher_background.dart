import 'dart:io';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class LauncherBackground extends StatelessWidget {
  const LauncherBackground({
    super.key,
    required this.preset,
    required this.dimOpacity,
    this.customImagePath,
    this.child,
  });

  final BackgroundPreset preset;
  final String? customImagePath;
  final double dimOpacity;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final hasCustomFile =
        preset == BackgroundPreset.customImage &&
        customImagePath != null &&
        customImagePath!.isNotEmpty &&
        File(customImagePath!).existsSync();

    return Stack(
      fit: StackFit.expand,
      children: [
        if (hasCustomFile)
          Image.file(
            File(customImagePath!),
            fit: BoxFit.cover,
            cacheWidth: 1280,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => _GradientBackdrop(colors: preset.gradientColors),
          )
        else
          _GradientBackdrop(colors: preset.gradientColors),
        if (dimOpacity > 0)
          ColoredBox(
            color: Colors.black.withValues(alpha: dimOpacity),
          ),
        ?child,
      ],
    );
  }
}

class _GradientBackdrop extends StatelessWidget {
  const _GradientBackdrop({required this.colors});

  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
      ),
    );
  }
}
