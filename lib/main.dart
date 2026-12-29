import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:daiz_launcher/app/launcher_shell.dart';
import 'package:daiz_launcher/services/builtin_music_player.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final settings = LauncherSettingsController();
  await settings.load();
  await initBuiltinAudioService();

  runApp(DaiZLauncherApp(settings: settings));
}

class DaiZLauncherApp extends StatefulWidget {
  const DaiZLauncherApp({super.key, required this.settings});

  final LauncherSettingsController settings;

  @override
  State<DaiZLauncherApp> createState() => _DaiZLauncherAppState();
}

class _DaiZLauncherAppState extends State<DaiZLauncherApp> {
  final Map<int, ThemeData> _themeCache = {};
  late int _currentAccentKey;
  late bool _reduceUiMotion;
  late final Widget _homeShell;

  @override
  void initState() {
    super.initState();
    _currentAccentKey = widget.settings.theme.accent.toARGB32();
    _reduceUiMotion = widget.settings.reduceUiMotion;
    _homeShell = LauncherShell(settings: widget.settings);
    widget.settings.addListener(_onSettingsChanged);
  }

  @override
  void didUpdateWidget(covariant DaiZLauncherApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      oldWidget.settings.removeListener(_onSettingsChanged);
      widget.settings.addListener(_onSettingsChanged);
      _currentAccentKey = widget.settings.theme.accent.toARGB32();
      _reduceUiMotion = widget.settings.reduceUiMotion;
    }
  }

  void _onSettingsChanged() {
    final nextKey = widget.settings.theme.accent.toARGB32();
    final nextReduceUiMotion = widget.settings.reduceUiMotion;
    if ((nextKey != _currentAccentKey || nextReduceUiMotion != _reduceUiMotion) &&
        mounted) {
      setState(() {
        _currentAccentKey = nextKey;
        _reduceUiMotion = nextReduceUiMotion;
      });
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  ThemeData _themeForAccent(Color accent, {required bool reduceUiMotion}) {
    final key = Object.hash(accent.toARGB32(), reduceUiMotion);
    return _themeCache.putIfAbsent(key, () {
      if (_themeCache.length >= 16) {
        _themeCache.remove(_themeCache.keys.first);
      }
      final base = ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: Colors.black,
      );
      if (!reduceUiMotion) {
        return base;
      }
      const transparent = Colors.transparent;
      final noOverlay = WidgetStateProperty.all<Color?>(transparent);
      final noPressStyle = ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        overlayColor: noOverlay,
      );
      return base.copyWith(
        splashFactory: NoSplash.splashFactory,
        splashColor: transparent,
        highlightColor: transparent,
        hoverColor: transparent,
        focusColor: transparent,
        textButtonTheme: TextButtonThemeData(style: noPressStyle),
        elevatedButtonTheme: ElevatedButtonThemeData(style: noPressStyle),
        filledButtonTheme: FilledButtonThemeData(style: noPressStyle),
        outlinedButtonTheme: OutlinedButtonThemeData(style: noPressStyle),
        iconButtonTheme: IconButtonThemeData(style: noPressStyle),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DaiZLauncher',
      debugShowCheckedModeBanner: false,
      theme: _themeForAccent(
        widget.settings.theme.accent,
        reduceUiMotion: widget.settings.reduceUiMotion,
      ),
      builder: (context, child) {
        return LauncherSettingsScope(
          settings: widget.settings,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: _homeShell,
    );
  }
}
