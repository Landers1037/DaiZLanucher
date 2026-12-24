import 'dart:convert';
import 'package:flutter/services.dart';

class Car3dInitResult {
  const Car3dInitResult({
    required this.supported,
    this.textureId,
    required this.loadedSource,
    this.reason,
  });

  final bool supported;
  final int? textureId;
  final String loadedSource;
  final String? reason;
}

Future<T?> _invokeSafely<T>(
  MethodChannel channel,
  String method, [
  Map<String, dynamic>? arguments,
]) async {
  try {
    return await channel.invokeMethod<T>(method, arguments);
  } on MissingPluginException {
    // Non-Android / widget test environment without native plugin bindings.
    return null;
  } on PlatformException {
    return null;
  }
}

class Car3dBridge {
  static const _channel = MethodChannel('daiz_launcher/car3d');

  Future<Car3dInitResult?> init({
    required int width,
    required int height,
    required double dpr,
    required String tier,
    required bool autoRotate,
    String? assetPath,
    String? customModelPath,
  }) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('init', {
        'width': width,
        'height': height,
        'dpr': dpr,
        'tier': tier,
        'autoRotate': autoRotate,
        'assetPath': assetPath,
        'customModelPath': customModelPath,
      });
      if (res == null) return null;
      final supported = res['supported'] as bool? ?? (res['textureId'] != null);
      if (!supported) {
        return Car3dInitResult(
          supported: false,
          loadedSource: res['loadedSource'] as String? ?? '2d_fallback',
          reason: res['reason'] as String?,
        );
      }
      if (res['textureId'] == null) return null;
      return Car3dInitResult(
        supported: true,
        textureId: (res['textureId'] as num).toInt(),
        loadedSource: res['loadedSource'] as String? ?? 'demo_suv',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      return Car3dInitResult(
        supported: false,
        loadedSource: '2d_fallback',
        reason: e.message,
      );
    }
  }

  Future<void> resize(int width, int height, double dpr) =>
      _invokeSafely<void>(_channel, 'resize', {
        'width': width,
        'height': height,
        'dpr': dpr,
      });

  Future<void> updateSettings({
    required String tier,
    required bool autoRotate,
  }) =>
      _invokeSafely<void>(_channel, 'updateSettings', {
        'tier': tier,
        'autoRotate': autoRotate,
      });

  Future<String?> loadModel({String? assetPath, String? customModelPath}) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('loadModel', {
        'assetPath': assetPath,
        'customModelPath': customModelPath,
      });
      return res?['loadedSource'] as String?;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> orbitStart(double normX, double normY) =>
      _invokeSafely<void>(_channel, 'orbitStart', {'x': normX, 'y': normY});

  Future<void> orbitUpdate(double normX, double normY) =>
      _invokeSafely<void>(_channel, 'orbitUpdate', {'x': normX, 'y': normY});

  Future<void> orbitEnd() => _invokeSafely<void>(_channel, 'orbitEnd');

  Future<void> zoom(double delta) =>
      _invokeSafely<void>(_channel, 'zoom', {'delta': delta});

  Future<void> resetCamera() => _invokeSafely<void>(_channel, 'resetCamera');

  Future<void> setVisibility(bool visible) =>
      _invokeSafely<void>(_channel, 'setVisibility', {'visible': visible});

  Future<void> onBackgrounded() => _invokeSafely<void>(_channel, 'onBackgrounded');

  Future<void> dispose() => _invokeSafely<void>(_channel, 'dispose');
}

class MediaPlaybackState {
  const MediaPlaybackState({
    required this.hasPermission,
    required this.connected,
    required this.hasActiveMedia,
    required this.isKuwo,
    required this.packageName,
    required this.appName,
    required this.title,
    required this.artist,
    required this.album,
    required this.lyricHint,
    required this.isPlaying,
    required this.durationMs,
    required this.positionMs,
    this.artworkBytes,
  });

  factory MediaPlaybackState.empty() => const MediaPlaybackState(
        hasPermission: false,
        connected: false,
        hasActiveMedia: false,
        isKuwo: false,
        packageName: '',
        appName: '',
        title: '',
        artist: '',
        album: '',
        lyricHint: '',
        isPlaying: false,
        durationMs: 0,
        positionMs: 0,
      );

  factory MediaPlaybackState.fromMap(Map<dynamic, dynamic> map) {
    final b64 = map['artworkBase64'] as String?;
    Uint8List? artwork;
    if (b64 != null && b64.isNotEmpty) {
      try {
        artwork = base64Decode(b64);
      } catch (_) {
        artwork = null;
      }
    }
    return MediaPlaybackState(
      hasPermission: map['hasPermission'] as bool? ?? false,
      connected: map['connected'] as bool? ?? false,
      hasActiveMedia: map['hasActiveMedia'] as bool? ?? false,
      isKuwo: map['isKuwo'] as bool? ?? false,
      packageName: map['packageName'] as String? ?? '',
      appName: map['appName'] as String? ?? '',
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String? ?? '',
      album: map['album'] as String? ?? '',
      lyricHint: map['lyricHint'] as String? ?? '',
      isPlaying: map['isPlaying'] as bool? ?? false,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      artworkBytes: artwork,
    );
  }

  final bool hasPermission;
  final bool connected;
  final bool hasActiveMedia;
  final bool isKuwo;
  final String packageName;
  final String appName;
  final String title;
  final String artist;
  final String album;
  final String lyricHint;
  final bool isPlaying;
  final int durationMs;
  final int positionMs;
  final Uint8List? artworkBytes;
}

enum MediaControlChannel {
  auto('auto', '自动选择（推荐）', '酷我优先车载广播，播控失败自动尝试媒体键与会话控制'),
  kuwoBroadcast('kuwo_broadcast', '酷我车载广播', '发送 cn.kuwo.kwmusicauto.action.MEDIA_BUTTON'),
  mediaKey('media_key', '系统媒体键', 'AudioManager.dispatchMediaKeyEvent'),
  transportControls('transport_controls', '媒体会话控制', 'MediaController.transportControls');

  const MediaControlChannel(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static MediaControlChannel fromKey(String? key) {
    return MediaControlChannel.values.firstWhere(
      (e) => e.key == key,
      orElse: () => MediaControlChannel.auto,
    );
  }
}

class MediaSessionDiagnostic {
  const MediaSessionDiagnostic({
    required this.packageName,
    required this.appName,
    required this.isPreferred,
    required this.playbackState,
    required this.positionMs,
    required this.actions,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
  });

  factory MediaSessionDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    return MediaSessionDiagnostic(
      packageName: map['packageName'] as String? ?? '',
      appName: map['appName'] as String? ?? '',
      isPreferred: map['isPreferred'] as bool? ?? false,
      playbackState: map['playbackState'] as String? ?? 'null',
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      actions: map['actions'] as String? ?? 'NONE',
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String? ?? '',
      album: map['album'] as String? ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  final String packageName;
  final String appName;
  final bool isPreferred;
  final String playbackState;
  final int positionMs;
  final String actions;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
}

class MediaNotificationDiagnostic {
  const MediaNotificationDiagnostic({
    required this.packageName,
    required this.isMediaStyle,
    required this.hasSessionToken,
    required this.title,
    required this.artist,
    required this.album,
    required this.lyricHint,
    required this.hasArtwork,
  });

  factory MediaNotificationDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    return MediaNotificationDiagnostic(
      packageName: map['packageName'] as String? ?? '',
      isMediaStyle: map['isMediaStyle'] as bool? ?? false,
      hasSessionToken: map['hasSessionToken'] as bool? ?? false,
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String? ?? '',
      album: map['album'] as String? ?? '',
      lyricHint: map['lyricHint'] as String? ?? '',
      hasArtwork: map['hasArtwork'] as bool? ?? false,
    );
  }

  final String packageName;
  final bool isMediaStyle;
  final bool hasSessionToken;
  final String title;
  final String artist;
  final String album;
  final String lyricHint;
  final bool hasArtwork;
}

class KuwoInstalledDiagnostic {
  const KuwoInstalledDiagnostic({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
  });

  factory KuwoInstalledDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    return KuwoInstalledDiagnostic(
      packageName: map['packageName'] as String? ?? '',
      versionName: map['versionName'] as String? ?? '',
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
    );
  }

  final String packageName;
  final String versionName;
  final int versionCode;
}

class KuwoBroadcastDiagnostic {
  const KuwoBroadcastDiagnostic({
    required this.registered,
    required this.installedApps,
    required this.receivedCount,
    required this.lastAction,
    required this.statusCode,
    required this.statusName,
    required this.title,
    required this.artist,
    required this.album,
    required this.lastSentCommand,
    required this.lastSentTargets,
  });

  factory KuwoBroadcastDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    final rawApps = map['installedApps'] as List<dynamic>? ?? const [];
    return KuwoBroadcastDiagnostic(
      registered: map['registered'] as bool? ?? false,
      installedApps: rawApps
          .whereType<Map<dynamic, dynamic>>()
          .map(KuwoInstalledDiagnostic.fromMap)
          .toList(),
      receivedCount: (map['receivedCount'] as num?)?.toInt() ?? 0,
      lastAction: map['lastAction'] as String? ?? '',
      statusCode: (map['statusCode'] as num?)?.toInt() ?? -1,
      statusName: map['statusName'] as String? ?? 'NONE',
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String? ?? '',
      album: map['album'] as String? ?? '',
      lastSentCommand: map['lastSentCommand'] as String? ?? '',
      lastSentTargets: map['lastSentTargets'] as String? ?? '',
    );
  }

  final bool registered;
  final List<KuwoInstalledDiagnostic> installedApps;
  final int receivedCount;
  final String lastAction;
  final int statusCode;
  final String statusName;
  final String title;
  final String artist;
  final String album;
  final String lastSentCommand;
  final String lastSentTargets;
}

class MediaDiagnostics {
  const MediaDiagnostics({
    required this.hasPermission,
    required this.serviceConnected,
    required this.isSystemMusicActive,
    required this.preferredChannel,
    required this.verifiedChannel,
    required this.lastCommandSummary,
    required this.activeSessions,
    required this.notifications,
    required this.kuwoBroadcast,
  });

  factory MediaDiagnostics.fromMap(Map<dynamic, dynamic> map) {
    final sessions = (map['activeSessions'] as List<dynamic>? ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(MediaSessionDiagnostic.fromMap)
        .toList();
    final notifs = (map['notifications'] as List<dynamic>? ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(MediaNotificationDiagnostic.fromMap)
        .toList();
    final kuwoMap = map['kuwoBroadcast'] as Map<dynamic, dynamic>? ?? const {};
    return MediaDiagnostics(
      hasPermission: map['hasPermission'] as bool? ?? false,
      serviceConnected: map['serviceConnected'] as bool? ?? false,
      isSystemMusicActive: map['isSystemMusicActive'] as bool? ?? false,
      preferredChannel: map['preferredChannel'] as String? ?? 'auto',
      verifiedChannel: map['verifiedChannel'] as String? ?? '',
      lastCommandSummary: map['lastCommandSummary'] as String? ?? '',
      activeSessions: sessions,
      notifications: notifs,
      kuwoBroadcast: KuwoBroadcastDiagnostic.fromMap(kuwoMap),
    );
  }

  final bool hasPermission;
  final bool serviceConnected;
  final bool isSystemMusicActive;
  final String preferredChannel;
  final String verifiedChannel;
  final String lastCommandSummary;
  final List<MediaSessionDiagnostic> activeSessions;
  final List<MediaNotificationDiagnostic> notifications;
  final KuwoBroadcastDiagnostic kuwoBroadcast;

  String toReportText() {
    final buf = StringBuffer()
      ..writeln('权限与服务: 通知权限=${hasPermission ? "已授权" : "未授权"}, 监听服务=${serviceConnected ? "已连接" : "未连接"}, 系统音频=${isSystemMusicActive ? "播放中" : "空闲"}')
      ..writeln('播控通道: 当前策略=$preferredChannel, 已验证=${verifiedChannel.isEmpty ? "无" : verifiedChannel}')
      ..writeln('最近指令: ${lastCommandSummary.isEmpty ? "无" : lastCommandSummary}')
      ..writeln('酷我安装包: ${kuwoBroadcast.installedApps.isEmpty ? "未检测到" : kuwoBroadcast.installedApps.map((e) => "${e.packageName} v${e.versionName}(${e.versionCode})").join("; ")}')
      ..writeln('酷我广播: 已注册=${kuwoBroadcast.registered}, 收包=${kuwoBroadcast.receivedCount}, Action=${kuwoBroadcast.lastAction}, 状态=${kuwoBroadcast.statusName}, 歌名="${kuwoBroadcast.title}", 歌手="${kuwoBroadcast.artist}", 专辑="${kuwoBroadcast.album}", 最近发送=${kuwoBroadcast.lastSentCommand}->${kuwoBroadcast.lastSentTargets}')
      ..writeln('媒体会话(${activeSessions.length}):');
    for (final s in activeSessions) {
      buf.writeln('  - ${s.packageName}${s.isPreferred ? " [当前]" : ""}: state=${s.playbackState}, actions=${s.actions}, title="${s.title}", artist="${s.artist}", album="${s.album}"');
    }
    buf.writeln('通知缓存(${notifications.length}):');
    for (final n in notifications) {
      buf.writeln('  - ${n.packageName}: mediaStyle=${n.isMediaStyle}, token=${n.hasSessionToken}, title="${n.title}", artist="${n.artist}", lyric="${n.lyricHint}"');
    }
    return buf.toString().trim();
  }
}

class MediaBridge {
  static const _method = MethodChannel('daiz_launcher/media');
  static const _events = EventChannel('daiz_launcher/media_events');

  Stream<MediaPlaybackState> get stream => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => MediaPlaybackState.fromMap(event as Map));

  Future<MediaPlaybackState> getMediaState() async {
    try {
      final res = await _method.invokeMapMethod<dynamic, dynamic>('getMediaState');
      if (res == null) return MediaPlaybackState.empty();
      return MediaPlaybackState.fromMap(res);
    } on MissingPluginException {
      return MediaPlaybackState.empty();
    }
  }

  Future<bool> playPause() async =>
      (await _invokeSafely<bool>(_method, 'playPause')) ?? false;

  Future<bool> next() async =>
      (await _invokeSafely<bool>(_method, 'next')) ?? false;

  Future<bool> previous() async =>
      (await _invokeSafely<bool>(_method, 'previous')) ?? false;

  Future<bool> openPlayer() async =>
      (await _invokeSafely<bool>(_method, 'openPlayer')) ?? false;

  Future<void> openNotificationPermission() =>
      _invokeSafely<void>(_method, 'openNotificationPermission');

  Future<MediaDiagnostics?> getMediaDiagnostics() async {
    try {
      final res = await _method.invokeMapMethod<dynamic, dynamic>('getMediaDiagnostics');
      if (res == null) return null;
      return MediaDiagnostics.fromMap(res);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> setMediaControlChannel(String channel) async =>
      (await _invokeSafely<bool>(_method, 'setMediaControlChannel', {
            'channel': channel,
          })) ??
      false;

  Future<bool> testMediaChannel(String channel, String command) async =>
      (await _invokeSafely<bool>(_method, 'testMediaChannel', {
            'channel': channel,
            'command': command,
          })) ??
      false;
}

class InstalledAppItem {
  const InstalledAppItem({
    required this.packageName,
    required this.label,
    required this.iconPath,
  });

  final String packageName;
  final String label;
  final String iconPath;
}

class SystemMemoryInfo {
  const SystemMemoryInfo({
    required this.totalMemMb,
    required this.availMemMb,
    required this.lowMemory,
  });

  final int totalMemMb;
  final int availMemMb;
  final bool lowMemory;
}

class SystemBridge {
  static const _channel = MethodChannel('daiz_launcher/system');
  static const _wifiEvents = EventChannel('daiz_launcher/wifi_events');
  static bool _expectInternalReturn = false;
  static VoidCallback? _launcherReturnHandler;

  static void markInternalActivity() {
    _expectInternalReturn = true;
  }

  static bool consumeInternalReturn() {
    final skip = _expectInternalReturn;
    _expectInternalReturn = false;
    return skip;
  }

  static void setLauncherReturnHandler(VoidCallback? handler) {
    _launcherReturnHandler = handler;
    _channel.setMethodCallHandler(handler == null ? null : _handleNativeCall);
  }

  static Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onHomeIntent') {
      _launcherReturnHandler?.call();
    }
    return null;
  }

  Future<List<InstalledAppItem>> getInstalledApps() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('getInstalledApps');
      if (list == null) return const [];
      return list.whereType<Map>().map((m) {
        return InstalledAppItem(
          packageName: m['packageName'] as String? ?? '',
          label: m['label'] as String? ?? '',
          iconPath: m['iconPath'] as String? ?? '',
        );
      }).toList();
    } on MissingPluginException {
      return const [];
    }
  }

  Future<bool> launchApp(String packageName) async =>
      (await _invokeSafely<bool>(_channel, 'launchApp', {
            'packageName': packageName,
          })) ??
      false;

  Future<bool> openSystemSettings() async =>
      (await _invokeSafely<bool>(_channel, 'openSystemSettings')) ?? false;

  Future<bool> openHomeSettings() async =>
      (await _invokeSafely<bool>(_channel, 'openHomeSettings')) ?? false;

  Future<bool> getWifiConnected() async =>
      (await _invokeSafely<bool>(_channel, 'getWifiConnected')) ?? false;

  Future<bool> openWifiSettings() async =>
      (await _invokeSafely<bool>(_channel, 'openWifiSettings')) ?? false;

  Stream<bool> get wifiConnectedStream => _wifiEvents
      .receiveBroadcastStream()
      .map((event) => event == true)
      .handleError((_) {});

  Future<String?> pickWallpaper(String targetKey) {
    markInternalActivity();
    return _invokeSafely<String>(_channel, 'pickWallpaper', {'targetKey': targetKey});
  }

  Future<String?> pickGlbModel() {
    markInternalActivity();
    return _invokeSafely<String>(_channel, 'pickGlbModel');
  }

  Future<SystemMemoryInfo?> getMemoryInfo() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getMemoryInfo');
      if (res == null) return null;
      return SystemMemoryInfo(
        totalMemMb: (res['totalMemMb'] as num?)?.toInt() ?? 0,
        availMemMb: (res['availMemMb'] as num?)?.toInt() ?? 0,
        lowMemory: res['lowMemory'] as bool? ?? false,
      );
    } on MissingPluginException {
      return null;
    }
  }
}
