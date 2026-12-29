import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:daiz_launcher/music/music_models.dart';

class MusicPlaylistStore extends ChangeNotifier {
  MusicPlaylistStore({File? storageFile}) : _storageFile = storageFile;

  File? _storageFile;
  List<MusicPlaylist> _playlists = const [
    MusicPlaylist(
      id: MusicPlaylist.likedId,
      name: MusicPlaylist.likedName,
      songs: [],
      builtin: true,
    ),
  ];

  List<MusicPlaylist> get playlists => _playlists;
  MusicPlaylist get liked =>
      _playlists.firstWhere((item) => item.id == MusicPlaylist.likedId);
  bool get hasCustomPlaylists =>
      _playlists.any((item) => item.id != MusicPlaylist.likedId);

  Future<File> _file() async {
    if (_storageFile != null) return _storageFile!;
    final dir = await getApplicationDocumentsDirectory();
    _storageFile = File('${dir.path}${Platform.pathSeparator}builtin_music_playlists.json');
    return _storageFile!;
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) {
        _ensureLiked();
        notifyListeners();
        return;
      }
      final decoded = jsonDecode(await file.readAsString());
      final list = <MusicPlaylist>[];
      if (decoded is List) {
        for (final item in decoded) {
          final playlist = MusicPlaylist.fromJson(item);
          if (playlist != null) list.add(playlist);
        }
      }
      _playlists = list;
      _ensureLiked();
    } catch (_) {
      _ensureLiked();
    }
    notifyListeners();
  }

  Future<MusicPlaylist> createPlaylist(String name) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw Exception('歌单名称不能为空');
    }
    final playlist = MusicPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: cleaned,
      songs: const [],
    );
    _playlists = [..._playlists, playlist];
    await _persist();
    notifyListeners();
    return playlist;
  }

  Future<void> addSong(String playlistId, MusicSong song) async {
    _playlists = _playlists.map((playlist) {
      if (playlist.id != playlistId || playlist.contains(song)) return playlist;
      return playlist.copyWith(songs: [...playlist.songs, song]);
    }).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> removeSong(String playlistId, MusicSong song) async {
    _playlists = _playlists.map((playlist) {
      if (playlist.id != playlistId) return playlist;
      return playlist.copyWith(
        songs: playlist.songs.where((item) => item.key != song.key).toList(),
      );
    }).toList();
    await _persist();
    notifyListeners();
  }

  bool isLiked(MusicSong song) => liked.contains(song);

  bool isFavorite(MusicSong song) =>
      _playlists.any((playlist) => playlist.contains(song));

  Future<void> toggleLiked(MusicSong song) async {
    if (isLiked(song)) {
      await removeSong(MusicPlaylist.likedId, song);
    } else {
      await addSong(MusicPlaylist.likedId, song);
    }
  }

  void _ensureLiked() {
    if (_playlists.any((item) => item.id == MusicPlaylist.likedId)) {
      _playlists = [
        liked.copyWith(),
        ..._playlists.where((item) => item.id != MusicPlaylist.likedId),
      ];
      return;
    }
    _playlists = [
      const MusicPlaylist(
        id: MusicPlaylist.likedId,
        name: MusicPlaylist.likedName,
        songs: [],
        builtin: true,
      ),
      ..._playlists,
    ];
  }

  Future<void> _persist() async {
    final file = await _file();
    await file.writeAsString(
      jsonEncode(_playlists.map((item) => item.toJson()).toList()),
    );
  }
}
