import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daiz_launcher/main.dart';
import 'package:daiz_launcher/music/builtin_music_nav.dart';
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/music/music_play_mode.dart';
import 'package:daiz_launcher/services/music_cache_store.dart';
import 'package:daiz_launcher/services/music_history_store.dart';
import 'package:daiz_launcher/services/music_playlist_store.dart';
import 'package:daiz_launcher/services/music_url_resolver.dart';
import 'package:daiz_launcher/services/native_bridge.dart';
import 'package:daiz_launcher/services/weather_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';
import 'package:daiz_launcher/ui/widgets/car_2d_silhouette.dart';
import 'package:daiz_launcher/ui/widgets/launcher_ui.dart';
import 'package:daiz_launcher/ui/widgets/music_spectrum_bar.dart';
import 'package:daiz_launcher/ui/widgets/vehicle_status_icons.dart';
import 'package:daiz_launcher/ui/widgets/vinyl_turntable_cover.dart';

Finder settingsPageScrollable() {
  return find
      .descendant(
        of: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith('settings-tab-scroll-');
        }),
        matching: find.byType(Scrollable),
      )
      .first;
}

Future<void> openSettingsTab(WidgetTester tester, String tabKey) async {
  final tabFinder = find.byKey(ValueKey(tabKey));
  await tester.ensureVisible(tabFinder);
  await tester.pump();
  await tester.tap(tabFinder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('LauncherSettingsController tests', () {
    test('loads defaults and persists settings changes', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      expect(controller.themePreset, LauncherThemePreset.hyperBlue);
      expect(controller.useCustomTheme, isFalse);
      expect(controller.theme.accent, LauncherThemePreset.hyperBlue.accent);
      expect(controller.cornerRadius, 18.0);
      expect(controller.showWeather, isTrue);
      expect(controller.performanceTier, PerformanceTier.medium);
      expect(controller.reduceUiMotion, isFalse);
      expect(controller.appLibraryLayout, AppLibraryLayoutMode.verticalScroll);
      expect(controller.homeShowQuickApps, isTrue);
      expect(controller.homeShowMusicCard, isFalse);
      expect(controller.homeShowVehicleCard, isFalse);
      expect(
        controller.homeQuickApps.map((app) => app.label).toList(),
        ['高德地图', '酷我音乐', '分屏桌面'],
      );
      expect(controller.defaultEntryPage, DefaultEntryPage.home);
      expect(controller.homeCarModel, HomeCarModel.tiguan2014);
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.sedan);
      expect(controller.homeCar2dPalette, HomeCar2dPalette.followTheme);
      expect(controller.forceCar2dDisplay, isFalse);
      expect(controller.diagHttpServerEnabled, isFalse);
      expect(controller.debugLogEnabled, isFalse);
      expect(controller.carInfoRefreshIntervalMs, 2000);
      expect(controller.dockBadgeText, 'CAR');
      expect(controller.clockWallpaperPath, isNull);
      expect(controller.hasCustomClockWallpaper, isFalse);
      expect(controller.clockBuiltinWallpaper.key, ClockBuiltinWallpaper.defaultWallpaper.key);
      expect(controller.isDefaultClockWallpaper, isTrue);
      expect(controller.clockFontSize, LauncherSettingsController.defaultClockFontSize);
      expect(controller.clockFontWeight, LauncherSettingsController.defaultClockFontWeight);
      expect(controller.homeClockFontSize, LauncherSettingsController.defaultHomeClockFontSize);
      expect(controller.homeClockFontWeight, LauncherSettingsController.defaultHomeClockFontWeight);
      expect(controller.artworkFetchSource, MediaArtworkSource.auto);
      expect(controller.customArtworkExtraKeys, isEmpty);
      expect(controller.defaultArtworkStyle, DefaultArtworkStyle.vinylTurntable);
      expect(controller.turntableCoverSize, TurntableCoverSize.compact);
      expect(controller.turntableColorPreset, VinylTurntablePreset.pearlWhite);
      expect(controller.useCustomTurntableColor, isFalse);
      expect(controller.turntableDiscColor, VinylTurntablePreset.pearlWhite.discColor);
      expect(controller.musicSource, MusicSource.kuwo);
      expect(controller.useBuiltinMusic, isFalse);
      expect(controller.lxDownloadProxy, LxDownloadProxy.ghProxyOrg);
      expect(controller.musicPlayerStyle, MusicPlayerStyle.vinyl);
      expect(controller.vinylArtworkStyle, VinylArtworkDisplayStyle.standard);
      expect(controller.showSpectrumCover, isFalse);
      expect(controller.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.none);
      expect(controller.spectrumBackgroundBlurEnabled, isTrue);
      expect(controller.spectrumColorPreset, SpectrumColorPreset.followTheme);
      expect(controller.useCustomSpectrumColor, isFalse);
      expect(controller.spectrumColorMode, SpectrumColorMode.gradient);

      await controller.setThemePreset(LauncherThemePreset.amberGold);
      await controller.setCornerRadius(24.0);
      await controller.setShowWeather(false);
      await controller.setWeatherFormat(WeatherDisplayFormat.detailed);
      await controller.setWeatherCity('成都', 30.5728, 104.0668);
      await controller.setPerformanceTier(PerformanceTier.low);
      await controller.setHomeBackground(BackgroundPreset.deepNight);
      await controller.setAppsBackground(BackgroundPreset.emeraldForest);
      await controller.setAppLibraryLayout(AppLibraryLayoutMode.horizontalPaged);
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await controller.setHomeQuickApps(const [
        HomeQuickApp(packageName: 'com.example.navi', label: '导航'),
        HomeQuickApp.dashboard,
      ]);
      await controller.setDefaultEntryPage(DefaultEntryPage.apps);
      await controller.setHomeCarModel(HomeCarModel.porsche911Turbo2002);
      await controller.setHomeCar2dSilhouette(HomeCar2dSilhouette.sports);
      await controller.setHomeCar2dPalette(HomeCar2dPalette.crimsonSport);
      await controller.setForceCar2dDisplay(true);
      await controller.setDiagHttpServerEnabled(true);
      await controller.setDebugLogEnabled(true);
      await controller.setCarInfoRefreshIntervalMs(5000);
      await controller.setDockBadgeText('TIGUAN');
      await controller.setClockWallpaperPath('/tmp/clock_wallpaper.jpg');
      await controller.setClockFontSize(80);
      await controller.setClockFontWeight(600);
      await controller.setHomeClockFontSize(72);
      await controller.setHomeClockFontWeight(700);
      await controller.setArtworkFetchSource(MediaArtworkSource.notificationRemoteViews);
      await controller.setCustomArtworkExtraKeys('play_music_pic, cover_url; play_music_pic');
      await controller.setDefaultArtworkStyle(DefaultArtworkStyle.classicIcon);
      await controller.setTurntableCoverSize(TurntableCoverSize.large);
      await controller.setTurntableColorPreset(VinylTurntablePreset.obsidianBlack);
      await controller.setMusicPlayerStyle(MusicPlayerStyle.spectrum);
      await controller.setVinylArtworkStyle(VinylArtworkDisplayStyle.fullscreen);
      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.standard);
      await controller.setSpectrumBackgroundBlurEnabled(false);
      await controller.setSpectrumColorPreset(SpectrumColorPreset.neonCyanPurple);
      await controller.setMusicSource(MusicSource.builtin);
      await controller.setLxDownloadProxy(LxDownloadProxy.ghpCi);

      final reloaded = LauncherSettingsController();
      await reloaded.load();
      expect(reloaded.themePreset, LauncherThemePreset.amberGold);
      expect(reloaded.useCustomTheme, isFalse);
      expect(reloaded.theme.accent, LauncherThemePreset.amberGold.accent);
      expect(reloaded.cornerRadius, 24.0);
      expect(reloaded.showWeather, isFalse);
      expect(reloaded.weatherFormat, WeatherDisplayFormat.detailed);
      expect(reloaded.weatherCity, '成都');
      expect(reloaded.performanceTier, PerformanceTier.low);
      expect(reloaded.enableBlurEffects, isFalse);
      expect(reloaded.reduceUiMotion, isTrue);
      expect(reloaded.homeBgPreset, BackgroundPreset.deepNight);
      expect(reloaded.appsBgPreset, BackgroundPreset.emeraldForest);
      expect(reloaded.appLibraryLayout, AppLibraryLayoutMode.horizontalPaged);
      expect(reloaded.homeShowQuickApps, isTrue);
      expect(reloaded.homeShowMusicCard, isTrue);
      expect(reloaded.homeShowVehicleCard, isFalse);
      expect(
        reloaded.homeQuickApps.map((app) => '${app.packageName}:${app.label}').toList(),
        ['com.example.navi:导航', 'internal.dashboard:分屏桌面'],
      );
      expect(reloaded.defaultEntryPage, DefaultEntryPage.apps);
      expect(reloaded.homeCarModel, HomeCarModel.porsche911Turbo2002);
      expect(reloaded.homeCar2dSilhouette, HomeCar2dSilhouette.sports);
      expect(reloaded.homeCar2dPalette, HomeCar2dPalette.crimsonSport);
      expect(reloaded.forceCar2dDisplay, isTrue);
      expect(reloaded.diagHttpServerEnabled, isTrue);
      expect(reloaded.debugLogEnabled, isTrue);
      expect(reloaded.carInfoRefreshIntervalMs, 5000);
      expect(reloaded.dockBadgeText, 'TIGUAN');
      expect(reloaded.clockWallpaperPath, '/tmp/clock_wallpaper.jpg');
      expect(reloaded.hasCustomClockWallpaper, isTrue);
      expect(reloaded.clockFontSize, 80);
      expect(reloaded.clockFontWeight, 600);
      expect(reloaded.homeClockFontSize, 72);
      expect(reloaded.homeClockFontWeight, 700);
      expect(reloaded.artworkFetchSource, MediaArtworkSource.notificationRemoteViews);
      expect(reloaded.customArtworkExtraKeys, ['play_music_pic', 'cover_url']);
      expect(reloaded.defaultArtworkStyle, DefaultArtworkStyle.classicIcon);
      expect(reloaded.turntableCoverSize, TurntableCoverSize.large);
      expect(reloaded.turntableColorPreset, VinylTurntablePreset.obsidianBlack);
      expect(reloaded.useCustomTurntableColor, isFalse);
      expect(reloaded.musicSource, MusicSource.builtin);
      expect(reloaded.useBuiltinMusic, isTrue);
      expect(reloaded.lxDownloadProxy, LxDownloadProxy.ghpCi);
      expect(reloaded.musicPlayerStyle, MusicPlayerStyle.spectrum);
      expect(reloaded.vinylArtworkStyle, VinylArtworkDisplayStyle.fullscreen);
      await reloaded.setVinylArtworkStyle(VinylArtworkDisplayStyle.immersive);
      final immersiveReloaded = LauncherSettingsController();
      await immersiveReloaded.load();
      expect(immersiveReloaded.vinylArtworkStyle, VinylArtworkDisplayStyle.immersive);
      expect(reloaded.showSpectrumCover, isTrue);
      expect(reloaded.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.standard);
      expect(reloaded.spectrumBackgroundBlurEnabled, isFalse);
      expect(reloaded.spectrumColorPreset, SpectrumColorPreset.neonCyanPurple);
      expect(reloaded.useCustomSpectrumColor, isFalse);
      expect(reloaded.spectrumColorMode, SpectrumColorMode.gradient);
      expect(reloaded.spectrumPrimaryColor, SpectrumColorPreset.neonCyanPurple.primaryColor);
      expect(reloaded.spectrumSecondaryColor, SpectrumColorPreset.neonCyanPurple.secondaryColor);

      await reloaded.setCustomTurntableColors(
        discColor: const Color(0xFFFF6B6B),
        baseColor: const Color(0xFF3B1D24),
      );
      final customTurntableReloaded = LauncherSettingsController();
      await customTurntableReloaded.load();
      expect(customTurntableReloaded.useCustomTurntableColor, isTrue);
      expect(customTurntableReloaded.turntableDiscColor, const Color(0xFFFF6B6B));
      expect(customTurntableReloaded.turntableBaseColor, const Color(0xFF3B1D24));

      await reloaded.setCustomSpectrumColors(
        mode: SpectrumColorMode.solid,
        primaryColor: const Color(0xFF22D3EE),
      );
      final customSpectrumReloaded = LauncherSettingsController();
      await customSpectrumReloaded.load();
      expect(customSpectrumReloaded.useCustomSpectrumColor, isTrue);
      expect(customSpectrumReloaded.spectrumColorMode, SpectrumColorMode.solid);
      expect(customSpectrumReloaded.spectrumPrimaryColor, const Color(0xFF22D3EE));
      expect(customSpectrumReloaded.spectrumSecondaryColor, const Color(0xFF22D3EE));

      await customSpectrumReloaded.setCustomSpectrumColors(
        mode: SpectrumColorMode.gradient,
        primaryColor: const Color(0xFFF59E0B),
        secondaryColor: const Color(0xFFFB7185),
      );
      final gradientSpectrumReloaded = LauncherSettingsController();
      await gradientSpectrumReloaded.load();
      expect(gradientSpectrumReloaded.spectrumColorMode, SpectrumColorMode.gradient);
      expect(gradientSpectrumReloaded.spectrumPrimaryColor, const Color(0xFFF59E0B));
      expect(gradientSpectrumReloaded.spectrumSecondaryColor, const Color(0xFFFB7185));

      await reloaded.setClockBuiltinWallpaper(ClockBuiltinWallpaper.fromKey('pool'));
      final builtinReloaded = LauncherSettingsController();
      await builtinReloaded.load();
      expect(builtinReloaded.clockWallpaperPath, isNull);
      expect(builtinReloaded.hasCustomClockWallpaper, isFalse);
      expect(builtinReloaded.clockBuiltinWallpaper.key, 'pool');
      expect(builtinReloaded.clockBuiltinWallpaperAsset, 'assets/wallpaper/5.jpeg');

      await builtinReloaded.restoreDefaultClockWallpaper();
      expect(builtinReloaded.clockWallpaperPath, isNull);
      expect(builtinReloaded.hasCustomClockWallpaper, isFalse);
      expect(builtinReloaded.isDefaultClockWallpaper, isTrue);
    });

    test('migrates exclusive home card mode and caps custom quick apps at 4', () async {
      SharedPreferences.setMockInitialValues({
        'home_bottom_card_mode': 'vehicle_card',
      });
      final migrated = LauncherSettingsController();
      await migrated.load();
      expect(migrated.homeShowQuickApps, isFalse);
      expect(migrated.homeShowMusicCard, isFalse);
      expect(migrated.homeShowVehicleCard, isTrue);

      await migrated.setHomeCardVisible(HomeBottomCardMode.quickApps, true);
      await migrated.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      expect(migrated.homeShowQuickApps, isTrue);
      expect(migrated.homeShowMusicCard, isTrue);
      expect(migrated.homeShowVehicleCard, isTrue);

      final added = await migrated.addHomeQuickApp(
        const HomeQuickApp(packageName: 'com.example.one', label: '应用一'),
      );
      expect(added, isTrue);
      await migrated.setHomeQuickApps(const [
        HomeQuickApp(packageName: 'com.example.one', label: '应用一'),
        HomeQuickApp(packageName: 'com.example.two', label: '应用二'),
        HomeQuickApp(packageName: 'com.example.three', label: '应用三'),
        HomeQuickApp(packageName: 'com.example.four', label: '应用四'),
        HomeQuickApp(packageName: 'com.example.five', label: '应用五'),
      ]);
      expect(migrated.homeQuickApps.length, 4);
      expect(
        await migrated.addHomeQuickApp(
          const HomeQuickApp(packageName: 'com.example.five', label: '应用五'),
        ),
        isFalse,
      );

      final reloaded = LauncherSettingsController();
      await reloaded.load();
      expect(reloaded.homeShowQuickApps, isTrue);
      expect(reloaded.homeShowMusicCard, isTrue);
      expect(reloaded.homeShowVehicleCard, isTrue);
      expect(reloaded.homeQuickApps.map((app) => app.packageName).toList(), [
        'com.example.one',
        'com.example.two',
        'com.example.three',
        'com.example.four',
      ]);
    });

    test('unknown 2d silhouette key falls back to sedan', () async {
      SharedPreferences.setMockInitialValues({
        'home_car_2d_silhouette': 'unknown_body',
      });
      final controller = LauncherSettingsController();
      await controller.load();
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.sedan);
    });

    test('unknown 2d palette key falls back to follow theme', () async {
      SharedPreferences.setMockInitialValues({
        'home_car_2d_palette': 'unknown_palette',
      });
      final controller = LauncherSettingsController();
      await controller.load();
      expect(controller.homeCar2dPalette, HomeCar2dPalette.followTheme);
    });

    test('persists custom palette theme color and can switch back to preset', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      const custom = Color(0xFFA855F7);
      await controller.setCustomThemeColor(custom);
      expect(controller.useCustomTheme, isTrue);
      expect(controller.customAccent, custom);
      expect(controller.theme.accent, custom);
      expect(controller.theme.surfaceBase, isNot(LauncherThemePreset.hyperBlue.surfaceBase));

      final reloaded = LauncherSettingsController();
      await reloaded.load();
      expect(reloaded.useCustomTheme, isTrue);
      expect(reloaded.customAccent, custom);
      expect(reloaded.theme.accent, custom);

      const customBase = Color(0xFF1A1024);
      const customCard = Color(0xFF2A1838);
      await reloaded.setCustomThemePalette(
        accent: custom,
        surfaceBase: customBase,
        surfaceCard: customCard,
      );
      final paletteReloaded = LauncherSettingsController();
      await paletteReloaded.load();
      expect(paletteReloaded.theme.surfaceBase, customBase);
      expect(paletteReloaded.theme.surfaceCard, customCard);

      await reloaded.setThemePreset(LauncherThemePreset.crimsonSport);
      expect(reloaded.useCustomTheme, isFalse);
      expect(reloaded.theme.accent, LauncherThemePreset.crimsonSport.accent);

      final presetReloaded = LauncherSettingsController();
      await presetReloaded.load();
      expect(presetReloaded.useCustomTheme, isFalse);
      expect(presetReloaded.themePreset, LauncherThemePreset.crimsonSport);
      expect(presetReloaded.customAccent, custom);
    });

    test('autoRotate3d is only active on high tier', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await controller.setAutoRotate3d(true);
      expect(controller.autoRotate3d, isFalse);

      await controller.setPerformanceTier(PerformanceTier.high);
      await controller.setAutoRotate3d(true);
      expect(controller.autoRotate3d, isTrue);
      expect(controller.enableBlurEffects, isTrue);

      await controller.setPerformanceTier(PerformanceTier.medium);
      expect(controller.autoRotate3d, isFalse);
    });
  });

  test('spectrum bar layout always fits the available width', () {
    for (final width in [36.0, 42.0, 52.0, 80.0, 280.0, 640.0]) {
      final layout = MusicSpectrumBarLayout.compute(width, kMusicSpectrumBandCount);
      expect(layout.barWidth, greaterThan(0));
      expect(layout.startX, greaterThanOrEqualTo(0));
      expect(
        layout.startX + layout.totalWidth(kMusicSpectrumBandCount),
        lessThanOrEqualTo(width + 0.01),
      );
    }
  });

  group('WeatherService tests', () {
    test('filters built-in Chinese cities and converts Fahrenheit', () {
      final results = WeatherService.filterLocalCities('杭州');
      expect(results.length, 1);
      expect(results.first.name, '杭州');

      final snap = WeatherSnapshot(
        cityName: '杭州',
        temperatureC: 20.0,
        apparentTempC: 19.0,
        humidityPercent: 55,
        windSpeedKmh: 10.0,
        weatherCode: 0,
        updatedAt: DateTime(2026, 12, 22, 12, 0),
      );
      expect(snap.conditionText, '晴');
      expect(snap.displayTemp(false), 20.0);
      expect(snap.displayTemp(true), 68.0);
    });
  });

  group('DaiZLauncherApp UI tests', () {
    testWidgets('renders left dock with 5 fixed buttons and switches tabs', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('主页'), findsOneWidget);
      expect(find.text('桌面'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('系统'), findsOneWidget);
      expect(find.text('应用库'), findsOneWidget);

      // 切换到分屏桌面
      await tester.tap(find.text('桌面'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('媒体播放 · 待机'), findsOneWidget);
      expect(find.text('打开酷我'), findsOneWidget);
      expect(find.byTooltip('配置时钟壁纸'), findsOneWidget);
      expect(find.byKey(const ValueKey('clock-wallpaper-default')), findsWidgets);

      // 关闭天气显示后验证桌面提示
      await controller.setShowWeather(false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('天气显示已关闭'), findsOneWidget);

      // 切换到桌面设置
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('桌面设置'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-tab-basic')), findsOneWidget);
      await openSettingsTab(tester, 'settings-tab-appearance');
      await tester.scrollUntilVisible(
        find.text('桌面左侧时钟壁纸'),
        300,
        scrollable: settingsPageScrollable(),
      );
      expect(find.text('桌面左侧时钟壁纸'), findsOneWidget);
      expect(find.text('海边依偎'), findsWidgets);
      expect(find.text('当前使用默认壁纸，已自动铺满组件背景'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('clock-builtin-meadow')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('clock-builtin-meadow')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.clockBuiltinWallpaper.key, 'meadow');
      expect(find.text('当前使用内置壁纸「草地骑行」，已自动铺满组件背景'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can apply a custom theme color from the palette dialog',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.text('色盘自定义'),
        180,
        scrollable: settingsPageScrollable(),
      );
      expect(find.text('色盘自定义'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('theme-custom-color')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('色盘自定义主题'), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-color-sv-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-color-hue-slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-role-accent')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-role-surface-base')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-role-surface-card')), findsOneWidget);
      final hueRect = tester.getRect(find.byKey(const ValueKey('theme-color-hue-slider')));
      expect(hueRect.top, greaterThanOrEqualTo(0));
      expect(hueRect.bottom, lessThanOrEqualTo(720));

      await tester.enterText(find.byKey(const ValueKey('theme-color-hex')), '#A855F7');
      await tester.pump();
      await tester.tap(find.text('应用配色'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(controller.useCustomTheme, isTrue);
      expect(controller.theme.accent, const Color(0xFFA855F7));
      expect(find.text('自定义 #A855F7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('custom palette dialog keeps hue slider visible on compact car screens',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('theme-custom-color')),
        180,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('theme-custom-color')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('theme-custom-color')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('色盘自定义主题'), findsOneWidget);
      final hueRect = tester.getRect(find.byKey(const ValueKey('theme-color-hue-slider')));
      expect(hueRect.height, greaterThan(20));
      expect(hueRect.top, greaterThanOrEqualTo(0));
      expect(hueRect.bottom, lessThanOrEqualTo(400));
      expect(find.byKey(const ValueKey('theme-role-surface-base')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can adjust dashboard clock font size and weight',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-appearance');
      await tester.scrollUntilVisible(
        find.text('时钟字体大小'),
        300,
        scrollable: settingsPageScrollable(),
      );
      expect(find.text('时钟字体大小'), findsOneWidget);
      expect(find.text('时钟字体粗细'), findsOneWidget);
      expect(find.byKey(const ValueKey('clock-font-preview')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('clock-font-weight-700')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('clock-font-weight-700')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.clockFontWeight, 700);

      await controller.setClockFontSize(84);
      await tester.pump(const Duration(milliseconds: 100));
      final preview = tester.widget<Text>(find.byKey(const ValueKey('clock-font-preview')));
      expect(preview.style?.fontWeight, FontWeight.w700);

      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump(const Duration(milliseconds: 100));
      final clock = tester.widget<Text>(find.byKey(const ValueKey('dashboard-clock-time')));
      expect(clock.style?.fontSize, 84);
      expect(clock.style?.fontWeight, FontWeight.w700);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard renders cleanly on compact 800x400 car screen without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('桌面'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('媒体播放 · 待机'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings toggles app library between vertical and horizontal paged modes',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/system');
      final mockApps = List.generate(
        35,
        (i) => <String, String>{
          'packageName': 'com.example.app$i',
          'label': '测试应用 ${i + 1}',
          'iconPath': '',
        },
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'getInstalledApps') return mockApps;
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 默认上下垂直滚动，应用库无 PageView
      await tester.tap(find.text('应用库'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('全部应用 (35)'), findsOneWidget);
      expect(find.byType(PageView), findsNothing);

      // 到设置中切换为横向分页切换
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.text('横向分页切换'),
        250,
        scrollable: settingsPageScrollable(),
      );
      await tester.tap(find.text('横向分页切换'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.appLibraryLayout, AppLibraryLayoutMode.horizontalPaged);

      // 返回应用库，验证分页模式和翻页
      await tester.tap(find.byKey(const ValueKey('dock-tab-apps')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PageView), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings switches home 3D car model between VW Tiguan and Porsches',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.text('2002 保时捷 911 Turbo (996)'),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.text('2002 保时捷 911 Turbo (996)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('主页车辆模型设置'), findsOneWidget);
      expect(find.text('2010 保时捷 Boxster Spyder'), findsOneWidget);

      await tester.tap(find.text('2002 保时捷 911 Turbo (996)'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCarModel, HomeCarModel.porsche911Turbo2002);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings customizes left dock badge text and updates LeftDock',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('CAR'), findsOneWidget);

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.text('自定义文本'),
        180,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.text('自定义文本'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('自定义文本'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(find.byType(TextField).last, 'TIGUAN');
      await tester.tap(find.text('保存'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(controller.dockBadgeText, 'TIGUAN');
      expect(find.text('TIGUAN'), findsWidgets);
      expect(tester.takeException(), isNull);

      // 再次打开弹窗并点击恢复默认，验证 Dialog 关闭动画期间无 controller 生命周期异常
      await tester.tap(find.text('自定义文本'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('恢复默认'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.dockBadgeText, 'CAR');
      expect(tester.takeException(), isNull);
    });

    testWidgets('clock wallpaper can switch builtin images and restore default',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setClockWallpaperPath('/tmp/custom_clock.jpg');

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('桌面'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('配置时钟壁纸'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('切换时钟壁纸'), findsOneWidget);
      expect(find.text('从本机相册选图'), findsOneWidget);
      expect(find.text('恢复默认'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('clock-builtin-pool')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.hasCustomClockWallpaper, isFalse);
      expect(controller.clockBuiltinWallpaper.key, 'pool');

      await tester.tap(find.text('恢复默认'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.isDefaultClockWallpaper, isTrue);
      expect(controller.clockWallpaperPath, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home shows 2d silhouette when 3d rendering is unsupported', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/car3d');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'init') {
          return <String, Object>{
            'supported': false,
            'loadedSource': '2d_fallback',
            'reason': '当前设备 GPU 仅支持 OpenGL ES 2.0，已切换 2D 兼容模式',
          };
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(find.text('2D 兼容模式'), findsNothing);
      expect(find.byTooltip('重置视角'), findsNothing);
      expect(find.text('当前设备 GPU 仅支持 OpenGL ES 2.0，已切换 2D 兼容模式'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can force home car view into 2d display', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsNothing);

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.text('使用 2D 车辆展示'),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.text('使用 2D 车辆展示'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('使用 2D 车辆展示'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.forceCar2dDisplay, isTrue);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(find.text('2D 展示'), findsNothing);
      expect(find.byTooltip('重置视角'), findsNothing);
      expect(find.text('已在设置中切换为 2D 展示'), findsNothing);
      expect(find.text('2014 款大众途观'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can switch 2d car silhouette independently of 3d model',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setForceCar2dDisplay(true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.sedan);

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-2d-silhouette-suv')),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-2d-silhouette-suv')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('2D 车辆轮廓'), findsOneWidget);
      expect(find.text('凯迪拉克 XT5'), findsOneWidget);
      expect(find.text('商务座舱'), findsOneWidget);
      expect(find.text('经典保时捷 911'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-2d-silhouette-suv')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.suv);
      expect(controller.homeCarModel, HomeCarModel.tiguan2014);

      await tester.tap(find.byKey(const ValueKey('home-2d-silhouette-mpv')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.mpv);

      await tester.ensureVisible(find.byKey(const ValueKey('home-2d-silhouette-sports')));
      await tester.tap(find.byKey(const ValueKey('home-2d-silhouette-sports')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.sports);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(controller.homeCar2dSilhouette, HomeCar2dSilhouette.sports);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can switch 2d silhouette palette independently of theme',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setForceCar2dDisplay(true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dPalette, HomeCar2dPalette.followTheme);

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-2d-palette-ice_blue')),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-2d-palette-ice_blue')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('2D 轮廓配色'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-2d-palette-follow_theme')), findsOneWidget);
      expect(find.text('冰晶蔚蓝'), findsOneWidget);
      expect(find.text('皓月银白'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-2d-palette-ice_blue')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dPalette, HomeCar2dPalette.iceBlue);
      expect(controller.themePreset, LauncherThemePreset.hyperBlue);

      await tester.ensureVisible(find.byKey(const ValueKey('home-2d-palette-amber_gold')));
      await tester.tap(find.byKey(const ValueKey('home-2d-palette-amber_gold')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeCar2dPalette, HomeCar2dPalette.amberGold);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(controller.homeCar2dPalette, HomeCar2dPalette.amberGold);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2d silhouette fallback paints a looping body highlight', (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Car2dSilhouette(
              settings: controller,
              animate: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(find.text('2014 款大众途观'), findsNothing);

      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    });

    testWidgets('2d silhouette marquee keeps looping when system animations are disabled',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Car2dSilhouette(
              settings: controller,
              animate: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2d silhouette paints sedan suv mpv and sports variants', (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      for (final silhouette in HomeCar2dSilhouette.values) {
        await controller.setHomeCar2dSilhouette(silhouette);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Car2dSilhouette(
                settings: controller,
                animate: true,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }

      for (final palette in HomeCar2dPalette.values) {
        await controller.setHomeCar2dPalette(palette);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Car2dSilhouette(
                settings: controller,
                animate: true,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('car-2d-silhouette')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('dashboard refreshes media state on resume and when returning to dashboard tab',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      var callCount = 0;
      var currentPayload = <String, Object?>{
        'hasPermission': false,
        'connected': false,
        'hasActiveMedia': false,
        'isKuwo': false,
        'packageName': '',
        'appName': '',
        'title': '',
        'artist': '',
        'album': '',
        'lyricHint': '',
        'isPlaying': false,
        'durationMs': 0,
        'positionMs': 0,
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') {
          callCount += 1;
          return currentPayload;
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      // 默认入口为主页，桌面不可见时不主动拉取媒体状态
      expect(callCount, 0);

      // 切到桌面：先显示页面，再延迟发起媒体查询
      await tester.tap(find.text('桌面'));
      await tester.pump();
      expect(callCount, 0);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(callCount, 1);
      expect(find.text('去授权'), findsOneWidget);
      expect(find.text('等待音乐播放'), findsOneWidget);

      // 模拟用户在系统里开启通知使用权并返回前台
      currentPayload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccas',
        'appName': '酷我音乐',
        'title': '只对你有感觉',
        'artist': '林俊杰',
        'album': '曹操',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 240000,
        'positionMs': 15000,
        'artworkBase64': null,
      };
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(callCount, 2);
      expect(find.text('去授权'), findsNothing);
      expect(find.text('只对你有感觉'), findsOneWidget);
      expect(find.text('林俊杰 · 曹操'), findsOneWidget);

      // 切到主页再切回桌面，先显示页面再延迟拉取最新歌名
      currentPayload = <String, Object?>{
        ...currentPayload,
        'title': '江南',
      };
      await tester.tap(find.text('主页'));
      await tester.pump();
      await tester.tap(find.text('桌面'));
      await tester.pump();
      expect(callCount, 2);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(callCount, 3);
      expect(find.text('江南'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings media diagnostics displays status, switches channel, and tests channels',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      var preferredChannel = 'auto';
      final testedCalls = <String>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaDiagnostics') {
          return <String, Object?>{
            'hasPermission': true,
            'serviceConnected': true,
            'isSystemMusicActive': true,
            'preferredChannel': preferredChannel,
            'verifiedChannel': 'kuwo_broadcast',
            'lastCommandSummary': 'pause -> kuwo_broadcast (已生效)',
            'activeSessions': [
              <String, Object?>{
                'packageName': 'cn.kuwo.kwmusiccar',
                'appName': '酷我音乐车机版',
                'isPreferred': true,
                'playbackState': 'PLAYING(3)',
                'positionMs': 12000,
                'actions': 'PLAY|PAUSE|NEXT|PREV',
                'title': '',
                'artist': '',
                'album': '',
                'durationMs': 0,
              },
            ],
            'notifications': const <Object?>[],
            'kuwoBroadcast': <String, Object?>{
              'registered': true,
              'installedApps': [
                <String, Object?>{
                  'packageName': 'cn.kuwo.kwmusiccar',
                  'versionName': '6.4.8.23',
                  'versionCode': 64823,
                },
              ],
              'receivedCount': 2,
              'lastAction': 'PLAYER_STATUS',
              'statusCode': 1,
              'statusName': 'PLAYING(1)',
              'title': '晴天',
              'artist': '周杰伦',
              'album': '叶惠美',
              'lastSentCommand': 'MEDIA_PAUSE',
              'lastSentTargets': 'cn.kuwo.kwmusiccar',
            },
          };
        }
        if (call.method == 'setMediaControlChannel') {
          final args = call.arguments as Map<dynamic, dynamic>;
          preferredChannel = args['channel'] as String;
          return true;
        }
        if (call.method == 'testMediaChannel') {
          final args = call.arguments as Map<dynamic, dynamic>;
          testedCalls.add('${args['channel']}:${args['command']}');
          return true;
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-diag');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('open-media-diagnostics')),
        350,
        scrollable: settingsPageScrollable(),
      );
      expect(find.text('媒体诊断与播控通道（酷我车机）'), findsOneWidget);
      expect(find.text('已记住有效通道：酷我车载广播'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('media-channel-media_key')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('media-channel-media_key')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(preferredChannel, 'media_key');

      await tester.tap(find.byKey(const ValueKey('open-media-diagnostics')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('媒体诊断与通道测试'), findsOneWidget);
      expect(find.text('晴天'), findsOneWidget);
      expect(find.text('周杰伦'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('test-media-kuwo_broadcast')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(testedCalls, ['kuwo_broadcast:playPause']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can change default entry and launcher opens on that page',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('高德地图'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('默认入口'), findsOneWidget);
      expect(find.text('打开桌面或从其他应用返回桌面后停留的页面'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('default-entry-dashboard')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.defaultEntryPage, DefaultEntryPage.dashboard);
      expect(find.text('桌面设置'), findsOneWidget);

      final reloaded = LauncherSettingsController();
      await reloaded.load();
      expect(reloaded.defaultEntryPage, DefaultEntryPage.dashboard);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(DaiZLauncherApp(settings: reloaded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('媒体播放 · 待机'), findsOneWidget);

      await reloaded.setDefaultEntryPage(DefaultEntryPage.apps);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(DaiZLauncherApp(settings: reloaded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('全部应用 (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('returning to launcher restores the configured default entry',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(SystemBridge.consumeInternalReturn);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('媒体播放 · 待机'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('桌面设置'), findsOneWidget);

      await _leaveAndReturnToLauncher(tester);
      expect(find.text('媒体播放 · 待机'), findsOneWidget);
      expect(find.text('桌面设置'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dock-tab-apps')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('全部应用 (0)'), findsOneWidget);

      const codec = StandardMethodCodec();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'daiz_launcher/system',
        codec.encodeMethodCall(const MethodCall('onHomeIntent')),
        (_) {},
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('媒体播放 · 待机'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      SystemBridge.markInternalActivity();
      await _leaveAndReturnToLauncher(tester);
      expect(find.text('桌面设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home shows wifi status and opens system wifi settings', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/system');
      var wifiConnected = false;
      var openedWifiSettings = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'getWifiConnected') return wifiConnected;
          if (call.method == 'openWifiSettings') {
            openedWifiSettings = true;
            return true;
          }
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setPerformanceTier(PerformanceTier.low);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('低档（2GB 极速）'), findsNothing);
      expect(find.text('WiFi 未连接'), findsNothing);
      expect(find.text('WiFi 已连接'), findsNothing);
      expect(find.byKey(const ValueKey('home-wifi-status')), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);

      wifiConnected = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.wifi_rounded), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
      expect(find.text('WiFi 已连接'), findsNothing);
      expect(find.text('WiFi 未连接'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('home-wifi-status')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(openedWifiSettings, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard renders vinyl turntable default artwork and respects style/force-default',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      // 1x1 transparent PNG in base64
      const tinyPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': 'Dead And Gone',
        'artist': 'T.I.',
        'album': '',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 300000,
        'positionMs': 124000,
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      expect(find.byKey(const ValueKey('classic-artwork-icon')), findsNothing);
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

      // 切换为经典图标默认样式
      await controller.setDefaultArtworkStyle(DefaultArtworkStyle.classicIcon);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsNothing);
      expect(find.byKey(const ValueKey('classic-artwork-icon')), findsOneWidget);

      // 切回唱片机并模拟抓到真实封面，验证展示图片；再切换为仅显示默认封面，验证显示唱片机
      await controller.setDefaultArtworkStyle(DefaultArtworkStyle.vinylTurntable);
      payload = <String, Object?>{...payload, 'artworkBase64': tinyPngBase64};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsNothing);

      await controller.setArtworkFetchSource(MediaArtworkSource.defaultOnly);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);

      // 暂停播放后播放按钮切换为 play_arrow_rounded 且无异常
      payload = <String, Object?>{...payload, 'isPlaying': false};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

      // 切换唱片机大小为大（全宽），验证全宽容器渲染且占满大宽度
      await controller.setTurntableCoverSize(TurntableCoverSize.large);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('turntable-large-container')), findsOneWidget);
      final largeRect = tester.getRect(find.byKey(const ValueKey('turntable-large-container')));
      expect(largeRect.width, greaterThan(450));
      expect(largeRect.height, greaterThan(220));
      expect(tester.takeException(), isNull);
    });

    testWidgets('large turntable size degrades gracefully on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setTurntableCoverSize(TurntableCoverSize.large);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('vinyl turntable cover spins only when playing and visible', (tester) async {
      Widget buildCover({required bool isPlaying, required bool isVisible}) {
        return MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: SizedBox(
                width: 92,
                height: 92,
                child: VinylTurntableCover(
                  accent: const Color(0xFF38BDF8),
                  isPlaying: isPlaying,
                  isVisible: isVisible,
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildCover(isPlaying: true, isVisible: true));
      await tester.pump();
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(buildCover(isPlaying: false, isVisible: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(buildCover(isPlaying: true, isVisible: false));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(buildCover(isPlaying: true, isVisible: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings configures artwork fetch source, custom extra keys, and default style',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      String? syncedSource;
      List<String> syncedKeys = const [];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'setArtworkFetchConfig') {
          final args = call.arguments as Map<dynamic, dynamic>;
          syncedSource = args['source'] as String?;
          syncedKeys = (args['customExtraKeys'] as List<dynamic>).cast<String>();
          return true;
        }
        if (call.method == 'getMediaDiagnostics') {
          return <String, Object?>{
            'hasPermission': true,
            'serviceConnected': true,
            'isSystemMusicActive': true,
            'preferredChannel': 'auto',
            'verifiedChannel': '',
            'lastCommandSummary': '',
            'artworkSource': syncedSource ?? 'auto',
            'customArtworkExtraKeys': syncedKeys,
            'lastArtworkOrigin': 'notification_remote_views',
            'activeSessions': const <Object?>[],
            'notifications': const <Object?>[],
            'kuwoBroadcast': <String, Object?>{
              'registered': true,
              'installedApps': const <Object?>[],
              'receivedCount': 1,
              'lastAction': 'PLAYER_STATUS',
              'statusCode': 1,
              'statusName': 'PLAYING(1)',
              'title': '晴天',
              'artist': '周杰伦',
              'album': '叶惠美',
              'extraKeys': ['PLAYERSTATUS', 'play_music_name', 'play_music_pic'],
              'extraPreviews': {'play_music_pic': 'https://example.com/a.jpg'},
              'lastSentCommand': '',
              'lastSentTargets': '',
            },
          };
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-music');
      await tester.scrollUntilVisible(
        find.text('音乐播放器与封面设置'),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('turntable-size-large')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('音乐播放器与封面设置'), findsOneWidget);
      expect(find.text('播放器样式'), findsOneWidget);
      expect(find.text('唱片机大小'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('turntable-size-large')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.turntableCoverSize, TurntableCoverSize.large);

      await tester.ensureVisible(
        find.byKey(const ValueKey('artwork-source-kuwo_broadcast_extra')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('当前命中来源：通知栏自定义布局 (RemoteViews)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('artwork-source-kuwo_broadcast_extra')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.artworkFetchSource, MediaArtworkSource.kuwoBroadcastExtra);
      expect(syncedSource, 'kuwo_broadcast_extra');

      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('save-artwork-extra-keys'))),
        alignment: 0.5,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(
        find.byKey(const ValueKey('artwork-custom-extra-keys')),
        'my_cover, kw_pic',
      );
      await tester.tap(find.byKey(const ValueKey('save-artwork-extra-keys')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.customArtworkExtraKeys, ['my_cover', 'kw_pic']);
      expect(syncedKeys, ['my_cover', 'kw_pic']);

      await tester.ensureVisible(find.byKey(const ValueKey('default-artwork-classic_icon')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('default-artwork-classic_icon')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.defaultArtworkStyle, DefaultArtworkStyle.classicIcon);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings switches turntable color presets and customizes via color wheel',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-music');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('turntable-custom-color')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('turntable-color-pearl_white')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('唱片机颜色'), findsOneWidget);
      expect(find.text('珍珠白'), findsOneWidget);
      expect(find.text('经典黑胶'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('turntable-color-obsidian_black')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.useCustomTurntableColor, isFalse);
      expect(controller.turntableColorPreset, VinylTurntablePreset.obsidianBlack);

      await tester.ensureVisible(find.byKey(const ValueKey('turntable-custom-color')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('turntable-custom-color')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('色盘自定义唱片颜色'), findsOneWidget);
      expect(find.byKey(const ValueKey('turntable-color-sv-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('turntable-color-hue-slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('turntable-role-disc')), findsOneWidget);
      expect(find.byKey(const ValueKey('turntable-role-base')), findsOneWidget);

      final hueRect = tester.getRect(find.byKey(const ValueKey('turntable-color-hue-slider')));
      expect(hueRect.top, greaterThanOrEqualTo(0));
      expect(hueRect.bottom, lessThanOrEqualTo(720));

      await tester.enterText(find.byKey(const ValueKey('turntable-color-hex')), '#FF6B6B');
      await tester.pump();
      await tester.tap(find.text('应用配色'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(controller.useCustomTurntableColor, isTrue);
      expect(controller.turntableDiscColor, const Color(0xFFFF6B6B));
      expect(find.text('自定义 #FF6B6B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard pauses clock timer and media rebuilds while hidden and catches up on return',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaMethodChannel = MethodChannel('daiz_launcher/media');
      const mediaEventsChannel = MethodChannel('daiz_launcher/media_events');
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccas',
        'appName': '酷我音乐',
        'title': '稻香',
        'artist': '周杰伦',
        'album': '魔杰座',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 220000,
        'positionMs': 10000,
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaMethodChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaEventsChannel, (call) async {
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaMethodChannel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaEventsChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('稻香'), findsOneWidget);

      // 切到设置页后，桌面页隐藏期间收到新媒体事件不应重建桌面树
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));

      payload = <String, Object?>{...payload, 'title': '七里香'};
      final envelope = const StandardMethodCodec().encodeSuccessEnvelope(payload);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'daiz_launcher/media_events',
        envelope,
        (_) {},
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('七里香', skipOffstage: false), findsNothing);
      expect(find.text('稻香', skipOffstage: false), findsOneWidget);

      // 切回桌面页，立即显示最新状态
      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump();
      expect(find.text('七里香'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rapid dock switching cancels deferred media, memory, and diagnostics queries',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      const systemChannel = MethodChannel('daiz_launcher/system');
      var mediaStateCalls = 0;
      var mediaDiagCalls = 0;
      var memoryCalls = 0;

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') {
          mediaStateCalls += 1;
          return <String, Object?>{'hasPermission': false};
        }
        if (call.method == 'getMediaDiagnostics') {
          mediaDiagCalls += 1;
          return null;
        }
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(systemChannel, (call) async {
        if (call.method == 'getMemoryInfo') {
          memoryCalls += 1;
          return <String, Object?>{
            'totalMemMb': 2048,
            'availMemMb': 900,
            'lowMemory': false,
          };
        }
        if (call.method == 'getInstalledApps') return const <Object?>[];
        if (call.method == 'getWifiConnected') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(systemChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(mediaStateCalls, 0);
      expect(mediaDiagCalls, 0);
      expect(memoryCalls, 0);

      // 快速从 主页 -> 桌面 -> 设置 -> 主页，均在 300ms 前切走，延迟查询应全部取消
      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(mediaStateCalls, 0);
      expect(mediaDiagCalls, 0);
      expect(memoryCalls, 0);

      // 停留在设置页超过 300ms 后执行一次查询；10 秒内再次切回不重复查媒体诊断
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(memoryCalls, 1);
      expect(mediaDiagCalls, 1);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(memoryCalls, 2);
      expect(mediaDiagCalls, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings sliders update UI immediately and persist only on release',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));

      // 1. 拖动圆角大小滑块：拖动期间不写入 SharedPreferences，松手后才写入
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('corner-radius-slider')),
        250,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('corner-radius-slider')));
      await tester.pump();

      final cornerBox = tester.getRect(find.byKey(const ValueKey('corner-radius-slider')));
      final cornerGesture = await tester.startGesture(cornerBox.center);
      await cornerGesture.moveTo(Offset(cornerBox.right - 20, cornerBox.center.dy));
      await tester.pump();

      expect(controller.cornerRadius, greaterThan(18.0));
      final prefsDuringCornerDrag = await SharedPreferences.getInstance();
      expect(prefsDuringCornerDrag.getDouble('corner_radius'), isNull);

      await cornerGesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(prefsDuringCornerDrag.getDouble('corner_radius'), closeTo(controller.cornerRadius, 0.01));

      // 2. 拖动背景暗度滑块
      await openSettingsTab(tester, 'settings-tab-appearance');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('bg-dim-slider')),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('bg-dim-slider')));
      await tester.pump();

      final dimBox = tester.getRect(find.byKey(const ValueKey('bg-dim-slider')));
      final dimGesture = await tester.startGesture(dimBox.center);
      await dimGesture.moveTo(Offset(dimBox.right - 20, dimBox.center.dy));
      await tester.pump();

      expect(controller.bgDimOpacity, greaterThan(0.25));
      expect(prefsDuringCornerDrag.getDouble('bg_dim_opacity'), isNull);

      await dimGesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(prefsDuringCornerDrag.getDouble('bg_dim_opacity'), closeTo(controller.bgDimOpacity, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('clock wallpaper dialog scrolls cleanly without overflow on compact car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip('配置时钟壁纸'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('切换时钟壁纸'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 向下滚动壁纸列表并选中第二排的「泳池时光」
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('clock-builtin-pool')),
        120,
        scrollable: find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('clock-builtin-pool')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('clock-builtin-pool')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.clockBuiltinWallpaper.key, 'pool');
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can adjust home clock font size and weight',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-appearance');
      await tester.scrollUntilVisible(
        find.text('主页时间字体大小'),
        300,
        scrollable: settingsPageScrollable(),
      );
      expect(find.text('主页时间字体大小'), findsOneWidget);
      expect(find.text('主页时间字体粗细'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-clock-font-preview')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('home-clock-font-weight-600')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('home-clock-font-weight-600')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeClockFontWeight, 600);

      // 拖动主页时间字号滑块并在松手后验证持久化
      await tester.ensureVisible(find.byKey(const ValueKey('home-clock-font-size-slider')));
      await tester.pump();
      final sliderBox = tester.getRect(find.byKey(const ValueKey('home-clock-font-size-slider')));
      final gesture = await tester.startGesture(sliderBox.center);
      await gesture.moveTo(Offset(sliderBox.right - 20, sliderBox.center.dy));
      await tester.pump();

      expect(controller.homeClockFontSize, greaterThan(52.0));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('home_clock_font_size'), isNull);

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(prefs.getDouble('home_clock_font_size'), closeTo(controller.homeClockFontSize, 0.01));

      final preview = tester.widget<Text>(find.byKey(const ValueKey('home-clock-font-preview')));
      expect(preview.style?.fontWeight, FontWeight.w600);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump(const Duration(milliseconds: 100));
      final homeClock = tester.widget<Text>(find.byKey(const ValueKey('home-clock-time')));
      expect(homeClock.style?.fontSize, closeTo(controller.homeClockFontSize, 0.01));
      expect(homeClock.style?.fontWeight, FontWeight.w600);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'dashboard player updates play/pause optimistically, sanitizes anomalous duration/position, and refreshes on skip/poll',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaMethodChannel = MethodChannel('daiz_launcher/media');
      const mediaEventsChannel = MethodChannel('daiz_launcher/media_events');
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccas',
        'appName': '酷我音乐',
        'title': '美人鱼',
        'artist': '林俊杰',
        'album': '第二天堂',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 0,
        'positionMs': 11436000, // 异常 190:36
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaMethodChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        if (call.method == 'playPause') {
          return true;
        }
        if (call.method == 'next') {
          payload = <String, Object?>{
            ...payload,
            'title': '曹操',
            'durationMs': 242000,
            'positionMs': 1000,
          };
          return true;
        }
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaEventsChannel, (call) async {
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaMethodChannel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaEventsChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 1. 异常 190:36 / 00:00 被拦截并显示为 --:--
      expect(find.text('美人鱼'), findsOneWidget);
      expect(find.text('190:36'), findsNothing);
      expect(find.text('--:--'), findsNWidgets(2));

      // 2. 点击暂停按钮后图标立即变为播放键（乐观状态），随后原生确认保持一致
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      await tester.tap(find.byKey(const ValueKey('dashboard-play-pause-button')));
      await tester.pump();
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);

      // 模拟原生在延迟校验窗口内返回真实暂停状态
      payload = <String, Object?>{...payload, 'isPlaying': false};
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

      // 再次点击播放键立即变为暂停键
      await tester.tap(find.byKey(const ValueKey('dashboard-play-pause-button')));
      await tester.pump();
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      payload = <String, Object?>{...payload, 'isPlaying': true};
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

      // 3. 点击下一首后，跟进刷新自动同步新歌名与有效总时长
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('曹操'), findsOneWidget);
      expect(find.text('04:02'), findsOneWidget);

      // 4. 后台自动切歌（无交互点击）在 3 秒兜底同步后实时更新歌名
      payload = <String, Object?>{
        ...payload,
        'title': '江南',
        'durationMs': 268000,
        'positionMs': 2000,
      };
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('江南'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings switches player style to spectrum and customizes solid or gradient colors',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-music');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('player-style-spectrum')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('player-style-spectrum')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('播放器样式'), findsOneWidget);
      expect(find.text('唱片'), findsWidgets);
      expect(find.text('音乐频谱'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('player-style-spectrum')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.musicPlayerStyle, MusicPlayerStyle.spectrum);
      expect(find.text('频谱条颜色'), findsOneWidget);
      expect(find.byKey(const ValueKey('music-spectrum-bar')), findsWidgets);

      await tester.ensureVisible(find.byKey(const ValueKey('spectrum-color-neon_cyan_purple')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('spectrum-color-neon_cyan_purple')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.useCustomSpectrumColor, isFalse);
      expect(controller.spectrumColorPreset, SpectrumColorPreset.neonCyanPurple);

      await tester.ensureVisible(find.byKey(const ValueKey('spectrum-custom-color')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('spectrum-custom-color')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('色盘自定义频谱颜色'), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-mode-solid')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-mode-gradient')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-color-sv-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-color-hue-slider')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('spectrum-mode-solid')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(find.byKey(const ValueKey('spectrum-color-hex')), '#22D3EE');
      await tester.pump();
      await tester.tap(find.text('应用配色'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(controller.useCustomSpectrumColor, isTrue);
      expect(controller.spectrumColorMode, SpectrumColorMode.solid);
      expect(controller.spectrumPrimaryColor, const Color(0xFF22D3EE));
      expect(find.text('自定义 #22D3EE'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('spectrum-custom-color')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byKey(const ValueKey('spectrum-mode-gradient')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('spectrum-role-primary')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-role-secondary')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('spectrum-role-secondary')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('spectrum-color-hex')), '#A855F7');
      await tester.pump();
      await tester.tap(find.text('应用配色'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(controller.spectrumColorMode, SpectrumColorMode.gradient);
      expect(controller.spectrumSecondaryColor, const Color(0xFFA855F7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard shows music spectrum bar above progress when spectrum style is selected',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': '晴天',
        'artist': '周杰伦',
        'album': '叶惠美',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 269000,
        'positionMs': 32000,
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        if (call.method == 'startSpectrumCapture') return false;
        if (call.method == 'stopSpectrumCapture') return true;
        if (call.method == 'hasAudioPermission') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setMusicPlayerStyle(MusicPlayerStyle.spectrum);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('music-spectrum-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsNothing);
      expect(find.text('晴天'), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);

      final spectrumRect = tester.getRect(find.byKey(const ValueKey('music-spectrum-bar')));
      final progressRect = tester.getRect(find.byType(LinearProgressIndicator));
      expect(spectrumRect.bottom, lessThanOrEqualTo(progressRect.top + 1));

      payload = <String, Object?>{...payload, 'isPlaying': false};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('spectrum player style stays overflow-free on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setMusicPlayerStyle(MusicPlayerStyle.spectrum);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('music-spectrum-bar')), findsOneWidget);
      expect(find.text('媒体播放 · 待机'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard renders vinylDisc and fullscreen artwork styles when artwork exists',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      const tinyPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': '是你',
        'artist': '林俊杰',
        'album': 'JJ的咖啡调调, Vol. 2',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 240000,
        'positionMs': 60000,
        'artworkBase64': tinyPngBase64,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 默认封面样式：侧边显示，不显示唱片机与全屏封面
      expect(find.byKey(const ValueKey('turntable-side-container')), findsOneWidget);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsNothing);
      expect(find.byKey(const ValueKey('fullscreen-artwork-container')), findsNothing);

      // 切换为唱片封面：展示带歌曲封面的唱片机，且支持全宽大尺寸
      await controller.setVinylArtworkStyle(VinylArtworkDisplayStyle.vinylDisc);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      final turntableWidget = tester.widget<VinylTurntableCover>(
        find.byType(VinylTurntableCover),
      );
      expect(turntableWidget.artworkBytes, isNotNull);

      await controller.setTurntableCoverSize(TurntableCoverSize.large);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('turntable-large-container')), findsOneWidget);

      // 切换为全屏封面：展示圆角正方形容器在歌名与进度条上方
      await controller.setVinylArtworkStyle(VinylArtworkDisplayStyle.fullscreen);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('fullscreen-artwork-container')), findsOneWidget);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsNothing);

      final coverRect = tester.getRect(find.byKey(const ValueKey('fullscreen-artwork-container')));
      final titleRect = tester.getRect(find.text('是你'));
      final progressRect = tester.getRect(find.byType(LinearProgressIndicator));
      expect((coverRect.width - coverRect.height).abs(), lessThan(1.5));
      expect(coverRect.width, greaterThan(220));
      expect(coverRect.bottom, lessThanOrEqualTo(titleRect.top));
      expect(titleRect.bottom, lessThanOrEqualTo(progressRect.top));

      // 800x400 紧凑屏幕不溢出
      tester.view.physicalSize = const Size(800, 400);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('是你'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard renders immersive artwork and falls back without cover',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      const tinyPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': '是你',
        'artist': '林俊杰',
        'album': 'JJ的咖啡调调, Vol. 2',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 240000,
        'positionMs': 60000,
        'artworkBase64': tinyPngBase64,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setVinylArtworkStyle(VinylArtworkDisplayStyle.immersive);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsOneWidget);
      expect(find.byKey(const ValueKey('fullscreen-artwork-container')), findsNothing);
      expect(find.byKey(const ValueKey('turntable-side-container')), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('dashboard-play-pause-button')),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );

      final titleRect = tester.getRect(find.text('是你'));
      final progressRect = tester.getRect(find.byType(LinearProgressIndicator));
      expect(titleRect.bottom, lessThanOrEqualTo(progressRect.top));

      tester.view.physicalSize = const Size(800, 400);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('是你'), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1280, 720);
      payload = <String, Object?>{...payload, 'artworkBase64': null};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsNothing);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('dashboard-play-pause-button')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    });

    test('migrates legacy spectrum cover switch to default artwork style', () async {
      SharedPreferences.setMockInitialValues({
        'show_spectrum_cover': true,
      });
      final controller = LauncherSettingsController();
      await controller.load();
      expect(controller.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.standard);
      expect(controller.showSpectrumCover, isTrue);
    });

    testWidgets('spectrum artwork styles control cover layout, overlay blur, and fallback',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      const tinyPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': '晴天',
        'artist': '周杰伦',
        'album': '叶惠美',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 269000,
        'positionMs': 32000,
        'artworkBase64': tinyPngBase64,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        if (call.method == 'startSpectrumCapture') return false;
        if (call.method == 'stopSpectrumCapture') return true;
        if (call.method == 'hasAudioPermission') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setShowWeather(false);
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setMusicPlayerStyle(MusicPlayerStyle.spectrum);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 默认无封面时不显示
      expect(find.byKey(const ValueKey('spectrum-artwork-thumb')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')), findsNothing);
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsNothing);

      // 默认封面：小封面在歌名左侧
      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.standard);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('spectrum-artwork-thumb')), findsOneWidget);

      final thumbRect = tester.getRect(find.byKey(const ValueKey('spectrum-artwork-thumb')));
      final titleRect = tester.getRect(find.text('晴天'));
      expect(thumbRect.right, lessThanOrEqualTo(titleRect.left));
      expect(thumbRect.center.dy, closeTo(titleRect.center.dy, 28));

      // 全屏封面：封面在控制器上方，频谱叠在封面底部并带模糊
      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.fullscreen);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-artwork-thumb')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-blur-overlay')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('music-spectrum-bar')),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
      final fullscreenCoverRect =
          tester.getRect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')));
      final fullscreenTitleRect = tester.getRect(find.text('晴天'));
      final fullscreenSpectrumRect =
          tester.getRect(find.byKey(const ValueKey('music-spectrum-bar')));
      expect(fullscreenCoverRect.bottom, lessThanOrEqualTo(fullscreenTitleRect.top + 1));
      expect(fullscreenSpectrumRect.bottom, lessThanOrEqualTo(fullscreenCoverRect.bottom + 1));
      expect(fullscreenSpectrumRect.top, greaterThanOrEqualTo(fullscreenCoverRect.top - 1));

      // 关闭频谱背景模糊后，频谱仍叠在封面上但不再使用 BackdropFilter
      await controller.setSpectrumBackgroundBlurEnabled(false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('spectrum-blur-overlay')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('music-spectrum-bar')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      await controller.setSpectrumBackgroundBlurEnabled(true);
      await tester.pump(const Duration(milliseconds: 100));

      // 沉浸式封面：封面铺满播放器，频谱叠在封面上并带模糊
      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.immersive);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-blur-overlay')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('dashboard-play-pause-button')),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );

      // 无歌曲封面时全屏/沉浸式回退默认封面
      payload = <String, Object?>{...payload, 'artworkBase64': null};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-artwork-thumb')), findsOneWidget);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsOneWidget);
      expect(find.byKey(const ValueKey('spectrum-blur-overlay')), findsNothing);

      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.fullscreen);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('spectrum-fullscreen-artwork-container')), findsNothing);
      expect(find.byKey(const ValueKey('spectrum-artwork-thumb')), findsOneWidget);

      // 800x400 紧凑屏幕有封面也不溢出
      payload = <String, Object?>{...payload, 'artworkBase64': tinyPngBase64};
      tester.view.physicalSize = const Size(800, 400);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('晴天'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.immersive);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('immersive-artwork-backdrop')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings configures vinyl artwork display styles and spectrum artwork styles',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-music');

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('vinyl-artwork-vinyl_disc')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('vinyl-artwork-vinyl_disc')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vinyl-artwork-vinyl_disc')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vinylArtworkStyle, VinylArtworkDisplayStyle.vinylDisc);

      await tester.tap(find.byKey(const ValueKey('vinyl-artwork-fullscreen')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vinylArtworkStyle, VinylArtworkDisplayStyle.fullscreen);

      await tester.ensureVisible(find.byKey(const ValueKey('vinyl-artwork-immersive')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vinyl-artwork-immersive')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vinylArtworkStyle, VinylArtworkDisplayStyle.immersive);

      await tester.ensureVisible(find.byKey(const ValueKey('player-style-spectrum')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('player-style-spectrum')));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('spectrum-artwork-standard')),
        200,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('spectrum-artwork-standard')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('spectrum-artwork-standard')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.standard);

      await tester.tap(find.byKey(const ValueKey('spectrum-artwork-fullscreen')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.fullscreen);

      await tester.ensureVisible(find.byKey(const ValueKey('spectrum-artwork-immersive')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('spectrum-artwork-immersive')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.spectrumArtworkStyle, SpectrumArtworkDisplayStyle.immersive);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('spectrum-background-blur-switch')),
        200,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('spectrum-background-blur-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('spectrum-background-blur-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.spectrumBackgroundBlurEnabled, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings spectrum style preview stays inside the thumbnail box',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-music');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('player-style-spectrum')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('player-style-spectrum')));
      await tester.pump(const Duration(milliseconds: 100));

      final previewBox = tester.getRect(find.byKey(const ValueKey('player-style-spectrum')));
      final spectrumRect = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('player-style-spectrum')),
          matching: find.byKey(const ValueKey('music-spectrum-bar')),
        ),
      );
      expect(spectrumRect.left, greaterThanOrEqualTo(previewBox.left));
      expect(spectrumRect.right, lessThanOrEqualTo(previewBox.right));
      expect(spectrumRect.width, lessThanOrEqualTo(52));
      expect(tester.takeException(), isNull);
    });

    testWidgets('music spectrum bar animates only when playing and visible', (tester) async {
      Widget buildBar({required bool isPlaying, required bool isVisible}) {
        return MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: SizedBox(
                width: 280,
                child: MusicSpectrumBar(
                  isPlaying: isPlaying,
                  isVisible: isVisible,
                  primaryColor: const Color(0xFF0EA5E9),
                  secondaryColor: const Color(0xFF38BDF8),
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildBar(isPlaying: true, isVisible: true));
      await tester.pump();
      expect(find.byKey(const ValueKey('music-spectrum-bar')), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(buildBar(isPlaying: false, isVisible: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(buildBar(isPlaying: true, isVisible: false));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(buildBar(isPlaying: true, isVisible: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings switches home bottom card between quick apps and music card',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      var openPlayerCalls = 0;
      var playPauseCalls = 0;
      var nextCalls = 0;
      var previousCalls = 0;
      var payload = <String, Object?>{
        'hasPermission': true,
        'connected': true,
        'hasActiveMedia': true,
        'isKuwo': true,
        'packageName': 'cn.kuwo.kwmusiccar',
        'appName': '酷我音乐',
        'title': '晴天',
        'artist': '周杰伦',
        'album': '叶惠美',
        'lyricHint': '',
        'isPlaying': true,
        'durationMs': 269000,
        'positionMs': 32000,
        'artworkBase64': null,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') return payload;
        if (call.method == 'setArtworkFetchConfig') return true;
        if (call.method == 'openPlayer') {
          openPlayerCalls += 1;
          return true;
        }
        if (call.method == 'playPause') {
          playPauseCalls += 1;
          payload = <String, Object?>{...payload, 'isPlaying': !(payload['isPlaying'] as bool)};
          return true;
        }
        if (call.method == 'next') {
          nextCalls += 1;
          payload = <String, Object?>{...payload, 'title': '七里香', 'artist': '周杰伦'};
          return true;
        }
        if (call.method == 'previous') {
          previousCalls += 1;
          return true;
        }
        if (call.method == 'startSpectrumCapture') return false;
        if (call.method == 'stopSpectrumCapture') return true;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('高德地图'), findsOneWidget);
      expect(find.text('分屏桌面'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-music-card')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.text('主页卡片设置'),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-card-mode-music_card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('快捷APP'), findsOneWidget);
      expect(find.text('音乐卡片'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-card-mode-music_card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeShowMusicCard, isTrue);
      expect(controller.homeShowQuickApps, isTrue);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-music-card')), findsOneWidget);
      expect(find.text('高德地图'), findsOneWidget);
      expect(find.text('分屏桌面'), findsOneWidget);
      expect(find.textContaining('晴天'), findsOneWidget);
      expect(find.textContaining('周杰伦'), findsOneWidget);
      expect(find.byKey(const ValueKey('vinyl-turntable-cover')), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('music-spectrum-bar')),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('home-music-play-pause')));
      await tester.pump();
      expect(playPauseCalls, 1);
      expect(find.byIcon(Icons.play_arrow_rounded), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('home-music-next')));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(nextCalls, 1);
      expect(find.textContaining('七里香'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-music-prev')));
      await tester.pump();
      expect(previousCalls, 1);

      await tester.tap(find.byKey(const ValueKey('home-music-card-open')));
      await tester.pump();
      expect(openPlayerCalls, 1);

      await controller.setMusicPlayerStyle(MusicPlayerStyle.spectrum);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('music-spectrum-bar')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('vinyl-turntable-cover')),
        ),
        findsNothing,
      );

      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.standard);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('music-spectrum-bar')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('vinyl-turntable-cover')),
        ),
        findsOneWidget,
      );

      await controller.setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle.none);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-music-card')),
          matching: find.byKey(const ValueKey('music-spectrum-bar')),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.ensureVisible(find.byKey(const ValueKey('home-card-mode-music_card')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('home-card-mode-music_card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeShowMusicCard, isFalse);
      expect(controller.homeShowQuickApps, isTrue);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-music-card')), findsNothing);
      expect(find.text('高德地图'), findsOneWidget);
      expect(find.text('分屏桌面'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home music card stays overflow-free on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, false);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-music-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-wifi-status')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings switches home bottom card to vehicle card and displays live CAN/GPS metrics',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const vehicleChannel = MethodChannel('daiz_launcher/vehicle');
      const vehicleStreamChannel = MethodChannel('daiz_launcher/vehicle_stream');
      var syncedGps = true;
      var syncedActions = <String>[];
      final probeModeCalls = <bool>[];
      var snapshot = <String, Object?>{
        'canConnected': true,
        'activeSource': 'broadcast:com.nwd.canbus.DATA',
        'speedKmh': 62.0,
        'speedSource': 'can',
        'gear': 'D',
        'isReverse': false,
        'frontLeftDoor': false,
        'frontRightDoor': false,
        'rearLeftDoor': false,
        'rearRightDoor': false,
        'trunkOpen': false,
        'hoodOpen': false,
        'rpm': 1850,
        'batteryVoltage': 13.8,
        'fuelConsumption': 7.4,
        'fuelLevelPercent': 75,
        'mileageKm': 42310.0,
        'outdoorTempC': 22.0,
        'driverSeatbeltBuckled': true,
        'handbrakeEngaged': true,
        'acOn': true,
        'acRecircOn': true,
        'acSyncOn': true,
        'acAirInfoOn': true,
        'acFanLevel': 5,
        'acLeftTempLabel': 'High',
        'acRightTempLabel': 'High',
        'updatedAtMs': 1700000000000,
      };

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, (call) async {
        if (call.method == 'getSnapshot') return snapshot;
        if (call.method == 'setGpsFallbackEnabled') {
          final args = call.arguments as Map<dynamic, dynamic>;
          syncedGps = args['enabled'] as bool;
          return true;
        }
        if (call.method == 'setCarInfoRefreshPolicy') return true;
        if (call.method == 'setCustomActions') {
          final args = call.arguments as Map<dynamic, dynamic>;
          syncedActions = (args['actions'] as List<dynamic>).cast<String>();
          return true;
        }
        if (call.method == 'hasLocationPermission') return true;
        if (call.method == 'setProbeMode') {
          final args = call.arguments as Map<dynamic, dynamic>;
          probeModeCalls.add(args['enabled'] as bool);
          return true;
        }
        if (call.method == 'getDiagnostics') {
          return <String, Object?>{
            'receiverRegistered': true,
            'listeningActionCount': 42,
            'customActions': syncedActions,
            'gpsFallbackEnabled': syncedGps,
            'hasLocationPermission': true,
            'gpsActive': false,
            'canConnected': true,
            'activeSource': 'broadcast:com.nwd.canbus.DATA',
            'lastBroadcastAction': 'com.nwd.canbus.DATA',
            'lastFrameHex': '2E 41 02 01',
            'receivedBroadcastCount': 8,
            'detectedCanPackages': ['com.nwd.canbus (1.0)'],
            'systemProperties': {
              'ro.board.platform': 't3',
              'persist.nwd.can.type': 'rzc_vw',
            },
            'snapshot': snapshot,
            'logs': [
              <String, Object?>{
                'timestampMs': 1700000000000,
                'source': 'broadcast',
                'action': 'com.nwd.canbus.DATA',
                'summary': 'speed=62, gear=D',
                'hex': '2E 41 02 01',
              },
            ],
            'probeText':
                '[核心原厂包扫描健康度]\n- com.nwd.kernel: apk=可读, dex=1\n[Service / AIDL 只读绑定探测 (1)]\n- com.nwd.kernel/.KernelService: 可连接!',
            'reportText': '=== K2001N CAN REPORT ===',
          };
        }
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        vehicleStreamChannel,
        (call) async => null,
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleStreamChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 到设置页切换为「车辆信息卡片」
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-card-mode-vehicle_card')),
        300,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-card-mode-vehicle_card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('车辆信息卡片'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-card-mode-vehicle_card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeShowVehicleCard, isTrue);
      expect(controller.homeShowQuickApps, isTrue);

      // 切回主页查看车辆信息卡片，快捷APP默认同屏保留
      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-card')), findsOneWidget);
      expect(find.text('高德地图'), findsOneWidget);
      expect(find.text('62'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-speed-source')), findsNothing);
      expect(find.text('CAN'), findsNothing);
      expect(find.text('待机'), findsNothing);
      expect(find.text('挡位 D'), findsNothing);
      expect(find.text('车门已全关'), findsOneWidget);
      expect(find.text('13.8V'), findsNothing);
      expect(find.text('1850rpm'), findsOneWidget);
      expect(find.text('22°C'), findsNothing);
      expect(find.text('7.4L/100'), findsOneWidget);
      expect(find.text('42310km'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-metric-fuel_consumption')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-metric-mileage')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-seatbelt')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac-recirc')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac-sync')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac-air')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-handbrake')), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      expect(find.text('5档'), findsOneWidget);
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-seatbelt'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-recirc'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-sync'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-air'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-handbrake'))).color,
        kVehicleStatusOk,
      );

      // 模拟原生推送车门打开与倒挡状态
      snapshot = <String, Object?>{
        ...snapshot,
        'speedKmh': 8.0,
        'speedSource': 'gps',
        'gear': 'R',
        'isReverse': true,
        'frontLeftDoor': true,
        'trunkOpen': true,
        'driverSeatbeltBuckled': false,
        'handbrakeEngaged': false,
        'acOn': false,
        'acRecircOn': false,
        'acSyncOn': false,
        'acAirInfoOn': false,
      };
      final envelope = const StandardMethodCodec().encodeSuccessEnvelope(snapshot);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'daiz_launcher/vehicle_stream',
        envelope,
        (_) {},
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('8'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-speed-source')), findsNothing);
      expect(find.text('GPS'), findsNothing);
      expect(find.text('挡位 R'), findsNothing);
      expect(find.text('未关：主驾门 · 后备箱'), findsOneWidget);
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-seatbelt'))).color,
        kVehicleStatusAlert,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-recirc'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-sync'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-ac-air'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('home-vehicle-handbrake'))).color,
        kVehicleStatusDisabled,
      );

      // 回到设置页关闭部分车辆显示项（车速、转速、行驶里程），验证主页同步隐藏对应项
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('vehicle-card-items-panel')),
        250,
        scrollable: settingsPageScrollable(),
      );
      expect(find.byKey(const ValueKey('vehicle-item-tile-gear')), findsNothing);
      expect(find.byKey(const ValueKey('vehicle-item-tile-voltage')), findsNothing);
      expect(find.byKey(const ValueKey('vehicle-item-tile-outdoor_temp')), findsNothing);
      expect(find.byKey(const ValueKey('vehicle-item-tile-handbrake')), findsOneWidget);
      expect(find.byKey(const ValueKey('vehicle-item-tile-driver_seatbelt')), findsOneWidget);
      expect(find.byKey(const ValueKey('vehicle-item-tile-ac_info')), findsOneWidget);
      expect(controller.vehicleShowHandbrake, isTrue);
      await tester.ensureVisible(find.byKey(const ValueKey('vehicle-item-tile-speed')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vehicle-item-tile-speed')));
      await tester.ensureVisible(find.byKey(const ValueKey('vehicle-item-tile-rpm')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vehicle-item-tile-rpm')));
      await tester.ensureVisible(find.byKey(const ValueKey('vehicle-item-tile-mileage')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vehicle-item-tile-mileage')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vehicleShowSpeed, isFalse);
      expect(controller.vehicleShowRpm, isFalse);
      expect(controller.vehicleShowMileage, isFalse);
      expect(find.byKey(const ValueKey('vehicle-items-reset')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-speed')), findsNothing);
      expect(find.byKey(const ValueKey('home-vehicle-handbrake')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-seatbelt')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac-sync')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-ac-air')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-door-status')), findsOneWidget);
      expect(find.text('13.8V'), findsNothing);
      expect(find.text('1850rpm'), findsNothing);
      expect(find.text('42310km'), findsNothing);
      expect(find.byKey(const ValueKey('home-vehicle-metric-mileage')), findsNothing);
      expect(find.text('7.4L/100'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-metric-fuel_consumption')), findsOneWidget);
      expect(find.text('5档'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.ensureVisible(find.byKey(const ValueKey('vehicle-item-tile-handbrake')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vehicle-item-tile-handbrake')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vehicleShowHandbrake, isFalse);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-handbrake')), findsNothing);
      expect(find.byKey(const ValueKey('home-vehicle-seatbelt')), findsOneWidget);

      await controller.setVehicleCardItemVisible(VehicleCardItem.handbrake, true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-handbrake')), findsOneWidget);

      // 全部关闭后展示精简隐藏提示，再通过「全部开启」恢复
      for (final item in VehicleCardItem.values) {
        await controller.setVehicleCardItemVisible(item, false);
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-empty-hint')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-handbrake')), findsNothing);
      expect(find.byKey(const ValueKey('home-vehicle-ac-sync')), findsNothing);
      expect(find.byKey(const ValueKey('home-vehicle-ac-air')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.ensureVisible(find.byKey(const ValueKey('vehicle-items-reset')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('vehicle-items-reset')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.vehicleShowSpeed, isTrue);
      expect(controller.vehicleShowHandbrake, isTrue);
      expect(controller.vehicleShowRpm, isTrue);
      expect(controller.vehicleShowMileage, isTrue);

      // 回到设置页验证 CAN 诊断面板与自定义 Action 保存
      await openSettingsTab(tester, 'settings-tab-diag');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('open-vehicle-diagnostics')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('custom-can-actions-input')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(
        find.byKey(const ValueKey('custom-can-actions-input')),
        'com.nwd.canbus.DATA, com.custom.CAR',
      );
      await tester.tap(find.byKey(const ValueKey('save-custom-can-actions')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.customCanActions, ['com.nwd.canbus.DATA', 'com.custom.CAR']);
      expect(syncedActions, ['com.nwd.canbus.DATA', 'com.custom.CAR']);

      await tester.tap(find.byKey(const ValueKey('open-vehicle-diagnostics')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('K2001N / 睿志诚 CAN 诊断详情'), findsOneWidget);
      expect(find.text('点击刷新后开始诊断'), findsOneWidget);
      expect(find.text('com.nwd.canbus (1.0)'), findsNothing);
      expect(find.byKey(const ValueKey('copy-vehicle-diag-report')), findsNothing);
      expect(probeModeCalls, isEmpty);

      await tester.tap(find.byKey(const ValueKey('start-vehicle-diagnostics')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const ValueKey('vehicle-diagnostics-list')), findsOneWidget);
      expect(find.text('com.nwd.canbus (1.0)'), findsOneWidget);
      expect(find.byKey(const ValueKey('copy-vehicle-diag-report')), findsOneWidget);
      expect(probeModeCalls, [true]);

      final diagList = find.byKey(const ValueKey('vehicle-diagnostics-list'));
      await tester.scrollUntilVisible(
        find.text('persist.nwd.can.type：'),
        80,
        scrollable: find.descendant(of: diagList, matching: find.byType(Scrollable)),
      );
      expect(find.text('rzc_vw'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('[核心原厂包扫描健康度]'),
        80,
        scrollable: find.descendant(of: diagList, matching: find.byType(Scrollable)),
      );
      expect(find.textContaining('[Service / AIDL 只读绑定探测 (1)]'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(probeModeCalls, [true, false]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home vehicle card stays overflow-free on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);
      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, false);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-wifi-status')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home media cards stay bottom aligned with wifi unless quick apps are shown',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, false);
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      var wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      var vehicle = tester.getRect(find.byKey(const ValueKey('home-vehicle-card')));
      expect(vehicle.bottom, closeTo(wifi.bottom, 1));
      expect(find.byKey(const ValueKey('home-music-card')), findsNothing);
      final vehicleHeight = vehicle.height;

      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, false);
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      var music = tester.getRect(find.byKey(const ValueKey('home-music-card')));
      expect(music.bottom, closeTo(wifi.bottom, 1));
      expect(music.height, closeTo(vehicleHeight, 1));

      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      music = tester.getRect(find.byKey(const ValueKey('home-music-card')));
      vehicle = tester.getRect(find.byKey(const ValueKey('home-vehicle-card')));
      expect(music.bottom, closeTo(wifi.bottom, 1));
      expect(vehicle.bottom, closeTo(wifi.bottom, 1));
      expect(music.height, closeTo(vehicle.height, 1));
      expect(music.top, closeTo(vehicle.top, 1));

      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      music = tester.getRect(find.byKey(const ValueKey('home-music-card')));
      vehicle = tester.getRect(find.byKey(const ValueKey('home-vehicle-card')));
      expect(music.bottom, lessThan(wifi.top));
      expect(vehicle.bottom, lessThan(wifi.top));
      expect(music.height, closeTo(vehicle.height, 1));
      expect(find.text('高德地图'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home music and vehicle cards stay side by side on 1024 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(1024, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, false);
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      final wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      final music = tester.getRect(find.byKey(const ValueKey('home-music-card')));
      final vehicle = tester.getRect(find.byKey(const ValueKey('home-vehicle-card')));
      expect(music.top, closeTo(vehicle.top, 1));
      expect(music.bottom, closeTo(wifi.bottom, 1));
      expect(vehicle.bottom, closeTo(wifi.bottom, 1));
      expect(music.width, lessThan(360));
      expect(tester.takeException(), isNull);
    });

    testWidgets('home can show multiple lit cards together on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-music-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-card')), findsOneWidget);
      expect(find.text('高德地图'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-wifi-status')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('home music and vehicle cards stay bottom aligned with wifi on compact screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.quickApps, false);
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      final wifi = tester.getRect(find.byKey(const ValueKey('home-wifi-status')));
      final music = tester.getRect(find.byKey(const ValueKey('home-music-card')));
      final vehicle = tester.getRect(find.byKey(const ValueKey('home-vehicle-card')));
      expect(music.bottom, closeTo(wifi.bottom, 1));
      expect(vehicle.bottom, closeTo(wifi.bottom, 1));
      expect(music.top, closeTo(vehicle.top, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can customize up to 4 home quick apps from the app list',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/system');
      final launched = <String>[];
      final mockApps = [
        <String, String>{
          'packageName': 'com.example.navi',
          'label': '测试导航',
          'iconPath': '',
        },
        <String, String>{
          'packageName': 'com.example.radio',
          'label': '测试电台',
          'iconPath': '',
        },
        <String, String>{
          'packageName': 'com.example.weather',
          'label': '测试天气',
          'iconPath': '',
        },
      ];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getInstalledApps') return mockApps;
        if (call.method == 'launchApp') {
          final args = call.arguments as Map<dynamic, dynamic>;
          launched.add(args['packageName'] as String);
          return true;
        }
        if (call.method == 'getWifiConnected') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-home');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-quick-apps-panel')),
        280,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-quick-app-add')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('已选 3/4'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-quick-app-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-quick-app-picker')), findsOneWidget);
      expect(find.text('测试导航'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-quick-app-option-com.example.navi')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeQuickApps.length, 4);
      expect(controller.isHomeQuickAppSelected('com.example.navi'), isTrue);

      await tester.tap(find.byKey(const ValueKey('home-quick-app-option-com.example.radio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.homeQuickApps.length, 4);
      expect(controller.isHomeQuickAppSelected('com.example.radio'), isFalse);
      expect(find.text('快捷APP最多选择 4 个'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-quick-app-picker-done')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const ValueKey('home-quick-app-remove-internal.kuwo')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('home-quick-app-remove-internal.kuwo')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.isHomeQuickAppSelected('internal.kuwo'), isFalse);
      expect(controller.homeQuickApps.length, 3);

      await tester.tap(find.byKey(const ValueKey('home-quick-app-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('home-quick-app-option-com.example.radio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.isHomeQuickAppSelected('com.example.radio'), isTrue);
      await tester.tap(find.byKey(const ValueKey('home-quick-app-picker-done')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('测试导航'), findsOneWidget);
      expect(find.text('测试电台'), findsOneWidget);
      expect(find.text('酷我音乐'), findsNothing);
      expect(find.text('高德地图'), findsOneWidget);

      await tester.tap(find.text('测试导航'));
      await tester.pump();
      expect(launched, ['com.example.navi']);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'settings enables vehicle card under dashboard clock with independent item toggles',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const vehicleChannel = MethodChannel('daiz_launcher/vehicle');
      const vehicleStreamChannel = MethodChannel('daiz_launcher/vehicle_stream');
      final snapshot = <String, Object?>{
        'canConnected': true,
        'activeSource': 'broadcast:com.nwd.canbus.DATA',
        'speedKmh': 54.0,
        'speedSource': 'can',
        'gear': 'D',
        'isReverse': false,
        'frontLeftDoor': false,
        'frontRightDoor': false,
        'rearLeftDoor': false,
        'rearRightDoor': false,
        'trunkOpen': false,
        'hoodOpen': false,
        'rpm': 1620,
        'batteryVoltage': 14.1,
        'fuelConsumption': 6.8,
        'fuelLevelPercent': 80,
        'mileageKm': 31200.0,
        'outdoorTempC': 19.0,
        'driverSeatbeltBuckled': true,
        'handbrakeEngaged': true,
        'acOn': false,
        'acRecircOn': false,
        'acSyncOn': false,
        'acAirInfoOn': false,
        'acFanLevel': 3,
        'acLeftTempLabel': '22.0',
        'acRightTempLabel': '24.0',
        'updatedAtMs': 1700000000000,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, (call) async {
        if (call.method == 'getSnapshot') return snapshot;
        if (call.method == 'setGpsFallbackEnabled') return true;
        if (call.method == 'setCustomActions') return true;
        if (call.method == 'hasLocationPermission') return true;
        if (call.method == 'setCarInfoRefreshPolicy') return true;
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        vehicleStreamChannel,
        (call) async => null,
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleStreamChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.vehicleCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      // 默认桌面时钟卡片不展示车辆信息
      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('dashboard-vehicle-card')), findsNothing);

      // 到设置页「时钟壁纸与字体」开启桌面时钟下方车辆信息卡片
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-appearance');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('dashboard-clock-vehicle-switch')),
        280,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('dashboard-clock-vehicle-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('dashboard-vehicle-items-panel')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dashboard-clock-vehicle-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.dashboardClockShowVehicleInfo, isTrue);
      expect(find.byKey(const ValueKey('dashboard-vehicle-items-panel')), findsOneWidget);

      // 仅关闭桌面时钟卡片里的「实时车速」和「行驶里程」，主页开关应保持开启
      await tester.ensureVisible(find.byKey(const ValueKey('dashboard-vehicle-item-tile-speed')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dashboard-vehicle-item-tile-speed')));
      await tester.ensureVisible(find.byKey(const ValueKey('dashboard-vehicle-item-tile-mileage')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dashboard-vehicle-item-tile-mileage')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(controller.isDashboardVehicleItemVisible(VehicleCardItem.speed), isFalse);
      expect(controller.isDashboardVehicleItemVisible(VehicleCardItem.mileage), isFalse);
      expect(controller.vehicleShowSpeed, isTrue);
      expect(controller.vehicleShowMileage, isTrue);

      // 验证持久化的独立性
      final reloaded = LauncherSettingsController();
      await reloaded.load();
      expect(reloaded.dashboardClockShowVehicleInfo, isTrue);
      expect(reloaded.isDashboardVehicleItemVisible(VehicleCardItem.speed), isFalse);
      expect(reloaded.isDashboardVehicleItemVisible(VehicleCardItem.mileage), isFalse);
      expect(reloaded.vehicleShowSpeed, isTrue);
      expect(reloaded.vehicleShowMileage, isTrue);

      // 切到分屏桌面，验证圆角卡片展示且隐藏了车速与里程，其余项正常展示
      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('dashboard-vehicle-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-speed')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-vehicle-metric-mileage')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-vehicle-metric-fuel_consumption')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-gear')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-vehicle-door-status')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-metric-voltage')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-vehicle-seatbelt')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-ac-recirc')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-ac')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-ac-sync')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-ac-air')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-vehicle-handbrake')), findsOneWidget);
      expect(find.text('14.1V'), findsNothing);
      expect(find.text('1620rpm'), findsOneWidget);
      expect(find.text('22°/24°'), findsOneWidget);
      expect(find.text('3档'), findsOneWidget);
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-seatbelt'))).color,
        kVehicleStatusOk,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-ac-recirc'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-ac'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-ac-sync'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-ac-air'))).color,
        kVehicleStatusDisabled,
      );
      expect(
        tester.widget<VehicleStatusIcon>(find.byKey(const ValueKey('dashboard-vehicle-handbrake'))).color,
        kVehicleStatusOk,
      );

      // 切回主页，主页的车速与里程仍正常展示
      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home-vehicle-speed')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-metric-mileage')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-vehicle-metric-fuel_consumption')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard clock vehicle card stays overflow-free on compact 800x400 car screen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setDefaultEntryPage(DefaultEntryPage.dashboard);
      await controller.setWeatherFormat(WeatherDisplayFormat.detailed);
      await controller.setDashboardClockShowVehicleInfo(true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('dashboard-vehicle-card')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can toggle CAN diagnostic HTTP transfer service', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const vehicleChannel = MethodChannel('daiz_launcher/vehicle');
      var httpRunning = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, (call) async {
        if (call.method == 'getSnapshot') {
          return <String, Object?>{
            'canConnected': false,
            'speedSource': 'none',
          };
        }
        if (call.method == 'setGpsFallbackEnabled') return true;
        if (call.method == 'setCustomActions') return true;
        if (call.method == 'hasLocationPermission') return false;
        if (call.method == 'setCarInfoRefreshPolicy') return true;
        if (call.method == 'startDiagHttpServer') {
          httpRunning = true;
          return <String, Object?>{
            'running': true,
            'port': 8765,
            'urls': ['http://192.168.43.1:8765'],
            'rootPath': '/storage/emulated/0/Android/data/com.daiz.daiz_launcher/files/nwd_export',
            'error': '',
          };
        }
        if (call.method == 'stopDiagHttpServer') {
          httpRunning = false;
          return <String, Object?>{
            'running': false,
            'port': 8765,
            'urls': <String>[],
            'rootPath': '/storage/emulated/0/Android/data/com.daiz.daiz_launcher/files/nwd_export',
            'error': '',
          };
        }
        if (call.method == 'getDiagHttpServerStatus') {
          return <String, Object?>{
            'running': httpRunning,
            'port': 8765,
            'urls': httpRunning ? ['http://192.168.43.1:8765'] : <String>[],
            'rootPath': '/storage/emulated/0/Android/data/com.daiz.daiz_launcher/files/nwd_export',
            'error': '',
          };
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      await openSettingsTab(tester, 'settings-tab-diag');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('diag-http-server-switch')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('diag-http-server-switch')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('HTTP 传输服务'), findsOneWidget);
      expect(controller.diagHttpServerEnabled, isFalse);

      await tester.tap(find.byKey(const ValueKey('diag-http-server-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.diagHttpServerEnabled, isTrue);
      expect(httpRunning, isTrue);
      expect(find.text('http://192.168.43.1:8765'), findsOneWidget);
      expect(find.byKey(const ValueKey('copy-diag-http-url')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('diag-http-server-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.diagHttpServerEnabled, isFalse);
      expect(httpRunning, isFalse);
      expect(find.text('http://192.168.43.1:8765'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can switch CarInfo refresh interval among 2/5/10 seconds',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const vehicleChannel = MethodChannel('daiz_launcher/vehicle');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, (call) async {
        if (call.method == 'getSnapshot') {
          return <String, Object?>{
            'canConnected': false,
            'speedSource': 'none',
          };
        }
        if (call.method == 'setGpsFallbackEnabled') return true;
        if (call.method == 'setCustomActions') return true;
        if (call.method == 'hasLocationPermission') return false;
        if (call.method == 'setCarInfoRefreshPolicy') return true;
        if (call.method == 'getDiagnostics') {
          return <String, Object?>{
            'receiverRegistered': true,
            'listeningActionCount': 0,
            'customActions': <String>[],
            'gpsFallbackEnabled': true,
            'hasLocationPermission': false,
            'gpsActive': false,
            'canConnected': false,
            'activeSource': '',
            'lastBroadcastAction': '',
            'lastFrameHex': '',
            'receivedBroadcastCount': 0,
            'detectedCanPackages': <String>[],
            'systemProperties': <String, String>{},
            'snapshot': <String, Object?>{
              'canConnected': false,
              'speedSource': 'none',
            },
            'logs': <Object?>[],
            'probeText': '',
            'reportText': '',
          };
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      await openSettingsTab(tester, 'settings-tab-diag');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('car-info-refresh-2000')),
        350,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('car-info-refresh-2000')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('车辆信息刷新频率'), findsOneWidget);
      expect(controller.carInfoRefreshIntervalMs, 2000);

      await tester.tap(find.byKey(const ValueKey('car-info-refresh-5000')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.carInfoRefreshIntervalMs, 5000);

      await tester.tap(find.byKey(const ValueKey('car-info-refresh-10000')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.carInfoRefreshIntervalMs, 10000);

      await tester.tap(find.byKey(const ValueKey('car-info-refresh-2000')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.carInfoRefreshIntervalMs, 2000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pauses CarInfo refresh on settings and apps, resumes on home and dashboard',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const vehicleChannel = MethodChannel('daiz_launcher/vehicle');
      final policyCalls = <Map<String, Object?>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, (call) async {
        if (call.method == 'setCarInfoRefreshPolicy') {
          final args = Map<dynamic, dynamic>.from(call.arguments as Map);
          policyCalls.add({
            'enabled': args['enabled'] as bool,
            'intervalMs': args['intervalMs'] as int,
          });
          return true;
        }
        if (call.method == 'getSnapshot') {
          return <String, Object?>{
            'canConnected': false,
            'speedSource': 'none',
          };
        }
        if (call.method == 'setGpsFallbackEnabled') return true;
        if (call.method == 'setCustomActions') return true;
        if (call.method == 'hasLocationPermission') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(vehicleChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      expect(policyCalls, isNotEmpty);
      expect(policyCalls.last['enabled'], isTrue);
      expect(policyCalls.last['intervalMs'], 2000);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(policyCalls.last['enabled'], isFalse);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(policyCalls.last['enabled'], isTrue);

      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(policyCalls.last['enabled'], isTrue);

      await tester.tap(find.byKey(const ValueKey('dock-tab-apps')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(policyCalls.last['enabled'], isFalse);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(policyCalls.last['enabled'], isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can enable debug logs and view recorded launch failures',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/system');
      var debugEnabled = false;
      var logs = '2026-12-30 10:31:02.123 [W] DaiZWifi: openWifiSettings failed';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'setDebugLogEnabled') {
            debugEnabled = call.arguments['enabled'] == true;
            return true;
          }
          if (call.method == 'getDebugLogs') return logs;
          if (call.method == 'clearDebugLogs') {
            logs = '';
            return true;
          }
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setPerformanceTier(PerformanceTier.low);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-diag');

      expect(find.byKey(const ValueKey('debug-log-switch')), findsOneWidget);
      expect(controller.debugLogEnabled, isFalse);

      await tester.tap(find.byKey(const ValueKey('debug-log-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.debugLogEnabled, isTrue);
      expect(debugEnabled, isTrue);

      await tester.tap(find.byKey(const ValueKey('open-debug-logs')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('DEBUG 日志'), findsWidgets);
      expect(find.textContaining('openWifiSettings failed'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('copy-debug-logs')));
      await tester.pump();
      expect(find.text('已复制 DEBUG 日志'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings tabs stay expanded on wide screens and show arrows when narrow',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('settings-tab-basic')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-tab-diag')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-tab-arrow-left')), findsNothing);
      expect(find.byKey(const ValueKey('settings-tab-arrow-right')), findsNothing);

      tester.view.physicalSize = const Size(640, 400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('settings-tab-arrow-left')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-tab-arrow-right')), findsOneWidget);
      expect(find.text('基础设置'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-tab-arrow-right')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await openSettingsTab(tester, 'settings-tab-diag');
      expect(find.text('DEBUG 日志'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('low performance tier disables press feedback, switch motion, and popup transitions',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Switch), findsWidgets);
      expect(find.byType(LauncherInstantSwitch), findsNothing);
      final mediumTheme = Theme.of(tester.element(find.byType(Scaffold).first));
      expect(mediumTheme.splashFactory, isNot(same(NoSplash.splashFactory)));

      await controller.setPerformanceTier(PerformanceTier.low);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(controller.reduceUiMotion, isTrue);

      final lowTheme = Theme.of(tester.element(find.byType(Scaffold).first));
      expect(lowTheme.splashFactory, same(NoSplash.splashFactory));
      expect(lowTheme.splashColor, Colors.transparent);
      expect(lowTheme.highlightColor, Colors.transparent);
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(LauncherInstantSwitch), findsWidgets);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('theme-custom-color')),
        180,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('theme-custom-color')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('theme-custom-color')));
      await tester.pump();
      expect(find.text('色盘自定义主题'), findsOneWidget);
      final dialogRoute = ModalRoute.of(
        tester.element(find.text('色盘自定义主题')),
      )!;
      expect(dialogRoute.animation!.status, AnimationStatus.completed);
      expect(dialogRoute.animation!.value, 1.0);
      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(find.text('色盘自定义主题'), findsNothing);

      expect(controller.use24Hour, isTrue);
      await tester.scrollUntilVisible(
        find.text('使用 24 小时制时钟'),
        180,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.text('使用 24 小时制时钟'));
      await tester.pump();
      await tester.tap(find.text('使用 24 小时制时钟'));
      await tester.pump();
      expect(controller.use24Hour, isFalse);
      final hourTile = find.ancestor(
        of: find.text('使用 24 小时制时钟'),
        matching: find.byType(LauncherSwitchListTile),
      );
      final instantSwitch = tester.widget<LauncherInstantSwitch>(
        find.descendant(
          of: hourTile,
          matching: find.byType(LauncherInstantSwitch),
        ),
      );
      expect(instantSwitch.value, isFalse);

      await tester.scrollUntilVisible(
        find.text('立即释放图片缓存'),
        180,
        scrollable: settingsPageScrollable(),
      );
      await tester.ensureVisible(find.text('立即释放图片缓存'));
      await tester.pump();
      await tester.tap(find.text('立即释放图片缓存'));
      await tester.pump();
      expect(find.text('已清理图片内存缓存'), findsOneWidget);
      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.animation?.status, AnimationStatus.completed);
      expect(snackBar.animation?.value, 1.0);
      expect(tester.takeException(), isNull);
    });
  });

  group('Builtin music source tests', () {
    tearDown(() {
      BuiltinMusicNav.close();
    });

    test('playlist store always keeps 喜欢 and can create custom playlists', () async {
      final dir = await Directory.systemTemp.createTemp('builtin_music_playlist');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = MusicPlaylistStore(
        storageFile: File('${dir.path}${Platform.pathSeparator}playlists.json'),
      );
      await store.load();
      expect(store.playlists, isNotEmpty);
      expect(store.liked.id, MusicPlaylist.likedId);
      expect(store.liked.name, '喜欢');
      expect(store.hasCustomPlaylists, isFalse);

      const song = MusicSong(
        source: 'kw',
        id: '1',
        name: '晴天',
        singer: '周杰伦',
      );
      await store.toggleLiked(song);
      expect(store.isLiked(song), isTrue);

      await store.createPlaylist('驾车');
      expect(store.hasCustomPlaylists, isTrue);
      expect(store.playlists.any((item) => item.name == '驾车'), isTrue);
    });

    test('history store keeps recent songs and last playback session', () async {
      final dir = await Directory.systemTemp.createTemp('builtin_music_history');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = MusicHistoryStore(
        recentFile: File('${dir.path}${Platform.pathSeparator}recent.json'),
        sessionFile: File('${dir.path}${Platform.pathSeparator}session.json'),
      );
      await store.load();
      const first = MusicSong(source: 'kw', id: '1', name: '晴天', singer: '周杰伦');
      const second = MusicSong(source: 'wy', id: '2', name: '七里香', singer: '周杰伦');
      await store.addRecent(first);
      await store.addRecent(second);
      await store.addRecent(first);
      await store.saveSession(
        const MusicPlaybackSession(
          current: first,
          queue: [first, second],
          queueIndex: 0,
          positionMs: 32000,
          durationMs: 269000,
        ),
      );

      final reloaded = MusicHistoryStore(
        recentFile: File('${dir.path}${Platform.pathSeparator}recent.json'),
        sessionFile: File('${dir.path}${Platform.pathSeparator}session.json'),
      );
      await reloaded.load();
      expect(reloaded.recent.map((song) => song.name).toList(), ['晴天', '七里香']);
      expect(reloaded.session.current?.name, '晴天');
      expect(reloaded.session.positionMs, 32000);
      expect(reloaded.session.queue.length, 2);
    });

    test('url resolver rejects known kuwo placeholder clips', () {
      final resolver = MusicUrlResolver();
      expect(
        resolver.isLikelyStub(totalBytes: 181521, durationMs: 269000),
        isTrue,
      );
      expect(
        resolver.isLikelyStub(totalBytes: 101273, durationMs: 175000),
        isTrue,
      );
      expect(
        resolver.isLikelyStub(totalBytes: 2809795, durationMs: 175000),
        isFalse,
      );
    });

    test('cache store evicts oldest files after exceeding the size limit', () async {
      final dir = await Directory.systemTemp.createTemp('builtin_music_cache');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = MusicCacheStore(maxBytes: 12, rootDirectory: dir);
      final older = File('${dir.path}${Platform.pathSeparator}old.audio');
      final newer = File('${dir.path}${Platform.pathSeparator}new.audio');
      await older.writeAsBytes(List<int>.filled(8, 1));
      await newer.writeAsBytes(List<int>.filled(8, 2));
      await older.setLastModified(DateTime.now().subtract(const Duration(minutes: 5)));
      await newer.setLastModified(DateTime.now());
      store.markPlaying(newer.path);

      await store.evictIfNeeded();

      expect(await older.exists(), isFalse);
      expect(await newer.exists(), isTrue);
      expect(await store.currentBytes(), lessThanOrEqualTo(12));
    });

    test('play mode cycles sequential shuffle and repeat one', () {
      expect(BuiltinPlayMode.sequential.next, BuiltinPlayMode.shuffle);
      expect(BuiltinPlayMode.shuffle.next, BuiltinPlayMode.repeatOne);
      expect(BuiltinPlayMode.repeatOne.next, BuiltinPlayMode.sequential);
      expect(BuiltinPlayMode.fromStorage('shuffle'), BuiltinPlayMode.shuffle);
      expect(BuiltinPlayMode.fromStorage('unknown'), BuiltinPlayMode.sequential);
      expect(nextSequentialIndex(2, 3), 0);
      expect(previousSequentialIndex(0, 3), 2);
    });

    test('shuffle cursor walks every song before reshuffling', () {
      final cursor = BuiltinShuffleCursor();
      cursor.rebuild(length: 4, currentIndex: 1, random: Random(7));
      expect(cursor.order.first, 1);
      expect(cursor.order.toSet(), {0, 1, 2, 3});

      final seen = <int>{1};
      var current = 1;
      for (var i = 0; i < 3; i++) {
        current = cursor.next(length: 4, currentIndex: current, random: Random(7));
        seen.add(current);
      }
      expect(seen, {0, 1, 2, 3});
      final previous = cursor.previous(length: 4, currentIndex: current, random: Random(7));
      expect(previous, isNot(current));
    });

    test('cache store finds existing files saved with audio extensions', () async {
      final dir = await Directory.systemTemp.createTemp('builtin_music_cache_ext');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      const song = MusicSong(source: 'wy', id: '28403111', name: 'Demons', singer: 'Imagine Dragons');
      final store = MusicCacheStore(rootDirectory: dir);
      final file = await store.cacheFile(song, '128k', ext: 'mp3');
      await file.writeAsBytes(List<int>.filled(16, 1));

      final found = await store.existingFile(song, '128k');
      expect(found, isNotNull);
      expect(found!.path.endsWith('.mp3'), isTrue);
    });

    testWidgets('builtin music source switches dashboard and home open entry',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const mediaChannel = MethodChannel('daiz_launcher/media');
      var openPlayerCalls = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'getMediaState') {
          return <String, Object?>{
            'hasPermission': true,
            'connected': false,
            'hasActiveMedia': false,
            'isKuwo': false,
            'packageName': '',
            'appName': '',
            'title': '',
            'artist': '',
            'album': '',
            'lyricHint': '',
            'isPlaying': false,
            'durationMs': 0,
            'positionMs': 0,
            'artworkBase64': null,
          };
        }
        if (call.method == 'setArtworkFetchConfig') return true;
        if (call.method == 'openPlayer') {
          openPlayerCalls += 1;
          return true;
        }
        if (call.method == 'playPause') return true;
        if (call.method == 'startSpectrumCapture') return false;
        if (call.method == 'stopSpectrumCapture') return true;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(mediaChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setHomeCardVisible(HomeBottomCardMode.musicCard, true);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('酷我音乐'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('打开酷我'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-basic');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('music-source-builtin')),
        240,
        scrollable: settingsPageScrollable(),
      );
      await tester.tap(find.byKey(const ValueKey('music-source-builtin')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.musicSource, MusicSource.builtin);
      expect(find.byKey(const ValueKey('lx-download-proxy-gh_proxy_org')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lx-download-proxy-ghproxy_net')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.lxDownloadProxy, LxDownloadProxy.ghproxyNet);

      await tester.tap(find.byKey(const ValueKey('dock-tab-dashboard')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('打开音乐'), findsOneWidget);
      expect(find.text('打开酷我'), findsNothing);
      expect(find.text('内置音乐 · 待机'), findsOneWidget);

      await tester.tap(find.text('打开音乐'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(openPlayerCalls, 0);
      expect(find.byKey(const ValueKey('builtin-music-close')), findsOneWidget);
      expect(find.text('搜索网易云 / QQ / 酷我'), findsOneWidget);
      expect(find.text('最近播放'), findsOneWidget);
      expect(find.byKey(const ValueKey('builtin-music-play-mode')), findsOneWidget);
      expect(find.byTooltip('顺序播放'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('builtin-music-play-mode')));
      await tester.pump();
      expect(find.byTooltip('随机播放'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('builtin-music-play-mode')));
      await tester.pump();
      expect(find.byTooltip('循环单首'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('builtin-music-play-mode')));
      await tester.pump();
      expect(find.byTooltip('顺序播放'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('builtin-music-close')));
      await tester.pump();
      expect(find.byKey(const ValueKey('builtin-music-close')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dock-tab-home')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('内置音乐'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('home-music-card-open')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(openPlayerCalls, 0);
      expect(find.byKey(const ValueKey('builtin-music-search-field')), findsOneWidget);
    });

    testWidgets('basic settings check update asks confirmation then downloads and installs',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('daiz_launcher/system');
      const updateEvents = EventChannel('daiz_launcher/update_events');
      var downloadCalls = 0;
      var installCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'downloadUpdateApk') {
            downloadCalls += 1;
            return '/tmp/daiz-update.apk';
          }
          if (call.method == 'installUpdateApk') {
            installCalls += 1;
            return true;
          }
          return null;
        },
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        updateEvents,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            events.success(<String, int>{'received': 16 * 1024 * 1024, 'total': 32 * 1024 * 1024});
          },
        ),
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(updateEvents, null);
      });

      SharedPreferences.setMockInitialValues({});
      final controller = LauncherSettingsController();
      await controller.load();
      await controller.setPerformanceTier(PerformanceTier.low);

      await tester.pumpWidget(DaiZLauncherApp(settings: controller));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('dock-tab-settings')));
      await tester.pump(const Duration(milliseconds: 100));
      await openSettingsTab(tester, 'settings-tab-basic');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-check-update')),
        240,
        scrollable: settingsPageScrollable(),
      );

      expect(find.text('检查更新'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-check-update')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('下载更新'), findsOneWidget);
      expect(downloadCalls, 0);

      await tester.tap(find.byKey(const ValueKey('update-confirm-cancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('下载更新'), findsNothing);
      expect(downloadCalls, 0);
      expect(installCalls, 0);

      await tester.tap(find.byKey(const ValueKey('settings-check-update')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('update-confirm-download')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(downloadCalls, 1);
      expect(installCalls, 1);
      expect(find.text('已打开安装界面'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> _leaveAndReturnToLauncher(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump(const Duration(milliseconds: 100));
}
