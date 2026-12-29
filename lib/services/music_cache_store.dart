import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:daiz_launcher/music/music_models.dart';

class MusicCacheStore {
  MusicCacheStore({
    this.maxBytes = 1024 * 1024 * 1024,
    this._rootDirectory,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const _audioExts = ['mp3', 'flac', 'm4a', 'aac', 'ogg', 'wav', 'audio'];

  final int maxBytes;
  Directory? _rootDirectory;
  final http.Client _client;
  final Map<String, Future<File>> _inflight = <String, Future<File>>{};
  String? _playingPath;

  Future<Directory> _root() async {
    if (_rootDirectory != null) return _rootDirectory!;
    final cache = await getApplicationCacheDirectory();
    final dir = Directory('${cache.path}${Platform.pathSeparator}builtin_music');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _rootDirectory = dir;
    return dir;
  }

  String cacheKey(MusicSong song, String quality) =>
      '${song.source}_${song.id}_$quality'.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  Future<File> cacheFile(MusicSong song, String quality, {String ext = 'audio'}) async {
    final root = await _root();
    final safeExt = _audioExts.contains(ext) ? ext : 'audio';
    return File('${root.path}${Platform.pathSeparator}${cacheKey(song, quality)}.$safeExt');
  }

  Future<File?> existingFile(MusicSong song, String quality) async {
    for (final ext in _audioExts) {
      final file = await cacheFile(song, quality, ext: ext);
      if (await file.exists() && await file.length() > 0) {
        await _touch(file);
        return file;
      }
    }
    return null;
  }

  void markPlaying(String? path) {
    _playingPath = path;
  }

  Future<File> download({
    required MusicSong song,
    required String quality,
    required String url,
  }) async {
    final existing = await existingFile(song, quality);
    if (existing != null) return existing;
    final key = cacheKey(song, quality);
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _downloadLocked(song: song, quality: quality, url: url);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) {
        _inflight.remove(key);
      }
    }
  }

  Future<File> _downloadLocked({
    required MusicSong song,
    required String quality,
    required String url,
  }) async {
    final existing = await existingFile(song, quality);
    if (existing != null) return existing;
    final request = http.Request('GET', Uri.parse(url));
    request.headers['User-Agent'] =
        'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36';
    request.headers['Accept'] = '*/*';
    final response = await _client.send(request).timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('音频下载失败 (${response.statusCode})');
    }
    final ext = _extensionFor(url, response.headers['content-type']);
    final target = await cacheFile(song, quality, ext: ext);
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    try {
      await response.stream.pipe(sink).timeout(const Duration(minutes: 3));
    } catch (e) {
      await sink.close();
      if (await part.exists()) await part.delete();
      rethrow;
    }
    final expected = response.contentLength ?? 0;
    final actual = await part.length();
    if (actual <= 0 || (expected > 0 && actual < expected)) {
      if (await part.exists()) await part.delete();
      throw Exception('音频下载不完整');
    }
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
    await _touch(target);
    await evictIfNeeded();
    return target;
  }

  String _extensionFor(String url, String? contentType) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in _audioExts) {
      if (ext != 'audio' && path.endsWith('.$ext')) return ext;
    }
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('flac')) return 'flac';
    if (type.contains('mpeg') || type.contains('mp3')) return 'mp3';
    if (type.contains('mp4') || type.contains('m4a') || type.contains('aac')) return 'm4a';
    if (type.contains('ogg')) return 'ogg';
    if (type.contains('wav')) return 'wav';
    return 'audio';
  }

  Future<int> currentBytes() async {
    final root = await _root();
    var total = 0;
    await for (final entity in root.list()) {
      if (entity is File && !entity.path.endsWith('.part')) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<void> evictIfNeeded() async {
    final root = await _root();
    final files = <File>[];
    await for (final entity in root.list()) {
      if (entity is File && !entity.path.endsWith('.part')) {
        files.add(entity);
      }
    }
    var total = 0;
    for (final file in files) {
      total += await file.length();
    }
    if (total <= maxBytes) return;
    files.sort((a, b) => _stamp(a).compareTo(_stamp(b)));
    for (final file in files) {
      if (total <= maxBytes) break;
      if (_playingPath != null && file.path == _playingPath) continue;
      final size = await file.length();
      await file.delete();
      total -= size;
    }
  }

  Future<void> _touch(File file) async {
    final now = DateTime.now();
    try {
      await file.setLastAccessed(now);
    } catch (_) {}
    try {
      await file.setLastModified(now);
    } catch (_) {}
  }

  DateTime _stamp(File file) {
    final stat = file.statSync();
    return stat.accessed.isAfter(stat.modified) ? stat.accessed : stat.modified;
  }
}
