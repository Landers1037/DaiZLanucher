import 'package:flutter/material.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class LauncherSettingsScope extends InheritedNotifier<LauncherSettingsController> {
  const LauncherSettingsScope({
    super.key,
    required LauncherSettingsController settings,
    required super.child,
  }) : super(notifier: settings);

  static LauncherSettingsController? maybeOf(
    BuildContext context, {
    bool listen = true,
  }) {
    if (listen) {
      return context
          .dependOnInheritedWidgetOfExactType<LauncherSettingsScope>()
          ?.notifier;
    }
    return context
        .getInheritedWidgetOfExactType<LauncherSettingsScope>()
        ?.notifier;
  }
}

bool reduceUiMotionOf(BuildContext context) {
  return LauncherSettingsScope.maybeOf(context, listen: false)?.reduceUiMotion ??
      false;
}

Future<T?> showLauncherDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) {
  return showDialog<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    traversalEdgeBehavior: traversalEdgeBehavior,
    fullscreenDialog: fullscreenDialog,
    requestFocus: requestFocus,
    animationStyle: reduceUiMotionOf(context)
        ? AnimationStyle.noAnimation
        : animationStyle,
  );
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showLauncherSnackBar(
  BuildContext context,
  SnackBar snackBar,
) {
  return ScaffoldMessenger.of(context).showSnackBar(
    snackBar,
    snackBarAnimationStyle:
        reduceUiMotionOf(context) ? AnimationStyle.noAnimation : null,
  );
}

class LauncherSwitchListTile extends StatelessWidget {
  const LauncherSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.activeTrackColor,
    this.contentPadding,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Color? activeTrackColor;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        LauncherSettingsScope.maybeOf(context)?.reduceUiMotion ?? false;
    if (!reduceMotion) {
      return SwitchListTile.adaptive(
        contentPadding: contentPadding,
        title: title,
        subtitle: subtitle,
        value: value,
        activeTrackColor: activeTrackColor,
        onChanged: onChanged,
      );
    }

    return ListTile(
      contentPadding: contentPadding,
      title: title,
      subtitle: subtitle,
      trailing: LauncherInstantSwitch(
        value: value,
        activeTrackColor: activeTrackColor,
        onChanged: onChanged,
      ),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

class LauncherInstantSwitch extends StatelessWidget {
  const LauncherInstantSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeTrackColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeTrackColor;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final accent = activeTrackColor ?? Theme.of(context).colorScheme.primary;
    final trackColor = !enabled
        ? Colors.white.withValues(alpha: 0.12)
        : value
            ? accent
            : Colors.white.withValues(alpha: 0.24);
    final thumbColor = !enabled
        ? Colors.white.withValues(alpha: 0.38)
        : Colors.white;

    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.55,
          child: Container(
            width: 52,
            height: 32,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: thumbColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
