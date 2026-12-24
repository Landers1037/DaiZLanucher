import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:daiz_launcher/app/launcher_shell.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final settings = LauncherSettingsController();
  await settings.load();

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
  late final Widget _homeShell;

  @override
  void initState() {
    super.initState();
    _currentAccentKey = widget.settings.theme.accent.toARGB32();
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
    }
  }

  void _onSettingsChanged() {
    final nextKey = widget.settings.theme.accent.toARGB32();
    if (nextKey != _currentAccentKey && mounted) {
      setState(() {
        _currentAccentKey = nextKey;
      });
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  ThemeData _themeForAccent(Color accent) {
    final key = accent.toARGB32();
    return _themeCache.putIfAbsent(key, () {
      if (_themeCache.length >= 16) {
        _themeCache.remove(_themeCache.keys.first);
      }
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: Colors.black,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DaiZLauncher',
      debugShowCheckedModeBanner: false,
      theme: _themeForAccent(widget.settings.theme.accent),
      home: _homeShell,
    );
  }
}
