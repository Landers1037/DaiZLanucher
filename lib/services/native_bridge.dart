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

  Future<String?> pickWallpaper(String targetKey) =>
      _invokeSafely<String>(_channel, 'pickWallpaper', {'targetKey': targetKey});

  Future<String?> pickGlbModel() => _invokeSafely<String>(_channel, 'pickGlbModel');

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
