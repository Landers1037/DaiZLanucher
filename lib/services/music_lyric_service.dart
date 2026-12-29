import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/music/music_text.dart';

class MusicLyricService {
  MusicLyricService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<LyricLineData>> fetchLyrics(MusicSong song) async {
    try {
      switch (song.source) {
        case 'kw':
          return parseLrc(await _kuwoLyric(song));
        case 'tx':
          return parseLrc(await _qqLyric(song));
        case 'wy':
          return parseLrc(await _neteaseLyric(song));
        default:
          return const [];
      }
    } catch (_) {
      return const [];
    }
  }

  Future<String> _kuwoLyric(MusicSong song) async {
    final uri = Uri.parse(
      'http://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=${song.songmid.isNotEmpty ? song.songmid : song.id}',
    );
    final body = await _getText(uri);
    final decoded = jsonDecode(body);
    final list = decoded is Map ? ((decoded['data'] as Map?)?['lrclist']) : null;
    if (list is! List || list.isEmpty) return '';
    final buffer = StringBuffer();
    for (final item in list) {
      if (item is! Map) continue;
      final time = item['time']?.toString() ?? '0';
      final text = decodeMusicText((item['lineLyric'] ?? '').toString());
      if (text.isEmpty) continue;
      buffer.writeln('[${_formatLrcTime(time)}]$text');
    }
    return buffer.toString();
  }

  Future<String> _qqLyric(MusicSong song) async {
    final uri = Uri.parse(
      'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg'
      '?songmid=${Uri.encodeQueryComponent(song.songmid.isNotEmpty ? song.songmid : song.id)}'
      '&format=json&nobase64=1&g_tk=5381',
    );
    final body = await _getText(
      uri,
      headers: const {'Referer': 'https://y.qq.com/portal/player.html'},
    );
    final jsonText = _unwrapJsonp(body);
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map) return '';
    return (decoded['lyric'] ?? '').toString();
  }

  Future<String> _neteaseLyric(MusicSong song) async {
    final uri = Uri.parse(
      'https://music.163.com/api/song/lyric?id=${song.songmid.isNotEmpty ? song.songmid : song.id}&lv=-1&kv=-1&tv=-1',
    );
    final body = await _getText(
      uri,
      headers: const {'Referer': 'https://music.163.com'},
    );
    final decoded = jsonDecode(body);
    if (decoded is! Map) return '';
    final lrc = decoded['lrc'];
    if (lrc is Map) return (lrc['lyric'] ?? '').toString();
    return '';
  }

  Future<String> _getText(Uri uri, {Map<String, String>? headers}) async {
    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('歌词请求失败');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  String _unwrapJsonp(String raw) {
    final text = raw.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) return text.substring(start, end + 1);
    return text;
  }

  String _formatLrcTime(String raw) {
    final seconds = double.tryParse(raw) ?? 0;
    final totalMs = (seconds * 1000).round();
    final min = totalMs ~/ 60000;
    final sec = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    return '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}.${ms.toString().padLeft(3, '0')}';
  }
}
