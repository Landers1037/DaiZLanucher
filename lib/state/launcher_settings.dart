import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daiz_launcher/services/native_bridge.dart';

enum PerformanceTier {
  low('low', '低档（2GB 极速）', '关闭模糊、点击反馈与弹窗过渡，静止0帧，离页即释放3D内存', 20 * 1024 * 1024),
  medium('medium', '中档（均衡推荐）', '适度分辨率缩放与按需渲染，兼顾流畅度与内存', 35 * 1024 * 1024),
  high('high', '高档（高画质）', '原生分辨率+抗锯齿与细腻玻璃拟态效果', 60 * 1024 * 1024);

  const PerformanceTier(this.key, this.label, this.description, this.imageCacheBytes);

  final String key;
  final String label;
  final String description;
  final int imageCacheBytes;

  static PerformanceTier fromKey(String? key) {
    return PerformanceTier.values.firstWhere(
      (e) => e.key == key,
      orElse: () => PerformanceTier.medium,
    );
  }
}

enum LauncherThemePreset {
  hyperBlue(
    'hyper_blue',
    '极境蔚蓝',
    Color(0xFF38BDF8),
    Color(0xFF0EA5E9),
    Color(0xFF0A1424),
    Color(0xFF132238),
  ),
  auroraCyan(
    'aurora_cyan',
    '极光青翠',
    Color(0xFF2DD4BF),
    Color(0xFF14B8A6),
    Color(0xFF081B1B),
    Color(0xFF102A2A),
  ),
  amberGold(
    'amber_gold',
    '流光琥珀',
    Color(0xFFFBBF24),
    Color(0xFFF59E0B),
    Color(0xFF1A140B),
    Color(0xFF292013),
  ),
  crimsonSport(
    'crimson_sport',
    '赛道赤红',
    Color(0xFFFB7185),
    Color(0xFFE11D48),
    Color(0xFF1C0C12),
    Color(0xFF2B141C),
  ),
  titaniumMist(
    'titanium_mist',
    '钛银智灰',
    Color(0xFF94A3B8),
    Color(0xFF64748B),
    Color(0xFF0E1116),
    Color(0xFF1A1F28),
  );

  const LauncherThemePreset(
    this.key,
    this.label,
    this.accent,
    this.accentDeep,
    this.surfaceBase,
    this.surfaceCard,
  );

  final String key;
  final String label;
  final Color accent;
  final Color accentDeep;
  final Color surfaceBase;
  final Color surfaceCard;

  static LauncherThemePreset fromKey(String? key) {
    return LauncherThemePreset.values.firstWhere(
      (e) => e.key == key,
      orElse: () => LauncherThemePreset.hyperBlue,
    );
  }
}

class LauncherTheme {
  const LauncherTheme({
    required this.accent,
    required this.accentDeep,
    required this.surfaceBase,
    required this.surfaceCard,
  });

  final Color accent;
  final Color accentDeep;
  final Color surfaceBase;
  final Color surfaceCard;

  factory LauncherTheme.fromPreset(LauncherThemePreset preset) {
    return LauncherTheme(
      accent: preset.accent,
      accentDeep: preset.accentDeep,
      surfaceBase: preset.surfaceBase,
      surfaceCard: preset.surfaceCard,
    );
  }

  /// 根据用户在色盘中选定的强调色，生成配套的深色表面与高亮色。
  factory LauncherTheme.fromAccent(Color color) {
    final opaque = color.withValues(alpha: 1);
    final hsv = HSVColor.fromColor(opaque);
    final accentHsv = hsv.value < 0.52 ? hsv.withValue(0.58) : hsv;
    final accent = hsv.value < 0.52 ? accentHsv.toColor() : opaque;
    final accentDeep = accentHsv
        .withSaturation(accentHsv.saturation.clamp(0.28, 1.0))
        .withValue((accentHsv.value * 0.82).clamp(0.42, 0.90))
        .toColor();
    final surfaceBase = HSVColor.fromAHSV(
      1,
      accentHsv.hue,
      (accentHsv.saturation * 0.52).clamp(0.10, 0.58),
      0.10,
    ).toColor();
    final surfaceCard = HSVColor.fromAHSV(
      1,
      accentHsv.hue,
      (accentHsv.saturation * 0.46).clamp(0.08, 0.52),
      0.16,
    ).toColor();
    return LauncherTheme(
      accent: accent,
      accentDeep: accentDeep,
      surfaceBase: surfaceBase,
      surfaceCard: surfaceCard,
    );
  }
}

enum WeatherDisplayFormat {
  compact('compact', '简洁（仅温度与天气）'),
  standard('standard', '标准（图标+城市+温度）'),
  detailed('detailed', '详细（含体感、湿度与风速）');

  const WeatherDisplayFormat(this.key, this.label);

  final String key;
  final String label;

  static WeatherDisplayFormat fromKey(String? key) {
    return WeatherDisplayFormat.values.firstWhere(
      (e) => e.key == key,
      orElse: () => WeatherDisplayFormat.standard,
    );
  }
}

enum DefaultEntryPage {
  home('home', '主页', '打开桌面或从其他应用返回后停留在主页'),
  dashboard('dashboard', '桌面', '打开桌面或从其他应用返回后停留在分屏桌面'),
  apps('apps', '应用库', '打开桌面或从其他应用返回后停留在应用库');

  const DefaultEntryPage(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static DefaultEntryPage fromKey(String? key) {
    return DefaultEntryPage.values.firstWhere(
      (e) => e.key == key,
      orElse: () => DefaultEntryPage.home,
    );
  }
}

enum AppLibraryLayoutMode {
  verticalScroll('vertical_scroll', '上下垂直滚动', '单页纵向网格连续滑动浏览全部应用'),
  horizontalPaged('horizontal_paged', '横向分页切换', '左右滑动翻页切换，底部带页码指示器');

  const AppLibraryLayoutMode(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static AppLibraryLayoutMode fromKey(String? key) {
    return AppLibraryLayoutMode.values.firstWhere(
      (e) => e.key == key,
      orElse: () => AppLibraryLayoutMode.verticalScroll,
    );
  }
}

enum HomeBottomCardMode {
  quickApps('quick_apps', '快捷APP', '主页展示可自定义快捷入口，最多4个应用'),
  musicCard('music_card', '音乐卡片', '主页展示横条形播放器，可直接控制当前音乐'),
  vehicleCard('vehicle_card', '车辆信息卡片', '主页展示实时车速、车门、安全带、空调与车辆基础信息');

  const HomeBottomCardMode(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static HomeBottomCardMode fromKey(String? key) {
    return HomeBottomCardMode.values.firstWhere(
      (e) => e.key == key,
      orElse: () => HomeBottomCardMode.quickApps,
    );
  }
}

class HomeQuickApp {
  const HomeQuickApp({
    required this.packageName,
    required this.label,
  });

  static const dashboardPackage = 'internal.dashboard';
  static const amapPackage = 'internal.amap';
  static const kuwoPackage = 'internal.kuwo';

  static const dashboard = HomeQuickApp(
    packageName: dashboardPackage,
    label: '分屏桌面',
  );
  static const amap = HomeQuickApp(
    packageName: amapPackage,
    label: '高德地图',
  );
  static const kuwo = HomeQuickApp(
    packageName: kuwoPackage,
    label: '酷我音乐',
  );

  static const builtinShortcuts = <HomeQuickApp>[amap, kuwo, dashboard];
  static const defaults = <HomeQuickApp>[amap, kuwo, dashboard];

  final String packageName;
  final String label;

  bool get isDashboard => packageName == dashboardPackage;
  bool get isAmapFallback => packageName == amapPackage;
  bool get isKuwoFallback => packageName == kuwoPackage;
  bool get isBuiltin => isDashboard || isAmapFallback || isKuwoFallback;

  String displayLabel(MusicSource source) {
    if (isKuwoFallback && source == MusicSource.builtin) return '内置音乐';
    return label;
  }

  Map<String, String> toJson() => {
        'packageName': packageName,
        'label': label,
      };

  static HomeQuickApp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final packageName = (raw['packageName'] as String?)?.trim() ?? '';
    if (packageName.isEmpty) return null;
    final label = (raw['label'] as String?)?.trim();
    return HomeQuickApp(
      packageName: packageName,
      label: (label == null || label.isEmpty) ? packageName : label,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HomeQuickApp &&
      other.packageName == packageName &&
      other.label == label;

  @override
  int get hashCode => Object.hash(packageName, label);
}

enum VehicleCardItem {
  speed('speed', '实时车速', '显示车速数字'),
  handbrake('handbrake', '手刹状态', '用图标显示手刹是否拉起'),
  doors('doors', '车门状态', '显示车门与后备箱开关状态'),
  driverSeatbelt('driver_seatbelt', '主驾驶安全带', '用图标显示主驾驶安全带是否系上'),
  acInfo('ac_info', '空调信息', '显示内外循环、温度、A/C、SYNC、吹风与风速挡位'),
  rpm('rpm', '发动机转速', '显示发动机转速 (rpm)'),
  fuelConsumption('fuel_consumption', '百公里油耗', '显示实时/平均油耗 (L/100)'),
  mileage('mileage', '行驶里程', '显示总里程或续航 (km)');

  const VehicleCardItem(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  String get storageKey => 'vehicle_card_item_$key';
}

enum HomeCarModel {
  tiguan2014(
    'tiguan_2014',
    '2014 款大众途观',
    'assets/models/tiguan_2014.glb',
    '默认 · 曜石黑 SUV',
  ),
  porscheBoxster2010(
    'porsche_boxster_2010',
    '2010 保时捷 Boxster Spyder',
    'assets/models/2010_porsche_boxster_spyder.glb',
    '经典珍珠白敞篷跑车',
  ),
  porsche911Turbo2002(
    'porsche_911_turbo_2002',
    '2002 保时捷 911 Turbo (996)',
    'assets/models/porsche_911_turbo_2002.glb',
    '赤红涡轮跑车（FBX 转换接入）',
  );

  const HomeCarModel(this.key, this.label, this.assetPath, this.subtitle);

  final String key;
  final String label;
  final String assetPath;
  final String subtitle;

  static HomeCarModel fromKey(String? key) {
    return HomeCarModel.values.firstWhere(
      (e) => e.key == key,
      orElse: () => HomeCarModel.tiguan2014,
    );
  }
}

enum HomeCar2dSilhouette {
  sedan('sedan', '轿车', '当前流线侧视'),
  suv('suv', 'SUV', '凯迪拉克 XT5'),
  mpv('mpv', 'MPV', '商务座舱'),
  sports('sports', '跑车', '经典保时捷 911');

  const HomeCar2dSilhouette(this.key, this.label, this.subtitle);

  final String key;
  final String label;
  final String subtitle;

  static HomeCar2dSilhouette fromKey(String? key) {
    return HomeCar2dSilhouette.values.firstWhere(
      (e) => e.key == key,
      orElse: () => HomeCar2dSilhouette.sedan,
    );
  }
}

class HomeCar2dPaletteColors {
  const HomeCar2dPaletteColors({
    required this.neon,
    required this.neonCore,
    required this.headLamp,
    required this.tailGlow,
    required this.tail,
  });

  final Color neon;
  final Color neonCore;
  final Color headLamp;
  final Color tailGlow;
  final Color tail;
}

enum HomeCar2dPalette {
  followTheme('follow_theme', '跟随主题'),
  neonCyanPurple(
    'neon_cyan_purple',
    '霓虹青紫',
    neon: Color(0xFF7290FD),
    neonCore: Color(0xFFC4D0FE),
    headLamp: Color(0xFFFFF4FF),
    tailGlow: Color(0xFFFF4FD8),
    tail: Color(0xFFFF7AE8),
  ),
  iceBlue(
    'ice_blue',
    '冰晶蔚蓝',
    neon: Color(0xFF38BDF8),
    neonCore: Color(0xFFBAE6FD),
    headLamp: Color(0xFFF0F9FF),
    tailGlow: Color(0xFF0EA5E9),
    tail: Color(0xFF7DD3FC),
  ),
  amberGold(
    'amber_gold',
    '熔金琥珀',
    neon: Color(0xFFFBBF24),
    neonCore: Color(0xFFFDE68A),
    headLamp: Color(0xFFFFF7E6),
    tailGlow: Color(0xFFFB923C),
    tail: Color(0xFFFDBA74),
  ),
  crimsonSport(
    'crimson_sport',
    '赛道赤红',
    neon: Color(0xFFFB7185),
    neonCore: Color(0xFFFECDD3),
    headLamp: Color(0xFFFFF1F2),
    tailGlow: Color(0xFFE11D48),
    tail: Color(0xFFFB7185),
  ),
  auroraGreen(
    'aurora_green',
    '极光翠绿',
    neon: Color(0xFF2DD4BF),
    neonCore: Color(0xFF99F6E4),
    headLamp: Color(0xFFECFDF5),
    tailGlow: Color(0xFF34D399),
    tail: Color(0xFF6EE7B7),
  ),
  moonSilver(
    'moon_silver',
    '皓月银白',
    neon: Color(0xFFE2E8F0),
    neonCore: Color(0xFFF8FAFC),
    headLamp: Color(0xFFFFFFFF),
    tailGlow: Color(0xFFC4B5FD),
    tail: Color(0xFFDDD6FE),
  );

  const HomeCar2dPalette(
    this.key,
    this.label, {
    this.neon,
    this.neonCore,
    this.headLamp,
    this.tailGlow,
    this.tail,
  });

  final String key;
  final String label;
  final Color? neon;
  final Color? neonCore;
  final Color? headLamp;
  final Color? tailGlow;
  final Color? tail;

  Color previewColor(Color accent) => resolve(accent).neon;

  HomeCar2dPaletteColors resolve(Color accent) {
    if (this == HomeCar2dPalette.followTheme) {
      final mixed = Color.lerp(accent, const Color(0xFF8B7CFF), 0.70)!;
      return HomeCar2dPaletteColors(
        neon: mixed,
        neonCore: Color.lerp(mixed, Colors.white, 0.58)!,
        headLamp: const Color(0xFFFFF4FF),
        tailGlow: const Color(0xFFFF4FD8),
        tail: const Color(0xFFFF7AE8),
      );
    }
    return HomeCar2dPaletteColors(
      neon: neon!,
      neonCore: neonCore!,
      headLamp: headLamp!,
      tailGlow: tailGlow!,
      tail: tail!,
    );
  }

  static HomeCar2dPalette fromKey(String? key) {
    return HomeCar2dPalette.values.firstWhere(
      (e) => e.key == key,
      orElse: () => HomeCar2dPalette.followTheme,
    );
  }
}

class ClockBuiltinWallpaper {
  const ClockBuiltinWallpaper(this.key, this.label, this.assetPath);

  final String key;
  final String label;
  final String assetPath;

  static const values = [
    ClockBuiltinWallpaper('default', '海边依偎', 'assets/wallpaper/wallpaper.jpg'),
    ClockBuiltinWallpaper('meadow', '草地骑行', 'assets/wallpaper/1.jpg'),
    ClockBuiltinWallpaper('flowers', '花田小憩', 'assets/wallpaper/2.jpg'),
    ClockBuiltinWallpaper('ferris', '摩天轮', 'assets/wallpaper/3.jpg'),
    ClockBuiltinWallpaper('stickers', '圆点贴纸', 'assets/wallpaper/4.jpeg'),
    ClockBuiltinWallpaper('pool', '泳池时光', 'assets/wallpaper/5.jpeg'),
  ];

  static const defaultWallpaper = ClockBuiltinWallpaper(
    'default',
    '海边依偎',
    'assets/wallpaper/wallpaper.jpg',
  );

  static ClockBuiltinWallpaper fromKey(String? key) {
    return values.firstWhere(
      (e) => e.key == key,
      orElse: () => defaultWallpaper,
    );
  }
}

enum BackgroundPreset {
  skyHorizon('sky_horizon', '晴空海平线（图1风格）', [Color(0xFF0C5D99), Color(0xFF2187C6), Color(0xFF91CEEE)]),
  deepNight('deep_night', '深夜极光暗调', [Color(0xFF050A14), Color(0xFF0D1B2A), Color(0xFF1B263B)]),
  emeraldForest('emerald_forest', '苍翠深林', [Color(0xFF071B18), Color(0xFF0F352E), Color(0xFF1C5347)]),
  sunsetHorizon('sunset_horizon', '暮色琥珀', [Color(0xFF1D101B), Color(0xFF471F2E), Color(0xFF884332)]),
  customImage('custom_image', '本地自定义图片', [Color(0xFF0B111A), Color(0xFF152030), Color(0xFF1F2F46)]);

  const BackgroundPreset(this.key, this.label, this.gradientColors);

  final String key;
  final String label;
  final List<Color> gradientColors;

  static BackgroundPreset fromKey(String? key) {
    return BackgroundPreset.values.firstWhere(
      (e) => e.key == key,
      orElse: () => BackgroundPreset.skyHorizon,
    );
  }
}

enum MusicSource {
  kuwo('kuwo', '车机酷我音乐', '打开并控制车机已安装的酷我音乐'),
  builtin('builtin', '内置音乐', '使用车机内置播放器搜索并播放音乐');

  const MusicSource(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static MusicSource fromKey(String? key) {
    return MusicSource.values.firstWhere(
      (e) => e.key == key,
      orElse: () => MusicSource.kuwo,
    );
  }
}

enum LxDownloadProxy {
  ghProxyOrg(
    'gh_proxy_org',
    'gh-proxy.org',
    'https://gh-proxy.org/',
  ),
  ghpCi(
    'ghp_ci',
    'ghp.ci',
    'https://ghp.ci/',
  ),
  ghproxyNet(
    'ghproxy_net',
    'ghproxy.net',
    'https://ghproxy.net/',
  );

  const LxDownloadProxy(this.key, this.label, this.prefix);

  final String key;
  final String label;
  final String prefix;

  static const rawLatestJsUrl =
      'https://raw.githubusercontent.com/pdone/lx-music-source/main/allinone/latest.js';

  String get latestJsUrl => '$prefix$rawLatestJsUrl';

  static LxDownloadProxy fromKey(String? key) {
    return LxDownloadProxy.values.firstWhere(
      (e) => e.key == key,
      orElse: () => LxDownloadProxy.ghProxyOrg,
    );
  }
}

enum MusicPlayerStyle {
  vinyl('vinyl', '唱片', '保留唱片机与专辑封面的经典播放器样式'),
  spectrum('spectrum', '音乐频谱', '在播放进度上方展示随音乐律动的频谱条');

  const MusicPlayerStyle(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static MusicPlayerStyle fromKey(String? key) {
    return MusicPlayerStyle.values.firstWhere(
      (e) => e.key == key,
      orElse: () => MusicPlayerStyle.vinyl,
    );
  }
}

enum VinylArtworkDisplayStyle {
  standard('standard', '默认封面', '左侧圆角正方形小封面，右侧展示歌名与歌手'),
  vinylDisc('vinyl_disc', '唱片封面', '在旋转唱片中心展示圆形歌曲封面图'),
  fullscreen('fullscreen', '全屏封面', '以圆角正方形形式在播放条上方占满宽度展示歌曲封面'),
  immersive('immersive', '沉浸式封面', '以歌曲封面铺满整个播放器卡片，歌名与播控叠在封面上');

  const VinylArtworkDisplayStyle(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static VinylArtworkDisplayStyle fromKey(String? key) {
    return VinylArtworkDisplayStyle.values.firstWhere(
      (e) => e.key == key,
      orElse: () => VinylArtworkDisplayStyle.standard,
    );
  }
}

enum SpectrumArtworkDisplayStyle {
  none('none', '无封面', '不展示封面，仅显示歌名与歌手'),
  standard('standard', '默认封面', '左侧圆角正方形小封面，右侧展示歌名与歌手'),
  fullscreen('fullscreen', '全屏封面', '在控制器上方满宽展示歌曲封面，频谱叠在封面底部'),
  immersive('immersive', '沉浸式封面', '以歌曲封面铺满整个播放器卡片，频谱叠在封面上');

  const SpectrumArtworkDisplayStyle(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static SpectrumArtworkDisplayStyle fromKey(String? key) {
    return SpectrumArtworkDisplayStyle.values.firstWhere(
      (e) => e.key == key,
      orElse: () => SpectrumArtworkDisplayStyle.none,
    );
  }
}

enum SpectrumColorMode {
  solid('solid', '纯色'),
  gradient('gradient', '渐变色');

  const SpectrumColorMode(this.key, this.label);

  final String key;
  final String label;

  static SpectrumColorMode fromKey(String? key) {
    return SpectrumColorMode.values.firstWhere(
      (e) => e.key == key,
      orElse: () => SpectrumColorMode.gradient,
    );
  }
}

enum SpectrumColorPreset {
  followTheme('follow_theme', '跟随主题', Color(0xFF0EA5E9), Color(0xFF38BDF8), SpectrumColorMode.gradient),
  neonCyanPurple('neon_cyan_purple', '霓虹青紫', Color(0xFF22D3EE), Color(0xFFA855F7), SpectrumColorMode.gradient),
  sunsetGold('sunset_gold', '落日熔金', Color(0xFFF59E0B), Color(0xFFFB7185), SpectrumColorMode.gradient),
  auroraGreenBlue('aurora_green_blue', '极光绿蓝', Color(0xFF34D399), Color(0xFF38BDF8), SpectrumColorMode.gradient),
  sakuraPurple('sakura_purple', '樱粉紫韵', Color(0xFFF9A8D4), Color(0xFFC084FC), SpectrumColorMode.gradient),
  pearlWhite('pearl_white', '极简莹白', Color(0xFFF8FAFC), Color(0xFFE2E8F0), SpectrumColorMode.solid);

  const SpectrumColorPreset(
    this.key,
    this.label,
    this.primaryColor,
    this.secondaryColor,
    this.mode,
  );

  final String key;
  final String label;
  final Color primaryColor;
  final Color secondaryColor;
  final SpectrumColorMode mode;

  static SpectrumColorPreset fromKey(String? key) {
    return SpectrumColorPreset.values.firstWhere(
      (e) => e.key == key,
      orElse: () => SpectrumColorPreset.followTheme,
    );
  }
}

enum DefaultArtworkStyle {
  vinylTurntable('vinyl_turntable', '唱片机', '缓慢转动的复古黑胶/白胶唱片机样式'),
  classicIcon('classic_icon', '经典图标', '简洁唱片图标占位样式');

  const DefaultArtworkStyle(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static DefaultArtworkStyle fromKey(String? key) {
    return DefaultArtworkStyle.values.firstWhere(
      (e) => e.key == key,
      orElse: () => DefaultArtworkStyle.vinylTurntable,
    );
  }
}

enum TurntableCoverSize {
  compact('compact', '小（侧边）', '唱片机与歌名左右并排，保持紧凑布局'),
  medium('medium', '中（加大）', '加大侧边唱片机尺寸，兼顾封面与文字'),
  large('large', '大（全宽）', '如图2占满卡片宽度居中展示唱片机，歌名在下方显示');

  const TurntableCoverSize(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static TurntableCoverSize fromKey(String? key) {
    return TurntableCoverSize.values.firstWhere(
      (e) => e.key == key,
      orElse: () => TurntableCoverSize.compact,
    );
  }
}

enum VinylTurntablePreset {
  pearlWhite('pearl_white', '珍珠白', Color(0xFFF1F4F8), Color(0xFFDDE2E8)),
  obsidianBlack('obsidian_black', '经典黑胶', Color(0xFF1A1E26), Color(0xFF2B313D)),
  champagneGold('champagne_gold', '香槟流金', Color(0xFFF6EFE2), Color(0xFFE3D5BE)),
  sakuraPink('sakura_pink', '樱花粉釉', Color(0xFFFCEFF4), Color(0xFFEBD2DD)),
  mintCyan('mint_cyan', '冰川薄荷', Color(0xFFECF8F6), Color(0xFFCFE6E3)),
  midnightBlue('midnight_blue', '深海靛蓝', Color(0xFF1E3252), Color(0xFF15233A));

  const VinylTurntablePreset(this.key, this.label, this.discColor, this.baseColor);

  final String key;
  final String label;
  final Color discColor;
  final Color baseColor;

  static VinylTurntablePreset fromKey(String? key) {
    return VinylTurntablePreset.values.firstWhere(
      (e) => e.key == key,
      orElse: () => VinylTurntablePreset.pearlWhite,
    );
  }
}

Color deriveTurntableBaseColor(Color discColor) {
  final opaque = discColor.withValues(alpha: 1);
  final isDark = opaque.computeLuminance() < 0.35;
  if (isDark) {
    return Color.lerp(opaque, const Color(0xFF475569), 0.34)!;
  }
  return Color.lerp(opaque, const Color(0xFF94A3B8), 0.24)!;
}

class LauncherSettingsController extends ChangeNotifier {
  static const _kThemePreset = 'theme_preset';
  static const _kUseCustomTheme = 'use_custom_theme';
  static const _kCustomThemeAccent = 'custom_theme_accent';
  static const _kCustomThemeSurfaceBase = 'custom_theme_surface_base';
  static const _kCustomThemeSurfaceCard = 'custom_theme_surface_card';
  static const _kCornerRadius = 'corner_radius';
  static const _kShowWeather = 'show_weather';
  static const _kWeatherFormat = 'weather_format';
  static const _kWeatherCity = 'weather_city';
  static const _kWeatherLat = 'weather_lat';
  static const _kWeatherLon = 'weather_lon';
  static const _kUseFahrenheit = 'use_fahrenheit';
  static const _kUse24Hour = 'use_24_hour';
  static const _kPerformanceTier = 'performance_tier';
  static const _kAutoRotate3d = 'auto_rotate_3d';
  static const _kHomeBgPreset = 'home_bg_preset';
  static const _kHomeBgImagePath = 'home_bg_image_path';
  static const _kAppsBgPreset = 'apps_bg_preset';
  static const _kAppsBgImagePath = 'apps_bg_image_path';
  static const _kBgDimOpacity = 'bg_dim_opacity';
  static const _kCustomModelPath = 'custom_model_path';
  static const _kHomeCarModel = 'home_car_model';
  static const _kHomeCar2dSilhouette = 'home_car_2d_silhouette';
  static const _kHomeCar2dPalette = 'home_car_2d_palette';
  static const _kForceCar2dDisplay = 'force_car_2d_display';
  static const _kAppLibraryLayout = 'app_library_layout';
  static const _kHomeBottomCardMode = 'home_bottom_card_mode';
  static const _kHomeShowQuickApps = 'home_show_quick_apps';
  static const _kHomeShowMusicCard = 'home_show_music_card';
  static const _kHomeShowVehicleCard = 'home_show_vehicle_card';
  static const _kHomeQuickApps = 'home_quick_apps';
  static const maxHomeQuickApps = 4;
  static const _kDefaultEntryPage = 'default_entry_page';
  static const _kDockBadgeText = 'dock_badge_text';
  static const _kClockWallpaperPath = 'clock_wallpaper_path';
  static const _kClockBuiltinWallpaper = 'clock_builtin_wallpaper';
  static const _kClockFontSize = 'clock_font_size';
  static const _kClockFontWeight = 'clock_font_weight';
  static const _kHomeClockFontSize = 'home_clock_font_size';
  static const _kHomeClockFontWeight = 'home_clock_font_weight';
  static const _kArtworkFetchSource = 'artwork_fetch_source';
  static const _kCustomArtworkExtraKeys = 'custom_artwork_extra_keys';
  static const _kDefaultArtworkStyle = 'default_artwork_style';
  static const _kTurntableCoverSize = 'turntable_cover_size';
  static const _kTurntableColorPreset = 'turntable_color_preset';
  static const _kUseCustomTurntableColor = 'use_custom_turntable_color';
  static const _kCustomTurntableDiscColor = 'custom_turntable_disc_color';
  static const _kCustomTurntableBaseColor = 'custom_turntable_base_color';
  static const _kMusicSource = 'music_source';
  static const _kLxDownloadProxy = 'lx_download_proxy';
  static const _kMusicPlayerStyle = 'music_player_style';
  static const _kVinylArtworkStyle = 'vinyl_artwork_style';
  static const _kShowSpectrumCover = 'show_spectrum_cover';
  static const _kSpectrumArtworkStyle = 'spectrum_artwork_style';
  static const _kSpectrumBackgroundBlurEnabled = 'spectrum_background_blur_enabled';
  static const _kSpectrumColorMode = 'spectrum_color_mode';
  static const _kSpectrumColorPreset = 'spectrum_color_preset';
  static const _kUseCustomSpectrumColor = 'use_custom_spectrum_color';
  static const _kCustomSpectrumPrimaryColor = 'custom_spectrum_primary_color';
  static const _kCustomSpectrumSecondaryColor = 'custom_spectrum_secondary_color';
  static const _kGpsSpeedFallbackEnabled = 'gps_speed_fallback_enabled';
  static const _kCarInfoRefreshIntervalMs = 'car_info_refresh_interval_ms';
  static const defaultCarInfoRefreshIntervalMs = 2000;
  static const carInfoRefreshIntervalOptions = <int>[2000, 5000, 10000];
  static const _kDiagHttpServerEnabled = 'diag_http_server_enabled';
  static const _kDebugLogEnabled = 'debug_log_enabled';
  static const _kCustomCanActions = 'custom_can_actions';
  static const _kDashboardClockShowVehicleInfo = 'dashboard_clock_show_vehicle_info';
  static const defaultClockWallpaperAsset = 'assets/wallpaper/wallpaper.jpg';
  static const defaultClockFontSize = 64.0;
  static const defaultClockFontWeight = 300;
  static const minClockFontSize = 40.0;
  static const maxClockFontSize = 92.0;
  static const defaultHomeClockFontSize = 52.0;
  static const defaultHomeClockFontWeight = 300;
  static const minHomeClockFontSize = 32.0;
  static const maxHomeClockFontSize = 84.0;
  static const clockFontWeightOptions = [200, 300, 400, 500, 600, 700];

  SharedPreferences? _prefs;

  LauncherThemePreset _themePreset = LauncherThemePreset.hyperBlue;
  bool _useCustomTheme = false;
  Color _customAccent = LauncherThemePreset.hyperBlue.accent;
  Color? _customSurfaceBase;
  Color? _customSurfaceCard;
  double _cornerRadius = 18.0;
  bool _showWeather = true;
  WeatherDisplayFormat _weatherFormat = WeatherDisplayFormat.standard;
  String _weatherCity = '北京';
  double _weatherLat = 39.9042;
  double _weatherLon = 116.4074;
  bool _useFahrenheit = false;
  bool _use24Hour = true;
  PerformanceTier _performanceTier = PerformanceTier.medium;
  bool _autoRotate3d = false;
  BackgroundPreset _homeBgPreset = BackgroundPreset.skyHorizon;
  String? _homeBgImagePath;
  BackgroundPreset _appsBgPreset = BackgroundPreset.deepNight;
  String? _appsBgImagePath;
  double _bgDimOpacity = 0.25;
  String? _customModelPath;
  HomeCarModel _homeCarModel = HomeCarModel.tiguan2014;
  HomeCar2dSilhouette _homeCar2dSilhouette = HomeCar2dSilhouette.sedan;
  HomeCar2dPalette _homeCar2dPalette = HomeCar2dPalette.followTheme;
  bool _forceCar2dDisplay = false;
  AppLibraryLayoutMode _appLibraryLayout = AppLibraryLayoutMode.verticalScroll;
  bool _homeShowQuickApps = true;
  bool _homeShowMusicCard = false;
  bool _homeShowVehicleCard = false;
  List<HomeQuickApp> _homeQuickApps = List<HomeQuickApp>.unmodifiable(HomeQuickApp.defaults);
  DefaultEntryPage _defaultEntryPage = DefaultEntryPage.home;
  String _dockBadgeText = 'CAR';
  String? _clockWallpaperPath;
  ClockBuiltinWallpaper _clockBuiltinWallpaper = ClockBuiltinWallpaper.defaultWallpaper;
  double _clockFontSize = defaultClockFontSize;
  int _clockFontWeight = defaultClockFontWeight;
  double _homeClockFontSize = defaultHomeClockFontSize;
  int _homeClockFontWeight = defaultHomeClockFontWeight;
  MediaArtworkSource _artworkFetchSource = MediaArtworkSource.auto;
  List<String> _customArtworkExtraKeys = const [];
  DefaultArtworkStyle _defaultArtworkStyle = DefaultArtworkStyle.vinylTurntable;
  TurntableCoverSize _turntableCoverSize = TurntableCoverSize.compact;
  VinylTurntablePreset _turntableColorPreset = VinylTurntablePreset.pearlWhite;
  bool _useCustomTurntableColor = false;
  Color _customTurntableDiscColor = VinylTurntablePreset.pearlWhite.discColor;
  Color? _customTurntableBaseColor;
  MusicSource _musicSource = MusicSource.kuwo;
  LxDownloadProxy _lxDownloadProxy = LxDownloadProxy.ghProxyOrg;
  MusicPlayerStyle _musicPlayerStyle = MusicPlayerStyle.vinyl;
  VinylArtworkDisplayStyle _vinylArtworkStyle = VinylArtworkDisplayStyle.standard;
  bool _showSpectrumCover = false;
  SpectrumArtworkDisplayStyle _spectrumArtworkStyle = SpectrumArtworkDisplayStyle.none;
  bool _spectrumBackgroundBlurEnabled = true;
  SpectrumColorMode _spectrumColorMode = SpectrumColorMode.gradient;
  SpectrumColorPreset _spectrumColorPreset = SpectrumColorPreset.followTheme;
  bool _useCustomSpectrumColor = false;
  Color _customSpectrumPrimaryColor = SpectrumColorPreset.followTheme.primaryColor;
  Color _customSpectrumSecondaryColor = SpectrumColorPreset.followTheme.secondaryColor;
  bool _gpsSpeedFallbackEnabled = true;
  int _carInfoRefreshIntervalMs = defaultCarInfoRefreshIntervalMs;
  bool _diagHttpServerEnabled = false;
  bool _debugLogEnabled = false;
  List<String> _customCanActions = const [];
  final Map<VehicleCardItem, bool> _vehicleCardItemVisibility = {
    for (final item in VehicleCardItem.values) item: true,
  };
  bool _dashboardClockShowVehicleInfo = false;
  final Map<VehicleCardItem, bool> _dashboardVehicleItemVisibility = {
    for (final item in VehicleCardItem.values) item: true,
  };

  LauncherThemePreset get themePreset => _themePreset;
  bool get useCustomTheme => _useCustomTheme;
  Color get customAccent => _customAccent;
  Color? get customSurfaceBase => _customSurfaceBase;
  Color? get customSurfaceCard => _customSurfaceCard;
  LauncherTheme get theme {
    if (!_useCustomTheme) return LauncherTheme.fromPreset(_themePreset);
    final generated = LauncherTheme.fromAccent(_customAccent);
    return LauncherTheme(
      accent: generated.accent,
      accentDeep: generated.accentDeep,
      surfaceBase: _customSurfaceBase ?? generated.surfaceBase,
      surfaceCard: _customSurfaceCard ?? generated.surfaceCard,
    );
  }
  double get cornerRadius => _cornerRadius;
  bool get showWeather => _showWeather;
  WeatherDisplayFormat get weatherFormat => _weatherFormat;
  String get weatherCity => _weatherCity;
  double get weatherLat => _weatherLat;
  double get weatherLon => _weatherLon;
  bool get useFahrenheit => _useFahrenheit;
  bool get use24Hour => _use24Hour;
  PerformanceTier get performanceTier => _performanceTier;
  bool get autoRotate3d => _autoRotate3d && _performanceTier == PerformanceTier.high;
  BackgroundPreset get homeBgPreset => _homeBgPreset;
  String? get homeBgImagePath => _homeBgImagePath;
  BackgroundPreset get appsBgPreset => _appsBgPreset;
  String? get appsBgImagePath => _appsBgImagePath;
  double get bgDimOpacity => _bgDimOpacity;
  String? get customModelPath => _customModelPath;
  HomeCarModel get homeCarModel => _homeCarModel;
  HomeCar2dSilhouette get homeCar2dSilhouette => _homeCar2dSilhouette;
  HomeCar2dPalette get homeCar2dPalette => _homeCar2dPalette;
  bool get forceCar2dDisplay => _forceCar2dDisplay;
  AppLibraryLayoutMode get appLibraryLayout => _appLibraryLayout;
  bool get homeShowQuickApps => _homeShowQuickApps;
  bool get homeShowMusicCard => _homeShowMusicCard;
  bool get homeShowVehicleCard => _homeShowVehicleCard;
  List<HomeQuickApp> get homeQuickApps => _homeQuickApps;
  bool isHomeCardVisible(HomeBottomCardMode mode) {
    switch (mode) {
      case HomeBottomCardMode.quickApps:
        return _homeShowQuickApps;
      case HomeBottomCardMode.musicCard:
        return _homeShowMusicCard;
      case HomeBottomCardMode.vehicleCard:
        return _homeShowVehicleCard;
    }
  }

  bool isHomeQuickAppSelected(String packageName) =>
      _homeQuickApps.any((app) => app.packageName == packageName);
  DefaultEntryPage get defaultEntryPage => _defaultEntryPage;
  String get dockBadgeText => _dockBadgeText;
  String? get clockWallpaperPath => _clockWallpaperPath;
  ClockBuiltinWallpaper get clockBuiltinWallpaper => _clockBuiltinWallpaper;
  String get clockBuiltinWallpaperAsset => _clockBuiltinWallpaper.assetPath;
  double get clockFontSize => _clockFontSize;
  int get clockFontWeight => _clockFontWeight;
  FontWeight get clockFontWeightValue => FontWeight.values.firstWhere(
        (weight) => weight.value == _clockFontWeight,
        orElse: () => FontWeight.w300,
      );
  double get clockSecondsFontSize => (_clockFontSize * 22 / 64).clamp(14.0, 34.0);
  double get clockDateFontSize => (_clockFontSize * 13 / 64).clamp(11.0, 18.0);
  double get homeClockFontSize => _homeClockFontSize;
  int get homeClockFontWeight => _homeClockFontWeight;
  FontWeight get homeClockFontWeightValue => FontWeight.values.firstWhere(
        (weight) => weight.value == _homeClockFontWeight,
        orElse: () => FontWeight.w300,
      );
  double get homeClockDateFontSize => (_homeClockFontSize * 18 / 52).clamp(13.0, 24.0);
  double get homeClockWeatherFontSize => (_homeClockFontSize * 16 / 52).clamp(12.0, 22.0);
  bool get hasCustomClockWallpaper =>
      _clockWallpaperPath != null && _clockWallpaperPath!.isNotEmpty;
  bool get isDefaultClockWallpaper =>
      !hasCustomClockWallpaper &&
      _clockBuiltinWallpaper.key == ClockBuiltinWallpaper.defaultWallpaper.key;
  MediaArtworkSource get artworkFetchSource => _artworkFetchSource;
  List<String> get customArtworkExtraKeys => List.unmodifiable(_customArtworkExtraKeys);
  String get customArtworkExtraKeysText => _customArtworkExtraKeys.join(', ');
  DefaultArtworkStyle get defaultArtworkStyle => _defaultArtworkStyle;
  TurntableCoverSize get turntableCoverSize => _turntableCoverSize;
  VinylTurntablePreset get turntableColorPreset => _turntableColorPreset;
  bool get useCustomTurntableColor => _useCustomTurntableColor;
  Color get turntableDiscColor =>
      _useCustomTurntableColor ? _customTurntableDiscColor : _turntableColorPreset.discColor;
  Color get turntableBaseColor => _useCustomTurntableColor
      ? (_customTurntableBaseColor ?? deriveTurntableBaseColor(_customTurntableDiscColor))
      : _turntableColorPreset.baseColor;
  Color? get customTurntableBaseColor => _customTurntableBaseColor;
  MusicSource get musicSource => _musicSource;
  bool get useBuiltinMusic => _musicSource == MusicSource.builtin;
  LxDownloadProxy get lxDownloadProxy => _lxDownloadProxy;
  MusicPlayerStyle get musicPlayerStyle => _musicPlayerStyle;
  VinylArtworkDisplayStyle get vinylArtworkStyle => _vinylArtworkStyle;
  bool get showSpectrumCover => _spectrumArtworkStyle != SpectrumArtworkDisplayStyle.none;
  SpectrumArtworkDisplayStyle get spectrumArtworkStyle => _spectrumArtworkStyle;
  bool get spectrumBackgroundBlurEnabled => _spectrumBackgroundBlurEnabled;
  SpectrumColorMode get spectrumColorMode =>
      _useCustomSpectrumColor ? _spectrumColorMode : _spectrumColorPreset.mode;
  SpectrumColorPreset get spectrumColorPreset => _spectrumColorPreset;
  bool get useCustomSpectrumColor => _useCustomSpectrumColor;
  Color get spectrumPrimaryColor {
    if (_useCustomSpectrumColor) return _customSpectrumPrimaryColor;
    if (_spectrumColorPreset == SpectrumColorPreset.followTheme) {
      return theme.accentDeep;
    }
    return _spectrumColorPreset.primaryColor;
  }

  Color get spectrumSecondaryColor {
    if (_useCustomSpectrumColor) return _customSpectrumSecondaryColor;
    if (_spectrumColorPreset == SpectrumColorPreset.followTheme) {
      return theme.accent;
    }
    return _spectrumColorPreset.secondaryColor;
  }

  bool get gpsSpeedFallbackEnabled => _gpsSpeedFallbackEnabled;
  int get carInfoRefreshIntervalMs => _carInfoRefreshIntervalMs;
  bool get diagHttpServerEnabled => _diagHttpServerEnabled;
  bool get debugLogEnabled => _debugLogEnabled;
  List<String> get customCanActions => List.unmodifiable(_customCanActions);
  String get customCanActionsText => _customCanActions.join(', ');
  bool isVehicleCardItemVisible(VehicleCardItem item) =>
      _vehicleCardItemVisibility[item] ?? true;
  bool get vehicleShowSpeed => isVehicleCardItemVisible(VehicleCardItem.speed);
  bool get vehicleShowHandbrake =>
      isVehicleCardItemVisible(VehicleCardItem.handbrake);
  bool get vehicleShowDoors => isVehicleCardItemVisible(VehicleCardItem.doors);
  bool get vehicleShowDriverSeatbelt =>
      isVehicleCardItemVisible(VehicleCardItem.driverSeatbelt);
  bool get vehicleShowAcInfo => isVehicleCardItemVisible(VehicleCardItem.acInfo);
  bool get vehicleShowRpm => isVehicleCardItemVisible(VehicleCardItem.rpm);
  bool get vehicleShowFuelConsumption =>
      isVehicleCardItemVisible(VehicleCardItem.fuelConsumption);
  bool get vehicleShowMileage => isVehicleCardItemVisible(VehicleCardItem.mileage);
  bool get dashboardClockShowVehicleInfo => _dashboardClockShowVehicleInfo;
  bool isDashboardVehicleItemVisible(VehicleCardItem item) =>
      _dashboardVehicleItemVisibility[item] ?? true;

  bool get enableBlurEffects => _performanceTier == PerformanceTier.high;
  bool get reduceUiMotion => _performanceTier == PerformanceTier.low;

  Future<void> load([SharedPreferences? injectedPrefs]) async {
    _prefs = injectedPrefs ?? await SharedPreferences.getInstance();
    final p = _prefs!;
    _themePreset = LauncherThemePreset.fromKey(p.getString(_kThemePreset));
    _useCustomTheme = p.getBool(_kUseCustomTheme) ?? false;
    _customAccent = _colorFromStorage(p.getString(_kCustomThemeAccent), _themePreset.accent);
    _customSurfaceBase = _optionalColorFromStorage(p.getString(_kCustomThemeSurfaceBase));
    _customSurfaceCard = _optionalColorFromStorage(p.getString(_kCustomThemeSurfaceCard));
    _cornerRadius = (p.getDouble(_kCornerRadius) ?? 18.0).clamp(8.0, 28.0);
    _showWeather = p.getBool(_kShowWeather) ?? true;
    _weatherFormat = WeatherDisplayFormat.fromKey(p.getString(_kWeatherFormat));
    _weatherCity = p.getString(_kWeatherCity) ?? '北京';
    _weatherLat = p.getDouble(_kWeatherLat) ?? 39.9042;
    _weatherLon = p.getDouble(_kWeatherLon) ?? 116.4074;
    _useFahrenheit = p.getBool(_kUseFahrenheit) ?? false;
    _use24Hour = p.getBool(_kUse24Hour) ?? true;
    _performanceTier = PerformanceTier.fromKey(p.getString(_kPerformanceTier));
    _autoRotate3d = p.getBool(_kAutoRotate3d) ?? false;
    _homeBgPreset = BackgroundPreset.fromKey(p.getString(_kHomeBgPreset));
    _homeBgImagePath = p.getString(_kHomeBgImagePath);
    _appsBgPreset = BackgroundPreset.fromKey(p.getString(_kAppsBgPreset));
    _appsBgImagePath = p.getString(_kAppsBgImagePath);
    _bgDimOpacity = (p.getDouble(_kBgDimOpacity) ?? 0.25).clamp(0.05, 0.75);
    _customModelPath = p.getString(_kCustomModelPath);
    _homeCarModel = HomeCarModel.fromKey(p.getString(_kHomeCarModel));
    _homeCar2dSilhouette = HomeCar2dSilhouette.fromKey(p.getString(_kHomeCar2dSilhouette));
    _homeCar2dPalette = HomeCar2dPalette.fromKey(p.getString(_kHomeCar2dPalette));
    _forceCar2dDisplay = p.getBool(_kForceCar2dDisplay) ?? false;
    _appLibraryLayout = AppLibraryLayoutMode.fromKey(p.getString(_kAppLibraryLayout));
    await _loadHomeCardSettings(p);
    _homeQuickApps = _decodeHomeQuickApps(p.getString(_kHomeQuickApps));
    _defaultEntryPage = DefaultEntryPage.fromKey(p.getString(_kDefaultEntryPage));
    final rawBadge = p.getString(_kDockBadgeText)?.trim();
    _dockBadgeText = (rawBadge == null || rawBadge.isEmpty) ? 'CAR' : rawBadge;
    final rawClockWallpaper = p.getString(_kClockWallpaperPath)?.trim();
    _clockWallpaperPath =
        (rawClockWallpaper == null || rawClockWallpaper.isEmpty) ? null : rawClockWallpaper;
    _clockBuiltinWallpaper =
        ClockBuiltinWallpaper.fromKey(p.getString(_kClockBuiltinWallpaper));
    _clockFontSize = (p.getDouble(_kClockFontSize) ?? defaultClockFontSize)
        .clamp(minClockFontSize, maxClockFontSize);
    _clockFontWeight = _normalizeClockFontWeight(
      p.getInt(_kClockFontWeight) ?? defaultClockFontWeight,
    );
    _homeClockFontSize = (p.getDouble(_kHomeClockFontSize) ?? defaultHomeClockFontSize)
        .clamp(minHomeClockFontSize, maxHomeClockFontSize);
    _homeClockFontWeight = _normalizeClockFontWeight(
      p.getInt(_kHomeClockFontWeight) ?? defaultHomeClockFontWeight,
    );
    _artworkFetchSource = MediaArtworkSource.fromKey(p.getString(_kArtworkFetchSource));
    _customArtworkExtraKeys = parseCustomArtworkExtraKeys(
      p.getString(_kCustomArtworkExtraKeys) ?? '',
    );
    _defaultArtworkStyle = DefaultArtworkStyle.fromKey(p.getString(_kDefaultArtworkStyle));
    _turntableCoverSize = TurntableCoverSize.fromKey(p.getString(_kTurntableCoverSize));
    _turntableColorPreset = VinylTurntablePreset.fromKey(p.getString(_kTurntableColorPreset));
    _useCustomTurntableColor = p.getBool(_kUseCustomTurntableColor) ?? false;
    _customTurntableDiscColor = _colorFromStorage(
      p.getString(_kCustomTurntableDiscColor),
      _turntableColorPreset.discColor,
    );
    _customTurntableBaseColor = _optionalColorFromStorage(
      p.getString(_kCustomTurntableBaseColor),
    );
    _musicSource = MusicSource.fromKey(p.getString(_kMusicSource));
    _lxDownloadProxy = LxDownloadProxy.fromKey(p.getString(_kLxDownloadProxy));
    _musicPlayerStyle = MusicPlayerStyle.fromKey(p.getString(_kMusicPlayerStyle));
    _vinylArtworkStyle = VinylArtworkDisplayStyle.fromKey(p.getString(_kVinylArtworkStyle));
    _showSpectrumCover = p.getBool(_kShowSpectrumCover) ?? false;
    final rawSpectrumArtworkStyle = p.getString(_kSpectrumArtworkStyle);
    if (rawSpectrumArtworkStyle != null && rawSpectrumArtworkStyle.isNotEmpty) {
      _spectrumArtworkStyle = SpectrumArtworkDisplayStyle.fromKey(rawSpectrumArtworkStyle);
    } else {
      _spectrumArtworkStyle = _showSpectrumCover
          ? SpectrumArtworkDisplayStyle.standard
          : SpectrumArtworkDisplayStyle.none;
    }
    _showSpectrumCover = _spectrumArtworkStyle != SpectrumArtworkDisplayStyle.none;
    _spectrumBackgroundBlurEnabled = p.getBool(_kSpectrumBackgroundBlurEnabled) ?? true;
    _spectrumColorMode = SpectrumColorMode.fromKey(p.getString(_kSpectrumColorMode));
    _spectrumColorPreset = SpectrumColorPreset.fromKey(p.getString(_kSpectrumColorPreset));
    _useCustomSpectrumColor = p.getBool(_kUseCustomSpectrumColor) ?? false;
    _customSpectrumPrimaryColor = _colorFromStorage(
      p.getString(_kCustomSpectrumPrimaryColor),
      _spectrumColorPreset.primaryColor,
    );
    _customSpectrumSecondaryColor = _colorFromStorage(
      p.getString(_kCustomSpectrumSecondaryColor),
      _spectrumColorPreset.secondaryColor,
    );
    _gpsSpeedFallbackEnabled = p.getBool(_kGpsSpeedFallbackEnabled) ?? true;
    _carInfoRefreshIntervalMs = _normalizeCarInfoRefreshIntervalMs(
      p.getInt(_kCarInfoRefreshIntervalMs) ?? defaultCarInfoRefreshIntervalMs,
    );
    _diagHttpServerEnabled = p.getBool(_kDiagHttpServerEnabled) ?? false;
    _debugLogEnabled = p.getBool(_kDebugLogEnabled) ?? false;
    _customCanActions = parseCustomCanActions(
      p.getString(_kCustomCanActions) ?? '',
    );
    for (final item in VehicleCardItem.values) {
      _vehicleCardItemVisibility[item] = p.getBool(item.storageKey) ?? true;
      _dashboardVehicleItemVisibility[item] =
          p.getBool('dashboard_clock_${item.storageKey}') ?? true;
    }
    _dashboardClockShowVehicleInfo =
        p.getBool(_kDashboardClockShowVehicleInfo) ?? false;

    _applyImageCachePolicy();
    notifyListeners();
  }

  void _applyImageCachePolicy() {
    try {
      PaintingBinding.instance.imageCache.maximumSizeBytes = _performanceTier.imageCacheBytes;
      if (_performanceTier == PerformanceTier.low) {
        PaintingBinding.instance.imageCache.maximumSize = 80;
      } else if (_performanceTier == PerformanceTier.medium) {
        PaintingBinding.instance.imageCache.maximumSize = 150;
      } else {
        PaintingBinding.instance.imageCache.maximumSize = 300;
      }
    } catch (_) {
      // Pure unit test without WidgetsBinding
    }
  }

  Future<void> setThemePreset(LauncherThemePreset preset) async {
    _themePreset = preset;
    _useCustomTheme = false;
    await _prefs?.setString(_kThemePreset, preset.key);
    await _prefs?.setBool(_kUseCustomTheme, false);
    notifyListeners();
  }

  Future<void> setCustomThemeColor(Color color) async {
    await setCustomThemePalette(accent: color);
  }

  Future<void> setCustomThemePalette({
    required Color accent,
    Color? surfaceBase,
    Color? surfaceCard,
  }) async {
    _customAccent = accent.withValues(alpha: 1);
    _customSurfaceBase = surfaceBase?.withValues(alpha: 1);
    _customSurfaceCard = surfaceCard?.withValues(alpha: 1);
    _useCustomTheme = true;
    await _prefs?.setString(_kCustomThemeAccent, _colorToStorage(_customAccent));
    await _writeOptionalColor(_kCustomThemeSurfaceBase, _customSurfaceBase);
    await _writeOptionalColor(_kCustomThemeSurfaceCard, _customSurfaceCard);
    await _prefs?.setBool(_kUseCustomTheme, true);
    notifyListeners();
  }

  static String _colorToStorage(Color color) {
    final value = color.toARGB32() & 0xFFFFFF;
    return value.toRadixString(16).padLeft(6, '0');
  }

  static Color _colorFromStorage(String? raw, Color fallback) {
    return _optionalColorFromStorage(raw) ?? fallback;
  }

  static Color? _optionalColorFromStorage(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final value = int.tryParse(raw.replaceAll('#', ''), radix: 16);
    if (value == null) return null;
    return Color(0xFF000000 | (value & 0xFFFFFF));
  }

  Future<void> _writeOptionalColor(String key, Color? color) async {
    if (color == null) {
      await _prefs?.remove(key);
    } else {
      await _prefs?.setString(key, _colorToStorage(color));
    }
  }

  Future<void> setCornerRadius(double value, {bool persist = true}) async {
    _cornerRadius = value.clamp(8.0, 28.0);
    if (persist) {
      await _prefs?.setDouble(_kCornerRadius, _cornerRadius);
    }
    notifyListeners();
  }

  Future<void> setShowWeather(bool visible) async {
    _showWeather = visible;
    await _prefs?.setBool(_kShowWeather, visible);
    notifyListeners();
  }

  Future<void> setWeatherFormat(WeatherDisplayFormat format) async {
    _weatherFormat = format;
    await _prefs?.setString(_kWeatherFormat, format.key);
    notifyListeners();
  }

  Future<void> setWeatherCity(String name, double lat, double lon) async {
    _weatherCity = name;
    _weatherLat = lat;
    _weatherLon = lon;
    await _prefs?.setString(_kWeatherCity, name);
    await _prefs?.setDouble(_kWeatherLat, lat);
    await _prefs?.setDouble(_kWeatherLon, lon);
    notifyListeners();
  }

  Future<void> setUseFahrenheit(bool value) async {
    _useFahrenheit = value;
    await _prefs?.setBool(_kUseFahrenheit, value);
    notifyListeners();
  }

  Future<void> setUse24Hour(bool value) async {
    _use24Hour = value;
    await _prefs?.setBool(_kUse24Hour, value);
    notifyListeners();
  }

  Future<void> setPerformanceTier(PerformanceTier tier) async {
    _performanceTier = tier;
    if (tier != PerformanceTier.high) {
      _autoRotate3d = false;
      await _prefs?.setBool(_kAutoRotate3d, false);
    }
    await _prefs?.setString(_kPerformanceTier, tier.key);
    _applyImageCachePolicy();
    notifyListeners();
  }

  Future<void> setAutoRotate3d(bool enabled) async {
    _autoRotate3d = enabled;
    await _prefs?.setBool(_kAutoRotate3d, enabled);
    notifyListeners();
  }

  Future<void> setHomeBackground(BackgroundPreset preset, {String? customPath}) async {
    _homeBgPreset = preset;
    await _prefs?.setString(_kHomeBgPreset, preset.key);
    if (customPath != null) {
      _homeBgImagePath = customPath;
      await _prefs?.setString(_kHomeBgImagePath, customPath);
    }
    notifyListeners();
  }

  Future<void> setAppsBackground(BackgroundPreset preset, {String? customPath}) async {
    _appsBgPreset = preset;
    await _prefs?.setString(_kAppsBgPreset, preset.key);
    if (customPath != null) {
      _appsBgImagePath = customPath;
      await _prefs?.setString(_kAppsBgImagePath, customPath);
    }
    notifyListeners();
  }

  Future<void> setBgDimOpacity(double value, {bool persist = true}) async {
    _bgDimOpacity = value.clamp(0.05, 0.75);
    if (persist) {
      await _prefs?.setDouble(_kBgDimOpacity, _bgDimOpacity);
    }
    notifyListeners();
  }

  Future<void> setCustomModelPath(String? path) async {
    _customModelPath = path;
    if (path == null) {
      await _prefs?.remove(_kCustomModelPath);
    } else {
      await _prefs?.setString(_kCustomModelPath, path);
    }
    notifyListeners();
  }

  Future<void> setHomeCarModel(HomeCarModel model) async {
    _homeCarModel = model;
    _customModelPath = null;
    await _prefs?.setString(_kHomeCarModel, model.key);
    await _prefs?.remove(_kCustomModelPath);
    notifyListeners();
  }

  Future<void> setHomeCar2dSilhouette(HomeCar2dSilhouette silhouette) async {
    _homeCar2dSilhouette = silhouette;
    await _prefs?.setString(_kHomeCar2dSilhouette, silhouette.key);
    notifyListeners();
  }

  Future<void> setHomeCar2dPalette(HomeCar2dPalette palette) async {
    _homeCar2dPalette = palette;
    await _prefs?.setString(_kHomeCar2dPalette, palette.key);
    notifyListeners();
  }

  Future<void> setForceCar2dDisplay(bool enabled) async {
    _forceCar2dDisplay = enabled;
    await _prefs?.setBool(_kForceCar2dDisplay, enabled);
    notifyListeners();
  }

  Future<void> setAppLibraryLayout(AppLibraryLayoutMode mode) async {
    _appLibraryLayout = mode;
    await _prefs?.setString(_kAppLibraryLayout, mode.key);
    notifyListeners();
  }

  Future<void> setHomeCardVisible(HomeBottomCardMode mode, bool visible) async {
    switch (mode) {
      case HomeBottomCardMode.quickApps:
        _homeShowQuickApps = visible;
        await _prefs?.setBool(_kHomeShowQuickApps, visible);
        break;
      case HomeBottomCardMode.musicCard:
        _homeShowMusicCard = visible;
        await _prefs?.setBool(_kHomeShowMusicCard, visible);
        break;
      case HomeBottomCardMode.vehicleCard:
        _homeShowVehicleCard = visible;
        await _prefs?.setBool(_kHomeShowVehicleCard, visible);
        break;
    }
    notifyListeners();
  }

  Future<void> toggleHomeCardVisible(HomeBottomCardMode mode) {
    return setHomeCardVisible(mode, !isHomeCardVisible(mode));
  }

  Future<void> setHomeQuickApps(List<HomeQuickApp> apps) async {
    _homeQuickApps = normalizeHomeQuickApps(apps);
    await _prefs?.setString(
      _kHomeQuickApps,
      jsonEncode(_homeQuickApps.map((app) => app.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<bool> addHomeQuickApp(HomeQuickApp app) async {
    if (isHomeQuickAppSelected(app.packageName)) return true;
    if (_homeQuickApps.length >= maxHomeQuickApps) return false;
    await setHomeQuickApps([..._homeQuickApps, app]);
    return true;
  }

  Future<void> removeHomeQuickApp(String packageName) async {
    await setHomeQuickApps(
      _homeQuickApps.where((app) => app.packageName != packageName).toList(),
    );
  }

  Future<void> _loadHomeCardSettings(SharedPreferences p) async {
    final hasNewFlags = p.containsKey(_kHomeShowQuickApps) ||
        p.containsKey(_kHomeShowMusicCard) ||
        p.containsKey(_kHomeShowVehicleCard);
    if (hasNewFlags) {
      _homeShowQuickApps = p.getBool(_kHomeShowQuickApps) ?? true;
      _homeShowMusicCard = p.getBool(_kHomeShowMusicCard) ?? false;
      _homeShowVehicleCard = p.getBool(_kHomeShowVehicleCard) ?? false;
      return;
    }

    final legacyMode = HomeBottomCardMode.fromKey(p.getString(_kHomeBottomCardMode));
    _homeShowQuickApps = legacyMode == HomeBottomCardMode.quickApps;
    _homeShowMusicCard = legacyMode == HomeBottomCardMode.musicCard;
    _homeShowVehicleCard = legacyMode == HomeBottomCardMode.vehicleCard;
    await p.setBool(_kHomeShowQuickApps, _homeShowQuickApps);
    await p.setBool(_kHomeShowMusicCard, _homeShowMusicCard);
    await p.setBool(_kHomeShowVehicleCard, _homeShowVehicleCard);
  }

  static List<HomeQuickApp> normalizeHomeQuickApps(Iterable<HomeQuickApp> apps) {
    final seen = <String>{};
    final result = <HomeQuickApp>[];
    for (final app in apps) {
      final packageName = app.packageName.trim();
      if (packageName.isEmpty || !seen.add(packageName)) continue;
      final label = app.label.trim();
      result.add(
        HomeQuickApp(
          packageName: packageName,
          label: label.isEmpty ? packageName : label,
        ),
      );
      if (result.length >= maxHomeQuickApps) break;
    }
    return List<HomeQuickApp>.unmodifiable(result);
  }

  static List<HomeQuickApp> _decodeHomeQuickApps(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return List<HomeQuickApp>.unmodifiable(HomeQuickApp.defaults);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return List<HomeQuickApp>.unmodifiable(HomeQuickApp.defaults);
      }
      return normalizeHomeQuickApps(
        decoded.map(HomeQuickApp.fromJson).whereType<HomeQuickApp>(),
      );
    } catch (_) {
      return List<HomeQuickApp>.unmodifiable(HomeQuickApp.defaults);
    }
  }

  Future<void> setDefaultEntryPage(DefaultEntryPage page) async {
    _defaultEntryPage = page;
    await _prefs?.setString(_kDefaultEntryPage, page.key);
    notifyListeners();
  }

  Future<void> setDockBadgeText(String text) async {
    final cleaned = text.trim();
    _dockBadgeText = cleaned.isEmpty ? 'CAR' : cleaned;
    await _prefs?.setString(_kDockBadgeText, _dockBadgeText);
    notifyListeners();
  }

  Future<void> setClockWallpaperPath(String? path) async {
    final cleaned = path?.trim();
    _clockWallpaperPath = (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    if (_clockWallpaperPath == null) {
      await _prefs?.remove(_kClockWallpaperPath);
    } else {
      await _prefs?.setString(_kClockWallpaperPath, _clockWallpaperPath!);
    }
    notifyListeners();
  }

  Future<void> setClockBuiltinWallpaper(ClockBuiltinWallpaper wallpaper) async {
    _clockBuiltinWallpaper = wallpaper;
    _clockWallpaperPath = null;
    await _prefs?.setString(_kClockBuiltinWallpaper, wallpaper.key);
    await _prefs?.remove(_kClockWallpaperPath);
    notifyListeners();
  }

  Future<void> restoreDefaultClockWallpaper() async {
    await setClockBuiltinWallpaper(ClockBuiltinWallpaper.defaultWallpaper);
  }

  Future<void> setClockFontSize(double value, {bool persist = true}) async {
    _clockFontSize = value.clamp(minClockFontSize, maxClockFontSize);
    if (persist) {
      await _prefs?.setDouble(_kClockFontSize, _clockFontSize);
    }
    notifyListeners();
  }

  Future<void> setClockFontWeight(int value) async {
    _clockFontWeight = _normalizeClockFontWeight(value);
    await _prefs?.setInt(_kClockFontWeight, _clockFontWeight);
    notifyListeners();
  }

  Future<void> setHomeClockFontSize(double value, {bool persist = true}) async {
    _homeClockFontSize = value.clamp(minHomeClockFontSize, maxHomeClockFontSize);
    if (persist) {
      await _prefs?.setDouble(_kHomeClockFontSize, _homeClockFontSize);
    }
    notifyListeners();
  }

  Future<void> setHomeClockFontWeight(int value) async {
    _homeClockFontWeight = _normalizeClockFontWeight(value);
    await _prefs?.setInt(_kHomeClockFontWeight, _homeClockFontWeight);
    notifyListeners();
  }

  Future<void> setArtworkFetchSource(MediaArtworkSource source) async {
    _artworkFetchSource = source;
    await _prefs?.setString(_kArtworkFetchSource, source.key);
    notifyListeners();
  }

  Future<void> setCustomArtworkExtraKeys(String rawText) async {
    _customArtworkExtraKeys = parseCustomArtworkExtraKeys(rawText);
    await _prefs?.setString(
      _kCustomArtworkExtraKeys,
      _customArtworkExtraKeys.join(','),
    );
    notifyListeners();
  }

  Future<void> setDefaultArtworkStyle(DefaultArtworkStyle style) async {
    _defaultArtworkStyle = style;
    await _prefs?.setString(_kDefaultArtworkStyle, style.key);
    notifyListeners();
  }

  Future<void> setTurntableCoverSize(TurntableCoverSize size) async {
    _turntableCoverSize = size;
    await _prefs?.setString(_kTurntableCoverSize, size.key);
    notifyListeners();
  }

  Future<void> setTurntableColorPreset(VinylTurntablePreset preset) async {
    _turntableColorPreset = preset;
    _useCustomTurntableColor = false;
    await _prefs?.setString(_kTurntableColorPreset, preset.key);
    await _prefs?.setBool(_kUseCustomTurntableColor, false);
    notifyListeners();
  }

  Future<void> setCustomTurntableColors({
    required Color discColor,
    Color? baseColor,
  }) async {
    _customTurntableDiscColor = discColor.withValues(alpha: 1);
    _customTurntableBaseColor = baseColor?.withValues(alpha: 1);
    _useCustomTurntableColor = true;
    await _prefs?.setString(
      _kCustomTurntableDiscColor,
      _colorToStorage(_customTurntableDiscColor),
    );
    await _writeOptionalColor(_kCustomTurntableBaseColor, _customTurntableBaseColor);
    await _prefs?.setBool(_kUseCustomTurntableColor, true);
    notifyListeners();
  }

  Future<void> setMusicSource(MusicSource source) async {
    _musicSource = source;
    await _prefs?.setString(_kMusicSource, source.key);
    notifyListeners();
  }

  Future<void> setLxDownloadProxy(LxDownloadProxy proxy) async {
    _lxDownloadProxy = proxy;
    await _prefs?.setString(_kLxDownloadProxy, proxy.key);
    notifyListeners();
  }

  Future<void> setMusicPlayerStyle(MusicPlayerStyle style) async {
    _musicPlayerStyle = style;
    await _prefs?.setString(_kMusicPlayerStyle, style.key);
    notifyListeners();
  }

  Future<void> setVinylArtworkStyle(VinylArtworkDisplayStyle style) async {
    _vinylArtworkStyle = style;
    await _prefs?.setString(_kVinylArtworkStyle, style.key);
    notifyListeners();
  }

  Future<void> setShowSpectrumCover(bool show) async {
    await setSpectrumArtworkStyle(
      show ? SpectrumArtworkDisplayStyle.standard : SpectrumArtworkDisplayStyle.none,
    );
  }

  Future<void> setSpectrumArtworkStyle(SpectrumArtworkDisplayStyle style) async {
    _spectrumArtworkStyle = style;
    _showSpectrumCover = style != SpectrumArtworkDisplayStyle.none;
    await _prefs?.setString(_kSpectrumArtworkStyle, style.key);
    await _prefs?.setBool(_kShowSpectrumCover, _showSpectrumCover);
    notifyListeners();
  }

  Future<void> setSpectrumBackgroundBlurEnabled(bool enabled) async {
    _spectrumBackgroundBlurEnabled = enabled;
    await _prefs?.setBool(_kSpectrumBackgroundBlurEnabled, enabled);
    notifyListeners();
  }

  Future<void> setSpectrumColorPreset(SpectrumColorPreset preset) async {
    _spectrumColorPreset = preset;
    _spectrumColorMode = preset.mode;
    _useCustomSpectrumColor = false;
    await _prefs?.setString(_kSpectrumColorPreset, preset.key);
    await _prefs?.setString(_kSpectrumColorMode, preset.mode.key);
    await _prefs?.setBool(_kUseCustomSpectrumColor, false);
    notifyListeners();
  }

  Future<void> setCustomSpectrumColors({
    required SpectrumColorMode mode,
    required Color primaryColor,
    Color? secondaryColor,
  }) async {
    _spectrumColorMode = mode;
    _customSpectrumPrimaryColor = primaryColor.withValues(alpha: 1);
    _customSpectrumSecondaryColor =
        (secondaryColor ?? primaryColor).withValues(alpha: 1);
    _useCustomSpectrumColor = true;
    await _prefs?.setString(_kSpectrumColorMode, mode.key);
    await _prefs?.setString(
      _kCustomSpectrumPrimaryColor,
      _colorToStorage(_customSpectrumPrimaryColor),
    );
    await _prefs?.setString(
      _kCustomSpectrumSecondaryColor,
      _colorToStorage(_customSpectrumSecondaryColor),
    );
    await _prefs?.setBool(_kUseCustomSpectrumColor, true);
    notifyListeners();
  }

  Future<void> setGpsSpeedFallbackEnabled(bool enabled) async {
    _gpsSpeedFallbackEnabled = enabled;
    await _prefs?.setBool(_kGpsSpeedFallbackEnabled, enabled);
    notifyListeners();
  }

  int _normalizeCarInfoRefreshIntervalMs(int intervalMs) {
    if (carInfoRefreshIntervalOptions.contains(intervalMs)) return intervalMs;
    return defaultCarInfoRefreshIntervalMs;
  }

  Future<void> setCarInfoRefreshIntervalMs(int intervalMs) async {
    _carInfoRefreshIntervalMs = _normalizeCarInfoRefreshIntervalMs(intervalMs);
    await _prefs?.setInt(_kCarInfoRefreshIntervalMs, _carInfoRefreshIntervalMs);
    notifyListeners();
  }

  Future<void> setDiagHttpServerEnabled(bool enabled) async {
    _diagHttpServerEnabled = enabled;
    await _prefs?.setBool(_kDiagHttpServerEnabled, enabled);
    notifyListeners();
  }

  Future<void> setDebugLogEnabled(bool enabled) async {
    _debugLogEnabled = enabled;
    await _prefs?.setBool(_kDebugLogEnabled, enabled);
    notifyListeners();
  }

  Future<void> setCustomCanActions(String rawText) async {
    _customCanActions = parseCustomCanActions(rawText);
    await _prefs?.setString(_kCustomCanActions, _customCanActions.join(','));
    notifyListeners();
  }

  Future<void> setVehicleCardItemVisible(VehicleCardItem item, bool visible) async {
    _vehicleCardItemVisibility[item] = visible;
    await _prefs?.setBool(item.storageKey, visible);
    notifyListeners();
  }

  Future<void> resetVehicleCardItemsVisible() async {
    for (final item in VehicleCardItem.values) {
      _vehicleCardItemVisibility[item] = true;
      await _prefs?.setBool(item.storageKey, true);
    }
    notifyListeners();
  }

  Future<void> setDashboardClockShowVehicleInfo(bool visible) async {
    _dashboardClockShowVehicleInfo = visible;
    await _prefs?.setBool(_kDashboardClockShowVehicleInfo, visible);
    notifyListeners();
  }

  Future<void> setDashboardVehicleItemVisible(VehicleCardItem item, bool visible) async {
    _dashboardVehicleItemVisibility[item] = visible;
    await _prefs?.setBool('dashboard_clock_${item.storageKey}', visible);
    notifyListeners();
  }

  Future<void> resetDashboardVehicleItemsVisible() async {
    for (final item in VehicleCardItem.values) {
      _dashboardVehicleItemVisibility[item] = true;
      await _prefs?.setBool('dashboard_clock_${item.storageKey}', true);
    }
    notifyListeners();
  }

  static List<String> parseCustomCanActions(String rawText) =>
      parseCustomArtworkExtraKeys(rawText);

  static List<String> parseCustomArtworkExtraKeys(String rawText) {
    final seen = <String>{};
    final result = <String>[];
    for (final token in rawText.split(RegExp(r'[,;\s\n]+'))) {
      final cleaned = token.trim();
      if (cleaned.isNotEmpty && seen.add(cleaned)) {
        result.add(cleaned);
      }
    }
    return result;
  }

  static int _normalizeClockFontWeight(int value) {
    if (clockFontWeightOptions.contains(value)) return value;
    return clockFontWeightOptions.reduce(
      (best, option) => (option - value).abs() < (best - value).abs() ? option : best,
    );
  }
}
