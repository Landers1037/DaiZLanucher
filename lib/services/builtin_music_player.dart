import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/music/music_play_mode.dart';
import 'package:daiz_launcher/music/music_text.dart';
import 'package:daiz_launcher/services/lx_source_host.dart';
import 'package:daiz_launcher/services/music_cache_store.dart';
import 'package:daiz_launcher/services/music_history_store.dart';
import 'package:daiz_launcher/services/music_lyric_service.dart';
import 'package:daiz_launcher/services/music_playlist_store.dart';
import 'package:daiz_launcher/services/music_search_service.dart';
import 'package:daiz_launcher/services/music_url_resolver.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class BuiltinMusicPlayer extends ChangeNotifier {
  BuiltinMusicPlayer._();

  static final BuiltinMusicPlayer instance = BuiltinMusicPlayer._();

  final MusicSearchService searchService = MusicSearchService();
  final MusicLyricService lyricService = MusicLyricService();
  final MusicPlaylistStore playlists = MusicPlaylistStore();
  final MusicHistoryStore history = MusicHistoryStore();
  final MusicCacheStore cache = MusicCacheStore();
  final LxSourceHost sourceHost = LxSourceHost();
  late final MusicUrlResolver urlResolver = MusicUrlResolver(sourceHost: sourceHost);

  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration?>? _durationSub;
  LauncherSettingsController? _settings;
  bool _ready = false;
  bool _resolving = false;
  String _error = '';
  String _sourceHint = '';
  MusicSong? _current;
  List<MusicSong> _queue = const [];
  int _queueIndex = -1;
  List<LyricLineData> _lyrics = const [];
  int _positionMs = 0;
  int _durationMs = 0;
  bool _playing = false;
  bool _sessionLoaded = false;
  int _playEpoch = 0;
  int _handledCompletedEpoch = -1;
  String? _streamUrl;
  DateTime? _lastSessionSaveAt;
  BuiltinAudioHandler? _handler;
  StreamSubscription<PlaybackEvent>? _eventSub;
  Future<void> _exclusivePlayerOp = Future<void>.value();
  BuiltinPlayMode _playMode = BuiltinPlayMode.sequential;
  final BuiltinShuffleCursor _shuffle = BuiltinShuffleCursor();

  static const _playModePrefsKey = 'builtin_music_play_mode';

  bool get isReady => _ready;
  BuiltinPlayMode get playMode => _playMode;
  String get playModeLabel => _playMode.label;
  bool get resolving => _resolving;
  String get error => _error;
  String get sourceHint => _sourceHint;
  MusicSong? get current => _current;
  List<MusicSong> get queue => _queue;
  List<LyricLineData> get lyrics => _lyrics;
  int get positionMs => _positionMs;
  int get durationMs => _durationMs > 0 ? _durationMs : (_current?.durationMs ?? 0);
  bool get isPlaying => _playing;
  int get lyricIndex => lyricIndexForPosition(_lyrics, _positionMs);

  BuiltinPlaybackSnapshot get snapshot => BuiltinPlaybackSnapshot(
        song: _current,
        isPlaying: _playing,
        positionMs: _positionMs,
        durationMs: durationMs,
        lyricHint: currentLyricText,
        resolving: _resolving,
        error: _error,
      );

  String get currentLyricText {
    final index = lyricIndex;
    if (index < 0 || index >= _lyrics.length) return '';
    return _lyrics[index].text;
  }

  Future<void> ensureReady(LauncherSettingsController settings) async {
    _settings = settings;
    if (_ready) {
      await sourceHost.ensureReady(settings.lxDownloadProxy);
      return;
    }
    await playlists.load();
    await history.load();
    await _loadPlayMode();
    _restoreSession();
    _rebuildShuffle();
    try {
      _player = AudioPlayer(
        userAgent:
            'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
        useProxyForRequestHeaders: false,
      );
      _eventSub = _player!.playbackEventStream.listen(
        (_) {},
        onError: (Object e, StackTrace _) {
          if (_isInterrupted(e)) return;
          _error = _shortError(e);
          notifyListeners();
        },
      );
      _positionSub = _player!.positionStream.listen((position) {
        _positionMs = position.inMilliseconds;
        notifyListeners();
        unawaited(_persistSession(throttled: true));
      });
      _durationSub = _player!.durationStream.listen((duration) {
        if (duration != null) {
          _durationMs = duration.inMilliseconds;
          notifyListeners();
        }
      });
      _stateSub = _player!.playerStateStream.listen((state) {
        _playing = state.playing;
        if (state.processingState == ProcessingState.completed &&
            _handledCompletedEpoch != _playEpoch) {
          _handledCompletedEpoch = _playEpoch;
          unawaited(_cacheFinishedStream());
          unawaited(_onTrackCompleted());
        }
        notifyListeners();
        _syncHandler();
      });
    } catch (_) {
      _player = null;
    }
    _ready = true;
    try {
      await sourceHost.ensureReady(settings.lxDownloadProxy);
      _sourceHint = sourceHost.usedCachedScript
          ? '当前代理下载失败，已使用上次缓存的音源脚本'
          : '';
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      _sourceHint = '音源脚本下载失败，可在设置中切换代理后重试';
    }
    notifyListeners();
  }

  Future<void> reloadSource(LauncherSettingsController settings) async {
    _settings = settings;
    _error = '';
    try {
      await sourceHost.ensureReady(settings.lxDownloadProxy, forceReload: true);
      _sourceHint = sourceHost.usedCachedScript
          ? '当前代理下载失败，已使用上次缓存的音源脚本'
          : '已切换音源下载代理';
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      _sourceHint = '音源脚本下载失败，可在设置中切换代理后重试';
    }
    notifyListeners();
  }

  Future<List<MusicSong>> search(String keyword) => searchService.search(keyword);

  Future<void> playSong(MusicSong song, {List<MusicSong>? queue}) async {
    final settings = _settings;
    if (settings == null) {
      throw Exception('播放器尚未初始化');
    }
    await ensureReady(settings);
    if (_current?.key == song.key) {
      if (_resolving) return;
      if (_sessionLoaded) {
        if (queue != null && queue.isNotEmpty) {
          _queue = List<MusicSong>.unmodifiable(queue);
          _queueIndex = _queue.indexWhere((item) => item.key == song.key);
          if (_queueIndex < 0) {
            _queue = [song, ..._queue];
            _queueIndex = 0;
          }
          _rebuildShuffle();
        }
        if (!_playing) await play();
        notifyListeners();
        return;
      }
    }
    _queue = List<MusicSong>.unmodifiable(queue ?? [song]);
    _queueIndex = _queue.indexWhere((item) => item.key == song.key);
    if (_queueIndex < 0) {
      _queue = [song, ..._queue];
      _queueIndex = 0;
    }
    _rebuildShuffle();
    await _playCurrent();
  }

  Future<void> playPause() async {
    if (_current == null) return;
    if (_resolving) return;
    if (!_sessionLoaded) {
      await _playCurrent(startPositionMs: _positionMs);
      return;
    }
    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await player.pause();
      await _persistSession();
    } else {
      unawaited(player.play());
    }
  }

  Future<void> play() async {
    if (_current == null) return;
    if (_resolving) return;
    if (!_sessionLoaded) {
      await _playCurrent(startPositionMs: _positionMs);
      return;
    }
    final player = _player;
    if (player != null) unawaited(player.play());
  }

  Future<void> pause() async {
    await _player?.pause();
    await _persistSession();
  }

  Future<void> playNext() async {
    if (_queue.isEmpty) return;
    _queueIndex = _nextIndex();
    await _playCurrent();
  }

  Future<void> playPrevious() async {
    if (_queue.isEmpty) return;
    _queueIndex = _previousIndex();
    await _playCurrent();
  }

  Future<void> cyclePlayMode() async {
    _playMode = _playMode.next;
    _rebuildShuffle();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playModePrefsKey, _playMode.name);
    } catch (_) {}
  }

  Future<void> seek(Duration position) async {
    _positionMs = position.inMilliseconds;
    if (_sessionLoaded) {
      await _player?.seek(position);
    }
    await _persistSession();
    notifyListeners();
    _syncHandler();
  }

  Future<void> stopAndReset() async {
    await _player?.stop();
    cache.markPlaying(null);
    _playing = false;
    notifyListeners();
    _syncHandler();
  }

  Future<void> _playCurrent({int startPositionMs = 0}) async {
    if (_queueIndex < 0 || _queueIndex >= _queue.length) return;
    final epoch = ++_playEpoch;
    final song = _queue[_queueIndex];
    _current = song;
    _resolving = true;
    _error = '';
    _lyrics = const [];
    _positionMs = startPositionMs;
    _durationMs = song.durationMs;
    _sessionLoaded = false;
    _streamUrl = null;
    notifyListeners();
    unawaited(history.addRecent(song));
    unawaited(_persistSession());
    unawaited(_loadLyrics(song));
    try {
      final player = _player;
      if (player == null) {
        throw Exception('当前环境无法播放音频');
      }
      const quality = '128k';
      var cached = await cache.existingFile(song, quality);
      String? url;
      if (cached == null) {
        url = await urlResolver.resolve(
          song,
          quality: quality,
          proxy: _settings!.lxDownloadProxy,
        );
        if (epoch != _playEpoch) return;
        try {
          cached = await cache.download(song: song, quality: quality, url: url);
        } catch (_) {
          cached = null;
        }
      }
      if (epoch != _playEpoch) return;
      await _runExclusivePlayerOp(() async {
        if (epoch != _playEpoch) return;
        final startAt = startPositionMs > 0
            ? Duration(milliseconds: startPositionMs)
            : null;
        try {
          if (cached != null) {
            cache.markPlaying(cached.path);
            await player.setFilePath(cached.path, initialPosition: startAt);
          } else {
            await _startStreaming(player, url!, startAt);
          }
        } catch (e) {
          if (cached == null || epoch != _playEpoch || _isInterrupted(e)) {
            rethrow;
          }
          cache.markPlaying(null);
          try {
            await cached.delete();
          } catch (_) {}
          final fallback = url ??
              await urlResolver.resolve(
                song,
                quality: quality,
                proxy: _settings!.lxDownloadProxy,
              );
          if (epoch != _playEpoch) return;
          await _startStreaming(player, fallback, startAt);
        }
        if (epoch != _playEpoch) return;
        _sessionLoaded = true;
        unawaited(player.play());
        await _persistSession();
      });
    } catch (e) {
      if (epoch != _playEpoch) return;
      if (_isInterrupted(e)) {
        if (_sessionLoaded || (_player?.playing ?? false)) return;
        _error = '播放被中断，请重试';
        return;
      }
      _error = _shortError(e);
    } finally {
      if (epoch == _playEpoch) {
        _resolving = false;
        notifyListeners();
        _syncHandler();
      }
    }
  }

  Future<void> _startStreaming(
    AudioPlayer player,
    String url,
    Duration? startAt,
  ) async {
    cache.markPlaying(null);
    _streamUrl = url;
    await player.setUrl(
      url,
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
        'Accept': '*/*',
      },
      initialPosition: startAt,
    );
  }

  Future<void> _runExclusivePlayerOp(Future<void> Function() action) {
    final previous = _exclusivePlayerOp;
    final done = Completer<void>();
    _exclusivePlayerOp = done.future;
    return previous.catchError((_) {}).then((_) => action()).whenComplete(() {
      if (!done.isCompleted) done.complete();
    });
  }

  bool _isInterrupted(Object error) {
    if (error is PlayerInterruptedException) return true;
    final text = error.toString();
    return text.contains('Loading interrupted') ||
        text.contains('PlayerInterruptedException');
  }

  String _shortError(Object error) {
    final text = error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (_isInterrupted(error)) return '播放被中断，请重试';
    if (text.length <= 72) return text;
    return '${text.substring(0, 72)}...';
  }

  Future<void> _loadPlayMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _playMode = BuiltinPlayMode.fromStorage(prefs.getString(_playModePrefsKey));
    } catch (_) {
      _playMode = BuiltinPlayMode.sequential;
    }
  }

  void _rebuildShuffle() {
    _shuffle.rebuild(length: _queue.length, currentIndex: _queueIndex);
  }

  int _nextIndex() {
    if (_playMode == BuiltinPlayMode.shuffle) {
      return _shuffle.next(length: _queue.length, currentIndex: _queueIndex);
    }
    return nextSequentialIndex(_queueIndex, _queue.length);
  }

  int _previousIndex() {
    if (_playMode == BuiltinPlayMode.shuffle) {
      return _shuffle.previous(length: _queue.length, currentIndex: _queueIndex);
    }
    return previousSequentialIndex(_queueIndex, _queue.length);
  }

  Future<void> _onTrackCompleted() async {
    if (_playMode == BuiltinPlayMode.repeatOne) {
      await _replayCurrent();
      return;
    }
    await playNext();
  }

  Future<void> _replayCurrent() async {
    final player = _player;
    if (player != null && _sessionLoaded) {
      _handledCompletedEpoch = -1;
      _positionMs = 0;
      await player.seek(Duration.zero);
      unawaited(player.play());
      notifyListeners();
      _syncHandler();
      await _persistSession();
      return;
    }
    await _playCurrent();
  }

  void _restoreSession() {
    if (_current != null) return;
    final session = history.session;
    final song = session.current;
    if (song == null) return;
    _current = song;
    _queue = session.queue.isNotEmpty ? session.queue : [song];
    _queueIndex = session.queueIndex;
    if (_queueIndex < 0 || _queueIndex >= _queue.length) {
      _queueIndex = _queue.indexWhere((item) => item.key == song.key);
      if (_queueIndex < 0) {
        _queue = [song, ..._queue];
        _queueIndex = 0;
      }
    }
    _positionMs = session.positionMs;
    _durationMs = session.durationMs > 0 ? session.durationMs : song.durationMs;
    _sessionLoaded = false;
    _playing = false;
    unawaited(_loadLyrics(song));
  }

  Future<void> _persistSession({bool throttled = false}) async {
    if (throttled) {
      final last = _lastSessionSaveAt;
      if (last != null && DateTime.now().difference(last) < const Duration(seconds: 5)) {
        return;
      }
    }
    _lastSessionSaveAt = DateTime.now();
    try {
      await history.saveSession(
        MusicPlaybackSession(
          current: _current,
          queue: _queue,
          queueIndex: _queueIndex,
          positionMs: _positionMs,
          durationMs: durationMs,
        ),
      );
    } catch (_) {}
  }

  Future<void> _cacheFinishedStream() async {
    final song = _current;
    final url = _streamUrl;
    if (song == null || url == null) return;
    try {
      await cache.download(song: song, quality: '128k', url: url);
    } catch (_) {}
  }

  Future<void> _loadLyrics(MusicSong song) async {
    final lines = await lyricService.fetchLyrics(song);
    if (_current?.key != song.key) return;
    _lyrics = lines;
    notifyListeners();
  }

  void attachHandler(BuiltinAudioHandler handler) {
    _handler = handler;
    _syncHandler();
  }

  void _syncHandler() {
    _handler?.syncFromPlayer(this);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _stateSub?.cancel();
    _durationSub?.cancel();
    _eventSub?.cancel();
    _player?.dispose();
    super.dispose();
  }
}

class BuiltinAudioHandler extends BaseAudioHandler with SeekHandler {
  BuiltinAudioHandler(this.player) {
    player.attachHandler(this);
  }

  final BuiltinMusicPlayer player;

  void syncFromPlayer(BuiltinMusicPlayer source) {
    final song = source.current;
    if (song != null) {
      mediaItem.add(
        MediaItem(
          id: song.key,
          title: song.name,
          artist: song.singer,
          album: song.album,
          duration: Duration(milliseconds: source.durationMs),
          artUri: song.coverUrl.startsWith('http') ? Uri.tryParse(song.coverUrl) : null,
        ),
      );
    }
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (source.isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: source.resolving
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
        playing: source.isPlaying,
        updatePosition: Duration(milliseconds: source.positionMs),
      ),
    );
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() => player.playNext();

  @override
  Future<void> skipToPrevious() => player.playPrevious();
}

Future<void> initBuiltinAudioService() async {
  if (kIsWeb) return;
  try {
    await AudioService.init(
      builder: () => BuiltinAudioHandler(BuiltinMusicPlayer.instance),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.daiz.daiz_launcher.audio',
        androidNotificationChannelName: '内置音乐播放',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
      ),
    );
  } catch (_) {
    // Widget tests and platforms without the service still use the local player.
  }
}
