import 'dart:async';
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

  static String? _lastArtworkBase64;
  static Uint8List? _lastArtworkBytes;

  factory MediaPlaybackState.fromMap(Map<dynamic, dynamic> map) {
    final b64 = map['artworkBase64'] as String?;
    Uint8List? artwork;
    if (b64 != null && b64.isNotEmpty) {
      if (b64 == _lastArtworkBase64 && _lastArtworkBytes != null) {
        artwork = _lastArtworkBytes;
      } else {
        try {
          artwork = base64Decode(b64);
          _lastArtworkBase64 = b64;
          _lastArtworkBytes = artwork;
        } catch (_) {
          artwork = null;
        }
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

enum MediaArtworkSource {
  auto(
    'auto',
    '自动尝试全部来源（推荐）',
    '依次尝试 MediaSession、通知标准图标、通知自定义布局及酷我广播扩展字段',
  ),
  notificationRemoteViews(
    'notification_remote_views',
    '通知自定义布局 (RemoteViews)',
    '从通知栏自定义视图 bigContentView / contentView 的 ImageView 中抓取封面',
  ),
  notificationIcon(
    'notification_icon',
    '通知标准图标 (largeIcon)',
    '读取通知 largeIcon / EXTRA_LARGE_ICON* / EXTRA_PICTURE 字段',
  ),
  mediaSession(
    'media_session',
    '媒体会话 (MediaMetadata)',
    '读取 MediaMetadata 的 ALBUM_ART / ART / *_URI 及自定义扩展键',
  ),
  kuwoBroadcastExtra(
    'kuwo_broadcast_extra',
    '酷我广播扩展字段',
    '读取 PLAYER_STATUS 广播附带的常见封面字段及自定义扩展键',
  ),
  defaultOnly(
    'default_only',
    '仅显示默认封面',
    '不抓取播放器封面，始终显示所选的默认封面样式',
  );

  const MediaArtworkSource(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static MediaArtworkSource fromKey(String? key) {
    return MediaArtworkSource.values.firstWhere(
      (e) => e.key == key,
      orElse: () => MediaArtworkSource.auto,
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
    this.hasBitmap = false,
    this.artUri = '',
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
      hasBitmap: map['hasBitmap'] as bool? ?? false,
      artUri: map['artUri'] as String? ?? '',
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
  final bool hasBitmap;
  final String artUri;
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
    this.hasIconArtwork = false,
    this.hasRemoteViewsArtwork = false,
    this.hasLargeIcon = false,
    this.hasContentView = false,
    this.hasBigContentView = false,
    this.extraKeys = const [],
  });

  factory MediaNotificationDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    final rawExtraKeys = map['extraKeys'] as List<dynamic>? ?? const [];
    return MediaNotificationDiagnostic(
      packageName: map['packageName'] as String? ?? '',
      isMediaStyle: map['isMediaStyle'] as bool? ?? false,
      hasSessionToken: map['hasSessionToken'] as bool? ?? false,
      title: map['title'] as String? ?? '',
      artist: map['artist'] as String? ?? '',
      album: map['album'] as String? ?? '',
      lyricHint: map['lyricHint'] as String? ?? '',
      hasArtwork: map['hasArtwork'] as bool? ?? false,
      hasIconArtwork: map['hasIconArtwork'] as bool? ?? false,
      hasRemoteViewsArtwork: map['hasRemoteViewsArtwork'] as bool? ?? false,
      hasLargeIcon: map['hasLargeIcon'] as bool? ?? false,
      hasContentView: map['hasContentView'] as bool? ?? false,
      hasBigContentView: map['hasBigContentView'] as bool? ?? false,
      extraKeys: rawExtraKeys.map((e) => e.toString()).toList(),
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
  final bool hasIconArtwork;
  final bool hasRemoteViewsArtwork;
  final bool hasLargeIcon;
  final bool hasContentView;
  final bool hasBigContentView;
  final List<String> extraKeys;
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
    this.extraKeys = const [],
    this.extraPreviews = const {},
  });

  factory KuwoBroadcastDiagnostic.fromMap(Map<dynamic, dynamic> map) {
    final rawApps = map['installedApps'] as List<dynamic>? ?? const [];
    final rawKeys = map['extraKeys'] as List<dynamic>? ?? const [];
    final rawPreviews = map['extraPreviews'] as Map<dynamic, dynamic>? ?? const {};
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
      extraKeys: rawKeys.map((e) => e.toString()).toList(),
      extraPreviews: rawPreviews.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      ),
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
  final List<String> extraKeys;
  final Map<String, String> extraPreviews;
}

class MediaDiagnostics {
  const MediaDiagnostics({
    required this.hasPermission,
    required this.serviceConnected,
    required this.isSystemMusicActive,
    required this.preferredChannel,
    required this.verifiedChannel,
    required this.lastCommandSummary,
    this.artworkSource = 'auto',
    this.customArtworkExtraKeys = const [],
    this.lastArtworkOrigin = '',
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
    final rawCustomKeys = map['customArtworkExtraKeys'] as List<dynamic>? ?? const [];
    return MediaDiagnostics(
      hasPermission: map['hasPermission'] as bool? ?? false,
      serviceConnected: map['serviceConnected'] as bool? ?? false,
      isSystemMusicActive: map['isSystemMusicActive'] as bool? ?? false,
      preferredChannel: map['preferredChannel'] as String? ?? 'auto',
      verifiedChannel: map['verifiedChannel'] as String? ?? '',
      lastCommandSummary: map['lastCommandSummary'] as String? ?? '',
      artworkSource: map['artworkSource'] as String? ?? 'auto',
      customArtworkExtraKeys: rawCustomKeys.map((e) => e.toString()).toList(),
      lastArtworkOrigin: map['lastArtworkOrigin'] as String? ?? '',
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
  final String artworkSource;
  final List<String> customArtworkExtraKeys;
  final String lastArtworkOrigin;
  final List<MediaSessionDiagnostic> activeSessions;
  final List<MediaNotificationDiagnostic> notifications;
  final KuwoBroadcastDiagnostic kuwoBroadcast;

  String toReportText() {
    final buf = StringBuffer()
      ..writeln('权限与服务: 通知权限=${hasPermission ? "已授权" : "未授权"}, 监听服务=${serviceConnected ? "已连接" : "未连接"}, 系统音频=${isSystemMusicActive ? "播放中" : "空闲"}')
      ..writeln('播控通道: 当前策略=$preferredChannel, 已验证=${verifiedChannel.isEmpty ? "无" : verifiedChannel}')
      ..writeln('封面抓取: 策略=$artworkSource, 命中来源=${lastArtworkOrigin.isEmpty ? "无" : lastArtworkOrigin}, 自定义键=${customArtworkExtraKeys.isEmpty ? "无" : customArtworkExtraKeys.join(",")}')
      ..writeln('最近指令: ${lastCommandSummary.isEmpty ? "无" : lastCommandSummary}')
      ..writeln('酷我安装包: ${kuwoBroadcast.installedApps.isEmpty ? "未检测到" : kuwoBroadcast.installedApps.map((e) => "${e.packageName} v${e.versionName}(${e.versionCode})").join("; ")}')
      ..writeln('酷我广播: 已注册=${kuwoBroadcast.registered}, 收包=${kuwoBroadcast.receivedCount}, Action=${kuwoBroadcast.lastAction}, 状态=${kuwoBroadcast.statusName}, 歌名="${kuwoBroadcast.title}", 歌手="${kuwoBroadcast.artist}", 专辑="${kuwoBroadcast.album}", 扩展键=${kuwoBroadcast.extraKeys.join(",")}, 最近发送=${kuwoBroadcast.lastSentCommand}->${kuwoBroadcast.lastSentTargets}')
      ..writeln('媒体会话(${activeSessions.length}):');
    for (final s in activeSessions) {
      buf.writeln('  - ${s.packageName}${s.isPreferred ? " [当前]" : ""}: state=${s.playbackState}, actions=${s.actions}, bitmap=${s.hasBitmap}, artUri="${s.artUri}", title="${s.title}", artist="${s.artist}", album="${s.album}"');
    }
    buf.writeln('通知缓存(${notifications.length}):');
    for (final n in notifications) {
      buf.writeln('  - ${n.packageName}: mediaStyle=${n.isMediaStyle}, token=${n.hasSessionToken}, iconArt=${n.hasIconArtwork}, remoteViewsArt=${n.hasRemoteViewsArtwork}, largeIcon=${n.hasLargeIcon}, contentView=${n.hasContentView}, bigView=${n.hasBigContentView}, extraKeys=${n.extraKeys.join(",")}, title="${n.title}", artist="${n.artist}", lyric="${n.lyricHint}"');
    }
    return buf.toString().trim();
  }
}

class MediaBridge {
  static const _method = MethodChannel('daiz_launcher/media');
  static const _events = EventChannel('daiz_launcher/media_events');
  static const _spectrumEvents = EventChannel('daiz_launcher/spectrum_events');

  static StreamController<MediaPlaybackState>? _mediaController;
  static StreamSubscription<dynamic>? _mediaNativeSub;
  static StreamController<List<double>>? _spectrumController;
  static StreamSubscription<dynamic>? _spectrumNativeSub;
  static final Set<Object> _spectrumOwners = <Object>{};
  static Future<void> _spectrumLock = Future<void>.value();
  static bool _nativeSpectrumCapturing = false;

  Stream<MediaPlaybackState> get stream => _ensureMediaStream();

  Stream<List<double>> get spectrumStream => _ensureSpectrumStream();

  static Stream<MediaPlaybackState> _ensureMediaStream() {
    _mediaController ??= StreamController<MediaPlaybackState>.broadcast(
      onListen: _listenNativeMedia,
      onCancel: _cancelNativeMedia,
    );
    return _mediaController!.stream;
  }

  static void _listenNativeMedia() {
    _mediaNativeSub ??= _events.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          _mediaController?.add(MediaPlaybackState.fromMap(event));
        }
      },
      onError: (_) {},
    );
  }

  static void _cancelNativeMedia() {
    _mediaNativeSub?.cancel();
    _mediaNativeSub = null;
  }

  static Stream<List<double>> _ensureSpectrumStream() {
    _spectrumController ??= StreamController<List<double>>.broadcast(
      onListen: _listenNativeSpectrum,
      onCancel: _cancelNativeSpectrum,
    );
    return _spectrumController!.stream;
  }

  static void _listenNativeSpectrum() {
    _spectrumNativeSub ??= _spectrumEvents.receiveBroadcastStream().listen(
      (event) {
        if (event is! List) {
          _spectrumController?.add(const <double>[]);
          return;
        }
        _spectrumController?.add(
          event
              .map((value) => (value as num?)?.toDouble() ?? 0.0)
              .toList(growable: false),
        );
      },
      onError: (_) {},
    );
  }

  static void _cancelNativeSpectrum() {
    _spectrumNativeSub?.cancel();
    _spectrumNativeSub = null;
  }

  static Future<T> _withSpectrumLock<T>(Future<T> Function() action) {
    final previous = _spectrumLock;
    final gate = Completer<void>();
    _spectrumLock = gate.future;
    return previous.then((_) => action()).whenComplete(gate.complete);
  }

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

  Future<bool> setArtworkFetchConfig({
    required String source,
    required List<String> customExtraKeys,
  }) async =>
      (await _invokeSafely<bool>(_method, 'setArtworkFetchConfig', {
            'source': source,
            'customExtraKeys': customExtraKeys,
          })) ??
      false;

  Future<bool> testMediaChannel(String channel, String command) async =>
      (await _invokeSafely<bool>(_method, 'testMediaChannel', {
            'channel': channel,
            'command': command,
          })) ??
      false;

  Future<bool> hasAudioPermission() async =>
      (await _invokeSafely<bool>(_method, 'hasAudioPermission')) ?? false;

  Future<bool> requestAudioPermission() async {
    SystemBridge.markInternalActivity();
    return (await _invokeSafely<bool>(_method, 'requestAudioPermission')) ?? false;
  }

  Future<bool> startSpectrumCapture() async =>
      (await _invokeSafely<bool>(_method, 'startSpectrumCapture')) ?? false;

  Future<bool> stopSpectrumCapture() async =>
      (await _invokeSafely<bool>(_method, 'stopSpectrumCapture')) ?? false;

  /// 按持有者申请频谱采集；仅首个持有者会真正启动原生采集。
  Future<bool> acquireSpectrumCapture(Object owner) {
    return _withSpectrumLock(() async {
      final alreadyHeld = _spectrumOwners.contains(owner);
      _spectrumOwners.add(owner);
      if (_nativeSpectrumCapturing) return true;
      final started = await startSpectrumCapture();
      if (!started) {
        if (!alreadyHeld) {
          _spectrumOwners.remove(owner);
        }
        await stopSpectrumCapture();
        _nativeSpectrumCapturing = false;
        return false;
      }
      _nativeSpectrumCapturing = true;
      return true;
    });
  }

  /// 释放持有者的频谱采集；全部释放后才停止原生采集。
  Future<bool> releaseSpectrumCapture(Object owner) {
    return _withSpectrumLock(() async {
      if (!_spectrumOwners.remove(owner)) return true;
      if (_spectrumOwners.isNotEmpty) return true;
      _nativeSpectrumCapturing = false;
      return stopSpectrumCapture();
    });
  }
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

class UpdateDownloadProgress {
  const UpdateDownloadProgress({
    required this.received,
    required this.total,
  });

  final int received;
  final int total;

  double? get fraction {
    if (total <= 0) return null;
    return (received / total).clamp(0.0, 1.0);
  }
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SystemBridge {
  static const _channel = MethodChannel('daiz_launcher/system');
  static const _wifiEvents = EventChannel('daiz_launcher/wifi_events');
  static const _updateEvents = EventChannel('daiz_launcher/update_events');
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

  Stream<UpdateDownloadProgress> get updateDownloadProgressStream =>
      _updateEvents.receiveBroadcastStream().map((event) {
        if (event is Map) {
          return UpdateDownloadProgress(
            received: (event['received'] as num?)?.toInt() ?? 0,
            total: (event['total'] as num?)?.toInt() ?? 0,
          );
        }
        return const UpdateDownloadProgress(received: 0, total: 0);
      }).handleError((_) {});

  Future<String> downloadUpdateApk() async {
    try {
      final path = await _channel.invokeMethod<String>('downloadUpdateApk');
      if (path == null || path.isEmpty) {
        throw const UpdateDownloadException('下载更新包失败');
      }
      return path;
    } on MissingPluginException {
      throw const UpdateDownloadException('当前环境无法下载更新包');
    } on PlatformException catch (e) {
      throw UpdateDownloadException(_friendlyUpdateError(e.message));
    }
  }

  Future<bool> installUpdateApk() async {
    markInternalActivity();
    return (await _invokeSafely<bool>(_channel, 'installUpdateApk')) ?? false;
  }

  Future<bool> setDebugLogEnabled(bool enabled) async =>
      (await _invokeSafely<bool>(_channel, 'setDebugLogEnabled', {
            'enabled': enabled,
          })) ??
      false;

  Future<String> getDebugLogs() async =>
      (await _invokeSafely<String>(_channel, 'getDebugLogs')) ?? '';

  Future<bool> clearDebugLogs() async =>
      (await _invokeSafely<bool>(_channel, 'clearDebugLogs')) ?? false;

  static String _friendlyUpdateError(String? message) {
    final text = message?.trim() ?? '';
    if (text.isEmpty) return '下载更新包失败';
    final lower = text.toLowerCase();
    if (lower.contains('bad_decrypt') ||
        lower.contains('bad_record_mac') ||
        lower.contains('ssl') ||
        lower.contains('protocol error')) {
      return '下载更新包时网络加密连接失败，请重试';
    }
    return text;
  }
}

class VehicleSnapshot {
  const VehicleSnapshot({
    required this.canConnected,
    required this.activeSource,
    required this.speedKmh,
    required this.speedSource,
    required this.gear,
    required this.isReverse,
    this.handbrakeEngaged,
    required this.frontLeftDoor,
    required this.frontRightDoor,
    required this.rearLeftDoor,
    required this.rearRightDoor,
    required this.trunkOpen,
    required this.hoodOpen,
    required this.rpm,
    required this.batteryVoltage,
    required this.fuelConsumption,
    required this.fuelLevelPercent,
    required this.mileageKm,
    required this.outdoorTempC,
    this.driverSeatbeltBuckled,
    this.acOn,
    this.acRecircOn,
    this.acSyncOn,
    this.acFanLevel,
    this.acLeftTempLabel,
    this.acRightTempLabel,
    this.acAirInfoOn,
    required this.updatedAtMs,
  });

  factory VehicleSnapshot.empty() => const VehicleSnapshot(
        canConnected: false,
        activeSource: '',
        speedKmh: null,
        speedSource: 'none',
        gear: null,
        isReverse: false,
        handbrakeEngaged: null,
        frontLeftDoor: null,
        frontRightDoor: null,
        rearLeftDoor: null,
        rearRightDoor: null,
        trunkOpen: null,
        hoodOpen: null,
        rpm: null,
        batteryVoltage: null,
        fuelConsumption: null,
        fuelLevelPercent: null,
        mileageKm: null,
        outdoorTempC: null,
        driverSeatbeltBuckled: null,
        acOn: null,
        acRecircOn: null,
        acSyncOn: null,
        acFanLevel: null,
        acLeftTempLabel: null,
        acRightTempLabel: null,
        acAirInfoOn: null,
        updatedAtMs: 0,
      );

  factory VehicleSnapshot.fromMap(Map<dynamic, dynamic> map) {
    bool? optBool(String key) {
      final v = map[key];
      return v is bool ? v : null;
    }

    return VehicleSnapshot(
      canConnected: map['canConnected'] as bool? ?? false,
      activeSource: map['activeSource'] as String? ?? '',
      speedKmh: (map['speedKmh'] as num?)?.toDouble(),
      speedSource: map['speedSource'] as String? ?? 'none',
      gear: map['gear'] as String?,
      isReverse: map['isReverse'] as bool? ?? false,
      handbrakeEngaged: optBool('handbrakeEngaged'),
      frontLeftDoor: optBool('frontLeftDoor'),
      frontRightDoor: optBool('frontRightDoor'),
      rearLeftDoor: optBool('rearLeftDoor'),
      rearRightDoor: optBool('rearRightDoor'),
      trunkOpen: optBool('trunkOpen'),
      hoodOpen: optBool('hoodOpen'),
      rpm: (map['rpm'] as num?)?.toInt(),
      batteryVoltage: (map['batteryVoltage'] as num?)?.toDouble(),
      fuelConsumption: (map['fuelConsumption'] as num?)?.toDouble(),
      fuelLevelPercent: (map['fuelLevelPercent'] as num?)?.toInt(),
      mileageKm: (map['mileageKm'] as num?)?.toDouble(),
      outdoorTempC: (map['outdoorTempC'] as num?)?.toDouble(),
      driverSeatbeltBuckled: optBool('driverSeatbeltBuckled'),
      acOn: optBool('acOn'),
      acRecircOn: optBool('acRecircOn'),
      acSyncOn: optBool('acSyncOn'),
      acFanLevel: (map['acFanLevel'] as num?)?.toInt(),
      acLeftTempLabel: map['acLeftTempLabel'] as String?,
      acRightTempLabel: map['acRightTempLabel'] as String?,
      acAirInfoOn: optBool('acAirInfoOn'),
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  final bool canConnected;
  final String activeSource;
  final double? speedKmh;
  final String speedSource; // 'can' | 'gps' | 'none'
  final String? gear;
  final bool isReverse;
  final bool? handbrakeEngaged;
  final bool? frontLeftDoor;
  final bool? frontRightDoor;
  final bool? rearLeftDoor;
  final bool? rearRightDoor;
  final bool? trunkOpen;
  final bool? hoodOpen;
  final int? rpm;
  final double? batteryVoltage;
  final double? fuelConsumption;
  final int? fuelLevelPercent;
  final double? mileageKm;
  final double? outdoorTempC;
  final bool? driverSeatbeltBuckled;
  final bool? acOn;
  final bool? acRecircOn;
  final bool? acSyncOn;
  final int? acFanLevel;
  final String? acLeftTempLabel;
  final String? acRightTempLabel;
  final bool? acAirInfoOn;
  final int updatedAtMs;

  bool get hasDoorData =>
      frontLeftDoor != null ||
      frontRightDoor != null ||
      rearLeftDoor != null ||
      rearRightDoor != null ||
      trunkOpen != null ||
      hoodOpen != null;

  List<String> get openDoorsList {
    final open = <String>[];
    if (frontLeftDoor == true) open.add('主驾门');
    if (frontRightDoor == true) open.add('副驾门');
    if (rearLeftDoor == true) open.add('左后门');
    if (rearRightDoor == true) open.add('右后门');
    if (trunkOpen == true) open.add('后备箱');
    if (hoodOpen == true) open.add('前机盖');
    return open;
  }

  bool get hasAnyOpenDoor => openDoorsList.isNotEmpty;

  String get effectiveGearLabel {
    final g = gear?.trim() ?? '';
    if (g.isNotEmpty) return g;
    if (isReverse) return 'R';
    return '--';
  }
}

class CanLogEntry {
  const CanLogEntry({
    required this.timestampMs,
    required this.source,
    required this.action,
    required this.summary,
    required this.hex,
  });

  factory CanLogEntry.fromMap(Map<dynamic, dynamic> map) {
    return CanLogEntry(
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
      source: map['source'] as String? ?? '',
      action: map['action'] as String? ?? '',
      summary: map['summary'] as String? ?? '',
      hex: map['hex'] as String? ?? '',
    );
  }

  final int timestampMs;
  final String source;
  final String action;
  final String summary;
  final String hex;
}

class VehicleDiagnostics {
  const VehicleDiagnostics({
    required this.receiverRegistered,
    required this.listeningActionCount,
    required this.customActions,
    required this.gpsFallbackEnabled,
    required this.hasLocationPermission,
    this.hasWriteSettingsPermission = false,
    required this.gpsActive,
    required this.canConnected,
    required this.activeSource,
    required this.lastBroadcastAction,
    required this.lastFrameHex,
    required this.receivedBroadcastCount,
    this.aidlBound = false,
    this.aidlAuthOk = false,
    this.aidlAuthLabel = '',
    this.aidlPacketCount = 0,
    this.aidlLastPacketType = '',
    this.aidlLastError = '',
    required this.detectedCanPackages,
    required this.systemProperties,
    required this.snapshot,
    required this.logs,
    required this.reportText,
    this.probeText = '',
  });

  factory VehicleDiagnostics.fromMap(Map<dynamic, dynamic> map) {
    final rawProps = map['systemProperties'] as Map<dynamic, dynamic>? ?? const {};
    final props = <String, String>{};
    for (final entry in rawProps.entries) {
      props[entry.key.toString()] = entry.value?.toString() ?? '';
    }
    final rawSnap = map['snapshot'] as Map<dynamic, dynamic>?;
    return VehicleDiagnostics(
      receiverRegistered: map['receiverRegistered'] as bool? ?? false,
      listeningActionCount: (map['listeningActionCount'] as num?)?.toInt() ?? 0,
      customActions: (map['customActions'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      gpsFallbackEnabled: map['gpsFallbackEnabled'] as bool? ?? true,
      hasLocationPermission: map['hasLocationPermission'] as bool? ?? false,
      hasWriteSettingsPermission: map['hasWriteSettingsPermission'] as bool? ?? false,
      gpsActive: map['gpsActive'] as bool? ?? false,
      canConnected: map['canConnected'] as bool? ?? false,
      activeSource: map['activeSource'] as String? ?? '',
      lastBroadcastAction: map['lastBroadcastAction'] as String? ?? '',
      lastFrameHex: map['lastFrameHex'] as String? ?? '',
      receivedBroadcastCount: (map['receivedBroadcastCount'] as num?)?.toInt() ?? 0,
      aidlBound: map['aidlBound'] as bool? ?? false,
      aidlAuthOk: map['aidlAuthOk'] as bool? ?? false,
      aidlAuthLabel: map['aidlAuthLabel'] as String? ?? '',
      aidlPacketCount: (map['aidlPacketCount'] as num?)?.toInt() ?? 0,
      aidlLastPacketType: map['aidlLastPacketType'] as String? ?? '',
      aidlLastError: map['aidlLastError'] as String? ?? '',
      detectedCanPackages: (map['detectedCanPackages'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      systemProperties: props,
      snapshot: rawSnap != null ? VehicleSnapshot.fromMap(rawSnap) : VehicleSnapshot.empty(),
      logs: (map['logs'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(CanLogEntry.fromMap)
          .toList(growable: false),
      reportText: map['reportText'] as String? ?? '',
      probeText: map['probeText'] as String? ?? '',
    );
  }

  final bool receiverRegistered;
  final int listeningActionCount;
  final List<String> customActions;
  final bool gpsFallbackEnabled;
  final bool hasLocationPermission;
  final bool hasWriteSettingsPermission;
  final bool gpsActive;
  final bool canConnected;
  final String activeSource;
  final String lastBroadcastAction;
  final String lastFrameHex;
  final int receivedBroadcastCount;
  final bool aidlBound;
  final bool aidlAuthOk;
  final String aidlAuthLabel;
  final int aidlPacketCount;
  final String aidlLastPacketType;
  final String aidlLastError;
  final List<String> detectedCanPackages;
  final Map<String, String> systemProperties;
  final VehicleSnapshot snapshot;
  final List<CanLogEntry> logs;
  final String reportText;
  final String probeText;
}

class DiagHttpServerStatus {
  const DiagHttpServerStatus({
    required this.running,
    required this.port,
    required this.urls,
    required this.rootPath,
    required this.error,
  });

  final bool running;
  final int port;
  final List<String> urls;
  final String rootPath;
  final String error;

  factory DiagHttpServerStatus.fromMap(Map<dynamic, dynamic> map) {
    final rawUrls = map['urls'];
    return DiagHttpServerStatus(
      running: map['running'] as bool? ?? false,
      port: (map['port'] as num?)?.toInt() ?? 8765,
      urls: rawUrls is List
          ? rawUrls.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const [],
      rootPath: map['rootPath'] as String? ?? '',
      error: map['error'] as String? ?? '',
    );
  }

  factory DiagHttpServerStatus.unavailable([String error = '']) {
    return DiagHttpServerStatus(
      running: false,
      port: 8765,
      urls: const [],
      rootPath: '',
      error: error,
    );
  }
}

class VehicleBridge {
  static const _method = MethodChannel('daiz_launcher/vehicle');
  static const _events = EventChannel('daiz_launcher/vehicle_stream');

  static StreamController<VehicleSnapshot>? _controller;
  static StreamSubscription<dynamic>? _nativeSub;

  Stream<VehicleSnapshot> get snapshotStream => _ensureStream();

  static Stream<VehicleSnapshot> _ensureStream() {
    _controller ??= StreamController<VehicleSnapshot>.broadcast(
      onListen: _listenNative,
      onCancel: _cancelNative,
    );
    return _controller!.stream;
  }

  static void _listenNative() {
    _nativeSub ??= _events.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          _controller?.add(VehicleSnapshot.fromMap(event));
        }
      },
      onError: (_) {},
    );
  }

  static void _cancelNative() {
    _nativeSub?.cancel();
    _nativeSub = null;
  }

  Future<VehicleSnapshot> getSnapshot() async {
    try {
      final res = await _method.invokeMapMethod<dynamic, dynamic>('getSnapshot');
      if (res == null) return VehicleSnapshot.empty();
      return VehicleSnapshot.fromMap(res);
    } on MissingPluginException {
      return VehicleSnapshot.empty();
    } on PlatformException {
      return VehicleSnapshot.empty();
    }
  }

  Future<VehicleDiagnostics?> getDiagnostics() async {
    try {
      final res = await _method.invokeMapMethod<dynamic, dynamic>('getDiagnostics');
      if (res == null) return null;
      return VehicleDiagnostics.fromMap(res);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> clearLogs() async =>
      (await _invokeSafely<bool>(_method, 'clearLogs')) ?? false;

  Future<bool> setProbeMode(bool enabled) async =>
      (await _invokeSafely<bool>(_method, 'setProbeMode', {
            'enabled': enabled,
          })) ??
      false;

  /// 导出诊断报告，返回 ZIP 路径；失败时抛出 [PlatformException]。
  Future<String?> exportAnalysis() async {
    try {
      return await _method.invokeMethod<String>('exportAnalysis');
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> setCustomActions(List<String> actions) async =>
      (await _invokeSafely<bool>(_method, 'setCustomActions', {
            'actions': actions,
          })) ??
      false;

  Future<bool> setGpsFallbackEnabled(bool enabled) async =>
      (await _invokeSafely<bool>(_method, 'setGpsFallbackEnabled', {
            'enabled': enabled,
          })) ??
      false;

  Future<bool> setCarInfoRefreshPolicy({
    required bool enabled,
    required int intervalMs,
  }) async =>
      (await _invokeSafely<bool>(_method, 'setCarInfoRefreshPolicy', {
            'enabled': enabled,
            'intervalMs': intervalMs,
          })) ??
      false;

  Future<bool> hasLocationPermission() async =>
      (await _invokeSafely<bool>(_method, 'hasLocationPermission')) ?? false;

  Future<bool> requestLocationPermission() async {
    SystemBridge.markInternalActivity();
    return (await _invokeSafely<bool>(_method, 'requestLocationPermission')) ?? false;
  }

  Future<bool> hasWriteSettingsPermission() async =>
      (await _invokeSafely<bool>(_method, 'hasWriteSettingsPermission')) ?? false;

  Future<bool> openWriteSettings() async {
    SystemBridge.markInternalActivity();
    return (await _invokeSafely<bool>(_method, 'openWriteSettings')) ?? false;
  }

  Future<DiagHttpServerStatus> startDiagHttpServer() async {
    return _invokeDiagHttpStatus('startDiagHttpServer');
  }

  Future<DiagHttpServerStatus> stopDiagHttpServer() async {
    return _invokeDiagHttpStatus('stopDiagHttpServer');
  }

  Future<DiagHttpServerStatus> getDiagHttpServerStatus() async {
    return _invokeDiagHttpStatus('getDiagHttpServerStatus');
  }

  Future<DiagHttpServerStatus> _invokeDiagHttpStatus(String method) async {
    try {
      final res = await _method.invokeMapMethod<dynamic, dynamic>(method);
      if (res == null) {
        return DiagHttpServerStatus.unavailable('当前平台不支持 HTTP 传输服务');
      }
      return DiagHttpServerStatus.fromMap(res);
    } on MissingPluginException {
      return DiagHttpServerStatus.unavailable('当前平台不支持 HTTP 传输服务');
    } on PlatformException catch (e) {
      return DiagHttpServerStatus.unavailable(e.message ?? e.code);
    }
  }
}
