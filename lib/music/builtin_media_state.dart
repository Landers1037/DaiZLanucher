import 'dart:typed_data';

import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/services/native_bridge.dart';

MediaPlaybackState mediaStateFromBuiltinSnapshot(
  BuiltinPlaybackSnapshot snapshot, {
  Uint8List? artworkBytes,
}) {
  final song = snapshot.song;
  return MediaPlaybackState(
    hasPermission: true,
    connected: true,
    hasActiveMedia: song != null,
    isKuwo: false,
    packageName: 'internal.builtin_music',
    appName: '内置音乐',
    title: song?.name ?? '',
    artist: song?.singer ?? '',
    album: song?.album ?? '',
    lyricHint: snapshot.lyricHint,
    isPlaying: snapshot.isPlaying,
    durationMs: snapshot.durationMs,
    positionMs: snapshot.positionMs,
    artworkBytes: artworkBytes,
  );
}
