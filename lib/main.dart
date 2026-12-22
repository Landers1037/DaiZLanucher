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

class DaiZLauncherApp extends StatelessWidget {
  const DaiZLauncherApp({super.key, required this.settings});

  final LauncherSettingsController settings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final preset = settings.themePreset;
        return MaterialApp(
          title: 'DaiZLauncher',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: preset.accent,
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: Colors.black,
          ),
          home: LauncherShell(settings: settings),
        );
      },
    );
  }
}
