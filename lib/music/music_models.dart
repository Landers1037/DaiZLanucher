class MusicSong {
  const MusicSong({
    required this.source,
    required this.id,
    required this.name,
    required this.singer,
    this.album = '',
    this.albumId = '',
    this.coverUrl = '',
    this.durationMs = 0,
    this.songmid = '',
    this.songId = '',
    this.strMediaMid = '',
    this.hash = '',
  });

  final String source;
  final String id;
  final String name;
  final String singer;
  final String album;
  final String albumId;
  final String coverUrl;
  final int durationMs;
  final String songmid;
  final String songId;
  final String strMediaMid;
  final String hash;

  String get key => '$source:$id';

  String get sourceLabel {
    switch (source) {
      case 'wy':
        return '网易云';
      case 'tx':
        return 'QQ音乐';
      case 'kw':
        return '酷我';
      default:
        return source;
    }
  }

  Map<String, Object?> toMusicInfo() => {
        'source': source,
        'name': name,
        'singer': singer,
        'songmid': songmid.isNotEmpty ? songmid : id,
        'songId': songId,
        'strMediaMid': strMediaMid,
        'hash': hash,
        'albumName': album,
        'albumId': albumId,
        'interval': durationMs > 0 ? (durationMs / 1000).round() : '',
        'img': coverUrl,
      };

  Map<String, Object?> toJson() => {
        'source': source,
        'id': id,
        'name': name,
        'singer': singer,
        'album': album,
        'albumId': albumId,
        'coverUrl': coverUrl,
        'durationMs': durationMs,
        'songmid': songmid,
        'songId': songId,
        'strMediaMid': strMediaMid,
        'hash': hash,
      };

  static MusicSong? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final source = (raw['source'] as String?)?.trim() ?? '';
    final id = (raw['id'] as String?)?.trim() ?? '';
    if (source.isEmpty || id.isEmpty) return null;
    return MusicSong(
      source: source,
      id: id,
      name: (raw['name'] as String?)?.trim() ?? '',
      singer: (raw['singer'] as String?)?.trim() ?? '',
      album: (raw['album'] as String?)?.trim() ?? '',
      albumId: (raw['albumId'] as String?)?.trim() ?? '',
      coverUrl: (raw['coverUrl'] as String?)?.trim() ?? '',
      durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
      songmid: (raw['songmid'] as String?)?.trim() ?? '',
      songId: (raw['songId'] as String?)?.trim() ?? '',
      strMediaMid: (raw['strMediaMid'] as String?)?.trim() ?? '',
      hash: (raw['hash'] as String?)?.trim() ?? '',
    );
  }

  MusicSong copyWith({
    String? coverUrl,
    int? durationMs,
  }) {
    return MusicSong(
      source: source,
      id: id,
      name: name,
      singer: singer,
      album: album,
      albumId: albumId,
      coverUrl: coverUrl ?? this.coverUrl,
      durationMs: durationMs ?? this.durationMs,
      songmid: songmid,
      songId: songId,
      strMediaMid: strMediaMid,
      hash: hash,
    );
  }
}

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.name,
    required this.songs,
    this.builtin = false,
  });

  static const likedId = 'liked';
  static const likedName = '喜欢';

  final String id;
  final String name;
  final List<MusicSong> songs;
  final bool builtin;

  bool contains(MusicSong song) => songs.any((item) => item.key == song.key);

  MusicPlaylist copyWith({
    String? name,
    List<MusicSong>? songs,
  }) {
    return MusicPlaylist(
      id: id,
      name: name ?? this.name,
      songs: songs ?? this.songs,
      builtin: builtin,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'builtin': builtin,
        'songs': songs.map((song) => song.toJson()).toList(),
      };

  static MusicPlaylist? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim() ?? '';
    final name = (raw['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    final songs = <MusicSong>[];
    final rawSongs = raw['songs'];
    if (rawSongs is List) {
      for (final item in rawSongs) {
        final song = MusicSong.fromJson(item);
        if (song != null) songs.add(song);
      }
    }
    return MusicPlaylist(
      id: id,
      name: name,
      songs: List<MusicSong>.unmodifiable(songs),
      builtin: raw['builtin'] == true || id == likedId,
    );
  }
}

class LyricLine {
  const LyricLine({required this.timeMs, required this.text});

  final int timeMs;
  final String text;
}

class BuiltinPlaybackSnapshot {
  const BuiltinPlaybackSnapshot({
    this.song,
    this.isPlaying = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.lyricHint = '',
    this.resolving = false,
    this.error = '',
  });

  final MusicSong? song;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final String lyricHint;
  final bool resolving;
  final String error;

  bool get hasSong => song != null;
}
