import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class CarSurfaceCard extends StatelessWidget {
  const CarSurfaceCard({
    super.key,
    required this.settings,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.alpha = 0.72,
    this.borderAlpha = 0.14,
    this.enableBlur = true,
    this.clipBehavior = Clip.antiAlias,
  });

  final LauncherSettingsController settings;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double alpha;
  final double borderAlpha;
  final bool enableBlur;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(settings.cornerRadius);
    final preset = settings.theme;

    final cardContent = Material(
      color: preset.surfaceCard.withValues(alpha: alpha),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: Colors.white.withValues(alpha: borderAlpha),
          width: 1,
        ),
      ),
      clipBehavior: clipBehavior,
      child: Padding(
        padding: padding,
        child: child,
      ),
    );

    if (!enableBlur || !settings.enableBlurEffects) {
      return cardContent;
    }

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: cardContent,
      ),
    );
  }
}
