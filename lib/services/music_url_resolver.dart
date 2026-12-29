import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:daiz_launcher/music/lx_crypto.dart';
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/services/lx_source_host.dart';
import 'package:daiz_launcher/services/music_search_service.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class MusicUrlResolver {
  MusicUrlResolver({
    http.Client? client,
    LxSourceHost? sourceHost,
    MusicSearchService? searchService,
  })  : _client = client ?? http.Client(),
        sourceHost = sourceHost ?? LxSourceHost(),
        _searchService = searchService ?? MusicSearchService();

  final http.Client _client;
  final LxSourceHost sourceHost;
  final MusicSearchService _searchService;

  static const _ua =
      'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36';

  Future<void> ensureReady(LxDownloadProxy proxy, {bool forceReload = false}) {
    return sourceHost.ensureReady(proxy, forceReload: forceReload);
  }

  Future<String> resolve(
    MusicSong song, {
    String quality = '128k',
    LxDownloadProxy? proxy,
    bool allowCrossSource = true,
  }) async {
    return _resolve(
      song,
      quality: quality,
      proxy: proxy,
      allowCrossSource: allowCrossSource,
    ).timeout(
      const Duration(seconds: 25),
      onTimeout: () => throw Exception('解析播放链接超时，请稍后重试'),
    );
  }

  Future<String> _resolve(
    MusicSong song, {
    required String quality,
    LxDownloadProxy? proxy,
    required bool allowCrossSource,
  }) async {
    final errors = <String>[];
    final direct = await _resolveDirect(song, quality);
    if (direct != null) return direct;
    errors.add('当前平台没有可用播放链接');

    if (proxy != null) {
      try {
        await sourceHost.ensureReady(proxy);
        final url = await sourceHost.resolveMusicUrl(song, quality: quality);
        if (await isPlayable(url, song)) return url;
        errors.add('音源脚本返回的链接不可用');
      } catch (e) {
        errors.add(_cleanError(e));
      }
    }

    if (allowCrossSource) {
      final crossed = await _resolveCrossSource(song, quality);
      if (crossed != null) return crossed;
    }

    throw Exception(
      errors.where((item) => item.isNotEmpty).take(2).join('；').ifEmpty('无法解析播放链接'),
    );
  }

  Future<bool> isPlayable(String url, MusicSong song) async {
    if (!url.startsWith('http')) return false;
    try {
      final request = http.Request('GET', Uri.parse(url))
        ..followRedirects = true
        ..headers.addAll({
          'User-Agent': _ua,
          'Range': 'bytes=0-2047',
          'Accept': '*/*',
        });
      final streamed = await _client.send(request).timeout(const Duration(seconds: 8));
      final status = streamed.statusCode;
      if (status != 200 && status != 206) {
        await _drainQuietly(streamed);
        return false;
      }
      final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html') || contentType.contains('application/json')) {
        await _drainQuietly(streamed);
        return false;
      }
      await streamed.stream.take(2048).drain<void>().timeout(const Duration(seconds: 6));
      final total = _totalBytes(streamed.headers, status);
      if (isLikelyStub(totalBytes: total, durationMs: song.durationMs)) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _resolveDirect(MusicSong song, String quality) async {
    final candidates = <Future<String?> Function()>[];
    switch (song.source) {
      case 'kw':
        candidates.addAll([
          () => _kuwoWapi(song),
          () => _kuwoConvertUrl3(song),
          () => _xinghai(song, quality),
          () => _kuwoOiapi(song, quality),
        ]);
        break;
      case 'wy':
        candidates.addAll([
          () => _neteaseEapi(song, quality),
          () => _meting('netease', song.id),
          () => _xinghai(song, quality),
        ]);
        break;
      case 'tx':
        candidates.addAll([
          () => _qqVkeys(song, quality),
          () => _meting('tencent', song.songmid.isNotEmpty ? song.songmid : song.id),
        ]);
        break;
    }
    final resolved = await Future.wait(candidates.map((candidate) async {
      try {
        final url = await candidate();
        if (url != null && await isPlayable(url, song)) return url;
      } catch (_) {}
      return null;
    }));
    for (final url in resolved) {
      if (url != null) return url;
    }
    return null;
  }

  Future<String?> _resolveCrossSource(MusicSong song, String quality) async {
    final keyword = '${song.name} ${song.singer}'.trim();
    if (keyword.isEmpty) return null;
    try {
      final results = await _searchService.search(keyword);
      final matches = results
          .where((candidate) =>
              candidate.key != song.key && _looksLikeSameSong(song, candidate))
          .take(3)
          .toList();
      final resolved = await Future.wait(matches.map((candidate) {
        return _resolveDirect(candidate, quality);
      }));
      for (final url in resolved) {
        if (url != null) return url;
      }
    } catch (_) {}
    return null;
  }

  bool _looksLikeSameSong(MusicSong want, MusicSong got) {
    final wantName = _normalize(want.name);
    final gotName = _normalize(got.name);
    if (wantName.isEmpty || gotName.isEmpty) return false;
    if (!(wantName.contains(gotName) || gotName.contains(wantName))) return false;
    final wantSinger = _normalize(want.singer);
    final gotSinger = _normalize(got.singer);
    if (wantSinger.isEmpty || gotSinger.isEmpty) return true;
    return wantSinger.contains(gotSinger) || gotSinger.contains(wantSinger);
  }

  String _normalize(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[\s\p{P}]+', unicode: true), '');
  }

  Future<String?> _kuwoWapi(MusicSong song) async {
    final mid = song.songmid.isNotEmpty ? song.songmid : song.id;
    final body = await _getText(
      Uri.parse(
        'https://wapi.kuwo.cn/api/v1/www/music/playUrl?mid=$mid&type=music&httpsStatus=1&plat=web_www&from=',
      ),
    );
    final decoded = jsonDecode(body);
    final url = decoded is Map ? ((decoded['data'] as Map?)?['url'] ?? decoded['url']) : null;
    return _asHttpUrl(url);
  }

  Future<String?> _kuwoConvertUrl3(MusicSong song) async {
    final rid = (song.songmid.isNotEmpty ? song.songmid : song.id).replaceFirst('MUSIC_', '');
    final body = await _getText(
      Uri.parse('https://antiserver.kuwo.cn/anti.s?rid=$rid&type=convert_url3&format=mp3'),
    );
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return _asHttpUrl(decoded['url']);
    } catch (_) {}
    return _asHttpUrl(body.trim());
  }

  Future<String?> _kuwoOiapi(MusicSong song, String quality) async {
    final keyword = '${song.name} ${song.singer}'.trim();
    if (keyword.isEmpty) return null;
    final br = quality == '320k' ? 5 : 7;
    final body = await _getText(
      Uri.parse(
        'https://oiapi.net/api/Kuwo?msg=${Uri.encodeQueryComponent(keyword)}&n=1&br=$br',
      ),
    );
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final data = decoded['data'] is Map ? decoded['data'] as Map : decoded;
    return _asHttpUrl(data['url']);
  }

  Future<String?> _xinghai(MusicSong song, String quality) async {
    final source = song.source == 'wy' ? 'netease' : song.source;
    final mid = song.songmid.isNotEmpty ? song.songmid : song.id;
    final hosts = ['https://yy.zddyr.top/lx/api/', 'https://yy.kxwa.top/lx/api/'];
    final resolved = await Future.wait(hosts.map((host) async {
      try {
        final uri = Uri.parse(host).replace(queryParameters: {
          'source': source,
          'songmid': mid,
          'name': song.name,
          'singer': song.singer,
          'quality': quality,
        });
        final body = await _getText(uri, timeout: const Duration(seconds: 5));
        final decoded = jsonDecode(body);
        if (decoded is Map && _asInt(decoded['code']) == 200) {
          return _asHttpUrl(decoded['url'] ?? (decoded['data'] as Map?)?['url']);
        }
      } catch (_) {}
      return null;
    }));
    for (final url in resolved) {
      if (url != null) return url;
    }
    return null;
  }

  Future<String?> _neteaseEapi(MusicSong song, String quality) async {
    final level = quality == '320k' ? 'exhigh' : 'standard';
    final payload = jsonEncode({
      'ids': '[${song.id}]',
      'level': level,
      'encodeType': quality == 'flac' ? 'flac' : 'mp3',
    });
    const path = '/api/song/enhance/player/url/v1';
    final digest = LxCrypto.md5Hex('nobody${path}use${payload}md5forencrypt');
    final raw = '$path-36cd479b6b5-$payload-36cd479b6b5-$digest';
    final encrypted = LxCrypto.aesEncrypt(
      data: raw,
      mode: 'aes-128-ecb',
      key: 'e82ckenh8dichen8',
      iv: '',
    );
    final hex = encrypted.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    final response = await _client
        .post(
          Uri.parse('https://interface3.music.163.com/eapi/song/enhance/player/url/v1'),
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 NeteaseMusicDesktop/2.10.2.200154',
            'Referer': 'https://music.163.com/',
            'Cookie': 'os=pc; appver=2.10.2.200154; osver=; deviceId=pyncm!',
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: 'params=$hex',
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    final list = decoded is Map ? decoded['data'] : null;
    if (list is List && list.isNotEmpty && list.first is Map) {
      return _asHttpUrl((list.first as Map)['url']);
    }
    return null;
  }

  Future<String?> _qqVkeys(MusicSong song, String quality) async {
    final mid = song.songmid.isNotEmpty ? song.songmid : song.id;
    final level = quality == '320k' ? 8 : 6;
    final urls = [
      'https://api.vkeys.cn/v2/music/tencent/geturl?mid=${Uri.encodeQueryComponent(mid)}&quality=$level',
      'https://api.vkeys.cn/music/tencent/song/link?mid=${Uri.encodeQueryComponent(mid)}&quality=$level',
    ];
    final resolved = await Future.wait(urls.map((url) async {
      try {
        final body = await _getText(Uri.parse(url), timeout: const Duration(seconds: 6));
        final decoded = jsonDecode(body);
        if (decoded is! Map) return null;
        final data = decoded['data'];
        final found = data is Map ? data['url'] : (data is String ? data : decoded['url']);
        return _asHttpUrl(found);
      } catch (_) {
        return null;
      }
    }));
    for (final url in resolved) {
      if (url != null) return url;
    }
    return null;
  }

  Future<String?> _meting(String server, String id) async {
    if (id.isEmpty) return null;
    final uri = Uri.parse(
      'https://meting.liveling.top/api?server=$server&type=url&id=${Uri.encodeQueryComponent(id)}',
    );
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['User-Agent'] = _ua;
    final streamed = await _client.send(request).timeout(const Duration(seconds: 8));
    final location = streamed.headers['location'];
    await _drainQuietly(streamed);
    if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
      return _asHttpUrl(location);
    }
    return null;
  }

  Future<String> _getText(Uri uri, {Duration timeout = const Duration(seconds: 8)}) async {
    final response = await _client.get(
      uri,
      headers: {
        'User-Agent': _ua,
        'Accept': 'application/json,text/plain,*/*',
      },
    ).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('请求失败 (${response.statusCode})');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  String? _asHttpUrl(Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.startsWith('http') && text.length <= 2048) return text;
    return null;
  }

  int _totalBytes(Map<String, String> headers, int statusCode) {
    final range = headers['content-range'] ?? '';
    final match = RegExp(r'bytes\s+[^/]+/(\d+)', caseSensitive: false).firstMatch(range);
    if (match != null) return int.tryParse(match.group(1) ?? '') ?? 0;
    if (statusCode == 200 || statusCode == 206) {
      return int.tryParse(headers['content-length'] ?? '') ?? 0;
    }
    return 0;
  }

  bool isLikelyStub({required int totalBytes, required int durationMs}) {
    if (totalBytes <= 0) return false;
    if (totalBytes == 181521 || totalBytes == 101273) return true;
    if (durationMs > 30000 && totalBytes < 200 * 1024) return true;
    return false;
  }

  Future<void> _drainQuietly(http.StreamedResponse streamed) async {
    try {
      await streamed.stream.drain<void>().timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  String _cleanError(Object error) {
    return error.toString().replaceFirst('Exception: ', '').trim();
  }
}

int _asInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
