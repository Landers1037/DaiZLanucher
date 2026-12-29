import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/music/music_text.dart';

class MusicSearchService {
  MusicSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<MusicSong>> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return const [];
    final results = await Future.wait([
      _safeSearch(() => _searchKuwo(query)),
      _safeSearch(() => _searchQq(query)),
      _safeSearch(() => _searchNetease(query)),
    ]);
    final merged = <MusicSong>[];
    final seen = <String>{};
    for (final list in results) {
      for (final song in list) {
        if (seen.add(song.key)) merged.add(song);
      }
    }
    if (merged.isEmpty) {
      throw Exception('没有搜到相关歌曲，请换个关键词或稍后重试');
    }
    await _fillMissingNeteaseCovers(merged);
    return merged;
  }

  Future<List<MusicSong>> _safeSearch(Future<List<MusicSong>> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicSong>> _searchKuwo(String keyword) async {
    final uri = Uri.parse(
      'http://search.kuwo.cn/r.s?client=kt&all=${Uri.encodeQueryComponent(keyword)}'
      '&pn=0&rn=20&uid=794762570&ver=kwplayer_ar_9.2.2.1&vipver=1'
      '&show_copyright_off=1&newver=1&ft=music&cluster=0&strategy=2012'
      '&encoding=utf8&rformat=json&vermerge=1&mobi=1&issubtitle=1',
    );
    final body = await _getText(uri);
    final decoded = _decodeLooseJson(body);
    final list = decoded is Map ? decoded['abslist'] : null;
    if (list is! List) return const [];
    final songs = <MusicSong>[];
    for (final item in list) {
      if (item is! Map) continue;
      final rid = (item['MUSICRID'] ?? item['musicrid'] ?? '')
          .toString()
          .replaceFirst('MUSIC_', '');
      if (rid.isEmpty) continue;
      final cover = decodeMusicText(
        (item['web_albumpic_short'] ?? item['hts_MVPIC'] ?? '').toString(),
      );
      songs.add(
        MusicSong(
          source: 'kw',
          id: rid,
          songmid: rid,
          name: decodeMusicText((item['SONGNAME'] ?? item['NAME'] ?? '').toString()),
          singer: decodeMusicText((item['ARTIST'] ?? '').toString()),
          album: decodeMusicText((item['ALBUM'] ?? '').toString()),
          albumId: (item['ALBUMID'] ?? '').toString(),
          durationMs: parseDurationMs(item['DURATION']),
          coverUrl: _normalizeKuwoCover(cover, rid),
        ),
      );
    }
    return songs;
  }

  Future<List<MusicSong>> _searchQq(String keyword) async {
    final uri = Uri.parse(
      'https://c.y.qq.com/soso/fcgi-bin/client_search_cp?ct=24&qqmusic_ver=1298'
      '&new_json=1&remoteplace=txt.yqq.song&t=0&aggr=1&cr=1&catZhida=1'
      '&lossless=0&flag_qc=0&p=1&n=20&w=${Uri.encodeQueryComponent(keyword)}'
      '&g_tk=5381&loginUin=0&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8'
      '&notice=0&platform=yqq.json&needNewCode=0',
    );
    final body = await _getText(
      uri,
      headers: const {'Referer': 'https://y.qq.com'},
    );
    final decoded = jsonDecode(body);
    final list = decoded is Map
        ? (((decoded['data'] as Map?)?['song'] as Map?)?['list'])
        : null;
    if (list is! List) return const [];
    final songs = <MusicSong>[];
    for (final item in list) {
      if (item is! Map) continue;
      final mid = (item['mid'] ?? item['songmid'] ?? '').toString();
      if (mid.isEmpty) continue;
      final album = item['album'] is Map ? item['album'] as Map : const {};
      final albumMid = (album['mid'] ?? item['albummid'] ?? '').toString();
      final singers = item['singer'];
      final singerName = singers is List
          ? singers
              .whereType<Map>()
              .map((e) => decodeMusicText((e['name'] ?? '').toString()))
              .where((e) => e.isNotEmpty)
              .join('、')
          : decodeMusicText((item['singername'] ?? '').toString());
      songs.add(
        MusicSong(
          source: 'tx',
          id: mid,
          songmid: mid,
          songId: (item['id'] ?? item['songid'] ?? '').toString(),
          strMediaMid: ((item['file'] is Map)
                  ? (item['file'] as Map)['media_mid']
                  : item['strMediaMid'] ?? item['media_mid'] ?? '')
              .toString(),
          name: decodeMusicText((item['name'] ?? item['title'] ?? item['songname'] ?? '').toString()),
          singer: singerName,
          album: decodeMusicText((album['name'] ?? item['albumname'] ?? '').toString()),
          albumId: albumMid,
          durationMs: parseDurationMs(item['interval']),
          coverUrl: albumMid.isEmpty
              ? ''
              : 'https://y.gtimg.cn/music/photo_new/T002R300x300M000$albumMid.jpg',
        ),
      );
    }
    return songs;
  }

  Future<List<MusicSong>> _searchNetease(String keyword) async {
    final uri = Uri.parse(
      'https://music.163.com/api/search/get/web?s=${Uri.encodeQueryComponent(keyword)}'
      '&type=1&offset=0&total=true&limit=20',
    );
    final body = await _getText(
      uri,
      headers: const {
        'Referer': 'https://music.163.com',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      },
    );
    final decoded = jsonDecode(body);
    final list = decoded is Map ? ((decoded['result'] as Map?)?['songs']) : null;
    if (list is! List) return const [];
    final songs = <MusicSong>[];
    for (final item in list) {
      if (item is! Map) continue;
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final artists = item['artists'] ?? item['ar'];
      final singerName = artists is List
          ? artists
              .whereType<Map>()
              .map((e) => decodeMusicText((e['name'] ?? '').toString()))
              .where((e) => e.isNotEmpty)
              .join('、')
          : '';
      final album = (item['album'] is Map)
          ? item['album'] as Map
          : (item['al'] is Map ? item['al'] as Map : const {});
      songs.add(
        MusicSong(
          source: 'wy',
          id: id,
          songmid: id,
          name: decodeMusicText((item['name'] ?? '').toString()),
          singer: singerName,
          album: decodeMusicText((album['name'] ?? '').toString()),
          albumId: (album['id'] ?? '').toString(),
          durationMs: parseDurationMs(item['duration'] ?? item['dt']),
          coverUrl: (album['picUrl'] ?? album['blurPicUrl'] ?? '').toString(),
        ),
      );
    }
    return songs;
  }

  Future<void> _fillMissingNeteaseCovers(List<MusicSong> songs) async {
    final missing = songs
        .where((song) => song.source == 'wy' && song.coverUrl.isEmpty)
        .toList();
    if (missing.isEmpty) return;
    try {
      final ids = missing.map((song) => song.id).join(',');
      final body = await _getText(
        Uri.parse('https://music.163.com/api/song/detail/?ids=[$ids]'),
        headers: const {'Referer': 'https://music.163.com'},
      );
      final decoded = jsonDecode(body);
      final list = decoded is Map ? decoded['songs'] : null;
      if (list is! List) return;
      final covers = <String, String>{};
      for (final item in list) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        final album = item['album'] is Map
            ? item['album'] as Map
            : (item['al'] is Map ? item['al'] as Map : const {});
        final cover = (album['picUrl'] ?? album['blurPicUrl'] ?? '').toString();
        if (id.isNotEmpty && cover.startsWith('http')) {
          covers[id] = cover;
        }
      }
      for (var i = 0; i < songs.length; i++) {
        final song = songs[i];
        final cover = covers[song.id];
        if (song.source == 'wy' && song.coverUrl.isEmpty && cover != null) {
          songs[i] = song.copyWith(coverUrl: cover);
        }
      }
    } catch (_) {}
  }

  Future<String> _getText(Uri uri, {Map<String, String>? headers}) async {
    final mergedHeaders = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
      ...?headers,
    };
    final response = await _client
        .get(uri, headers: mergedHeaders)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('搜索请求失败 (${response.statusCode})');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Object? _decodeLooseJson(String raw) {
    final text = raw.trim();
    try {
      return jsonDecode(text);
    } catch (_) {
      final normalized = text
          .replaceAll("'", '"')
          .replaceAll('&nbsp;', ' ');
      return jsonDecode(normalized);
    }
  }

  String _normalizeKuwoCover(String cover, String rid) {
    if (cover.startsWith('http')) return cover;
    if (cover.isNotEmpty) {
      return 'https://img1.kuwo.cn/star/albumcover/$cover';
    }
    return 'http://artistpicserver.kuwo.cn/pic.web?type=rid_pic&pictype=url&size=240&rid=$rid';
  }
}
