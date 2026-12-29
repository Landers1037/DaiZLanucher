import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:daiz_launcher/music/music_models.dart';

class MusicPlaybackSession {
  const MusicPlaybackSession({
    this.current,
    this.queue = const [],
    this.queueIndex = -1,
    this.positionMs = 0,
    this.durationMs = 0,
  });

  final MusicSong? current;
  final List<MusicSong> queue;
  final int queueIndex;
  final int positionMs;
  final int durationMs;

  Map<String, Object?> toJson() => {
        'current': current?.toJson(),
        'queue': queue.map((song) => song.toJson()).toList(),
        'queueIndex': queueIndex,
        'positionMs': positionMs,
        'durationMs': durationMs,
      };

  static MusicPlaybackSession fromJson(Object? raw) {
    if (raw is! Map) return const MusicPlaybackSession();
    final queue = <MusicSong>[];
    final rawQueue = raw['queue'];
    if (rawQueue is List) {
      for (final item in rawQueue) {
        final song = MusicSong.fromJson(item);
        if (song != null) queue.add(song);
      }
    }
    return MusicPlaybackSession(
      current: MusicSong.fromJson(raw['current']),
      queue: List<MusicSong>.unmodifiable(queue),
      queueIndex: (raw['queueIndex'] as num?)?.toInt() ?? -1,
      positionMs: (raw['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class MusicHistoryStore extends ChangeNotifier {
  MusicHistoryStore({
    File? recentFile,
    File? sessionFile,
    this.maxRecent = 100,
  })  : _recentFile = recentFile,
        _sessionFile = sessionFile;

  File? _recentFile;
  File? _sessionFile;
  final int maxRecent;
  List<MusicSong> _recent = const [];
  MusicPlaybackSession _session = const MusicPlaybackSession();

  List<MusicSong> get recent => _recent;
  MusicPlaybackSession get session => _session;

  Future<File> _recentStorage() async {
    if (_recentFile != null) return _recentFile!;
    final dir = await getApplicationDocumentsDirectory();
    _recentFile = File('${dir.path}${Platform.pathSeparator}builtin_music_recent.json');
    return _recentFile!;
  }

  Future<File> _sessionStorage() async {
    if (_sessionFile != null) return _sessionFile!;
    final dir = await getApplicationDocumentsDirectory();
    _sessionFile = File('${dir.path}${Platform.pathSeparator}builtin_music_session.json');
    return _sessionFile!;
  }

  Future<void> load() async {
    try {
      final file = await _recentStorage();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        final songs = <MusicSong>[];
        if (decoded is List) {
          for (final item in decoded) {
            final song = MusicSong.fromJson(item);
            if (song != null) songs.add(song);
          }
        }
        _recent = List<MusicSong>.unmodifiable(songs);
      }
    } catch (_) {
      _recent = const [];
    }
    try {
      final file = await _sessionStorage();
      if (await file.exists()) {
        _session = MusicPlaybackSession.fromJson(jsonDecode(await file.readAsString()));
      }
    } catch (_) {
      _session = const MusicPlaybackSession();
    }
    notifyListeners();
  }

  Future<void> addRecent(MusicSong song) async {
    _recent = List<MusicSong>.unmodifiable([
      song,
      ..._recent.where((item) => item.key != song.key),
    ].take(maxRecent));
    await _persistRecent();
    notifyListeners();
  }

  Future<void> saveSession(MusicPlaybackSession session) async {
    _session = session;
    await _persistSession();
  }

  Future<void> _persistRecent() async {
    final file = await _recentStorage();
    await file.writeAsString(jsonEncode(_recent.map((song) => song.toJson()).toList()));
  }

  Future<void> _persistSession() async {
    final file = await _sessionStorage();
    await file.writeAsString(jsonEncode(_session.toJson()));
  }
}
