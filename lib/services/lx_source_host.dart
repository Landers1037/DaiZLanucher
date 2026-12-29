import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_js/flutter_js.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:daiz_launcher/music/lx_crypto.dart';
import 'package:daiz_launcher/music/music_models.dart';
import 'package:daiz_launcher/state/launcher_settings.dart';

class LxSourceHost {
  LxSourceHost({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  JavascriptRuntime? _runtime;
  String? _loadedProxyKey;
  String? _scriptCachePath;
  bool _inited = false;
  int _runtimeGeneration = 0;
  final Set<int> _abortedHttpIds = <int>{};
  String lastError = '';
  bool usedCachedScript = false;

  bool get isReady => _runtime != null && _inited;

  Future<void> ensureReady(LxDownloadProxy proxy, {bool forceReload = false}) async {
    if (!forceReload && isReady && _loadedProxyKey == proxy.key) return;
    lastError = '';
    usedCachedScript = false;
    final script = await _loadScript(proxy);
    await _bootRuntime(script);
    _loadedProxyKey = proxy.key;
  }

  Future<String> resolveMusicUrl(
    MusicSong song, {
    String quality = '128k',
  }) async {
    final runtime = _runtime;
    if (runtime == null || !_inited) {
      throw Exception(lastError.isNotEmpty ? lastError : '音源尚未就绪');
    }
    final qualities = <String>[quality];
    Object? lastFailure;
    for (final item in qualities.toSet()) {
      try {
        final payload = jsonEncode({
          'source': song.source,
          'action': 'musicUrl',
          'info': {
            'type': item,
            'musicInfo': song.toMusicInfo(),
          },
        });
        final result = runtime.evaluate('globalThis.__lxDispatch($payload)');
        runtime.executePendingJob();
        final resolved = await runtime.handlePromise(
          result,
          timeout: const Duration(seconds: 30),
        );
        final url = _unwrapJsString(resolved.stringResult);
        if (url.startsWith('http') && url.length <= 2048) {
          return url;
        }
        lastFailure = url.isEmpty ? '未返回播放链接' : url;
      } catch (e) {
        lastFailure = _unwrapJsError(e);
      }
    }
    throw Exception('无法解析播放链接：${lastFailure ?? '未知错误'}');
  }

  Future<String> _loadScript(LxDownloadProxy proxy) async {
    try {
      final response = await _client
          .get(Uri.parse(proxy.latestJsUrl))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          response.body.contains('musicUrl')) {
        await _writeCachedScript(response.body);
        return response.body;
      }
      lastError = '下载音源失败 (${response.statusCode})，可尝试切换代理';
    } catch (e) {
      lastError = '下载音源失败，可尝试切换代理：$e';
    }
    final cached = await _readCachedScript();
    if (cached != null && cached.contains('musicUrl')) {
      usedCachedScript = true;
      return cached;
    }
    throw Exception(lastError.isNotEmpty ? lastError : '无法下载音源脚本');
  }

  Future<void> _bootRuntime(String script) async {
    _runtime?.dispose();
    _inited = false;
    _runtimeGeneration += 1;
    _abortedHttpIds.clear();
    final runtime = getJavascriptRuntime(xhr: false);
    _runtime = runtime;
    runtime.onMessage('lx_http', (args) {
      final map = _asMap(args);
      unawaited(_performHttp(runtime, map));
      return true;
    });
    runtime.onMessage('lx_http_abort', (args) {
      final map = _asMap(args);
      final id = (map['id'] as num?)?.toInt();
      if (id != null) _abortedHttpIds.add(id);
      return true;
    });
    runtime.onMessage('lx_md5', (args) {
      final text = args is List && args.isNotEmpty ? '${args.first}' : '$args';
      return LxCrypto.md5Hex(text);
    });
    runtime.onMessage('lx_aes', (args) {
      final map = _asMap(args);
      final encrypted = LxCrypto.aesEncrypt(
        data: map['data'] ?? '',
        mode: '${map['mode'] ?? 'aes-128-ecb'}',
        key: map['key'] ?? '',
        iv: map['iv'],
      );
      return encrypted.toList();
    });
    runtime.onMessage('lx_buf_from', (args) {
      final map = _asMap(args);
      return LxCrypto.bufferFrom(map['value'], map['encoding']?.toString());
    });
    runtime.onMessage('lx_buf_to_string', (args) {
      final map = _asMap(args);
      return LxCrypto.bufToString(map['value'], '${map['format'] ?? 'utf8'}');
    });
    runtime.onMessage('lx_inited', (args) {
      _inited = true;
      return true;
    });

    final prelude = '''
${_timerPolyfill()}
${_urlPolyfill()}
${_lxPrelude()}
''';
    final preludeResult = runtime.evaluate(prelude);
    if (preludeResult.isError) {
      throw Exception('音源宿主初始化失败：${preludeResult.stringResult}');
    }
    final scriptResult = runtime.evaluate(script, sourceUrl: 'latest.js');
    runtime.executePendingJob();
    if (scriptResult.isError) {
      throw Exception('音源脚本执行失败：${scriptResult.stringResult}');
    }
    if (!_inited) {
      // Some runtimes deliver send() asynchronously; give the script a brief chance.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      runtime.executePendingJob();
    }
    if (!_inited) {
      throw Exception('音源脚本未完成初始化');
    }
  }

  String _unwrapJsString(String raw) {
    final text = raw.trim();
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is String) return decoded.trim();
      } catch (_) {}
    }
    return text;
  }

  String _unwrapJsError(Object error) {
    final text = error.toString().trim();
    final unwrapped = _unwrapJsString(text);
    if (unwrapped.isNotEmpty && unwrapped != '{}' && unwrapped != 'null') {
      return unwrapped.replaceFirst(RegExp(r'^Error:\s*'), '');
    }
    return text.replaceFirst(RegExp(r'^Exception:\s*'), '');
  }

  Map<String, dynamic> _asMap(dynamic args) {
    if (args is Map) return Map<String, dynamic>.from(args);
    if (args is List && args.isNotEmpty) {
      final first = args.first;
      if (first is Map) return Map<String, dynamic>.from(first);
      if (first is String) {
        final decoded = jsonDecode(first);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
    }
    if (args is String) {
      final decoded = jsonDecode(args);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return <String, dynamic>{};
  }

  Future<File> _cacheFile() async {
    if (_scriptCachePath != null) return File(_scriptCachePath!);
    final dir = await getApplicationDocumentsDirectory();
    _scriptCachePath =
        '${dir.path}${Platform.pathSeparator}lx_allinone_latest.js';
    return File(_scriptCachePath!);
  }

  Future<void> _writeCachedScript(String script) async {
    try {
      final file = await _cacheFile();
      await file.writeAsString(script);
    } catch (_) {}
  }

  Future<String?> _readCachedScript() async {
    try {
      final file = await _cacheFile();
      if (await file.exists()) return await file.readAsString();
    } catch (_) {}
    return null;
  }

  Future<void> _performHttp(JavascriptRuntime runtime, Map<String, dynamic> payload) async {
    final generation = _runtimeGeneration;
    final id = (payload['id'] as num?)?.toInt();
    if (id == null) return;
    try {
      final url = '${payload['url'] ?? ''}';
      final options = payload['options'] is Map
          ? Map<String, dynamic>.from(payload['options'] as Map)
          : <String, dynamic>{};
      final method = '${options['method'] ?? 'GET'}'.toUpperCase();
      final rawTimeout = (options['timeout'] as num?)?.toInt() ?? 20000;
      final timeoutMs = rawTimeout < 50 ? 50 : (rawTimeout > 60000 ? 60000 : rawTimeout);
      final headers = <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        'Accept': '*/*',
      };
      final rawHeaders = options['headers'];
      if (rawHeaders is Map) {
        rawHeaders.forEach((key, value) {
          if (key != null && value != null) headers['$key'] = '$value';
        });
      }
      final probeHead = method == 'HEAD';
      final requestMethod = probeHead ? 'GET' : method;
      if (probeHead &&
          !headers.keys.any((key) => key.toLowerCase() == 'range')) {
        headers['Range'] = 'bytes=0-0';
      }
      var body = options['body'];
      if (body != null && body is! String) {
        body = jsonEncode(body);
      }
      if ((body == null || '$body'.isEmpty) && options['form'] is Map) {
        final form = Map<String, dynamic>.from(options['form'] as Map);
        body = form.entries
            .map((entry) =>
                '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent('${entry.value}')}')
            .join('&');
        headers.putIfAbsent('Content-Type', () => 'application/x-www-form-urlencoded');
      }
      final request = http.Request(requestMethod, Uri.parse(url))
        ..followRedirects = false
        ..headers.addAll(headers);
      if (body is String &&
          body.isNotEmpty &&
          requestMethod != 'GET' &&
          requestMethod != 'HEAD') {
        request.body = body;
      }
      final streamed = await _client.send(request).timeout(Duration(milliseconds: timeoutMs));
      final bytes = await _readBodyBytes(streamed, probeHead: probeHead)
          .timeout(Duration(milliseconds: timeoutMs));
      if (generation != _runtimeGeneration || _abortedHttpIds.remove(id)) return;
      final contentType = streamed.headers['content-type'] ?? '';
      final audioLike = _looksLikeAudio(contentType, url);
      final text = audioLike ? '' : utf8.decode(bytes, allowMalformed: true);
      Object? parsed = text;
      if (!audioLike) {
        try {
          parsed = jsonDecode(text);
        } catch (_) {}
      }
      final responseHeaders = Map<String, String>.from(streamed.headers);
      var statusCode = streamed.statusCode;
      var responseBytes = bytes.length;
      if (probeHead) {
        final total = _totalBytesFromHeaders(responseHeaders, statusCode);
        if (total > 0) {
          responseHeaders['content-length'] = '$total';
        }
        if (statusCode == 206) statusCode = 200;
        responseBytes = 0;
        parsed = '';
      }
      _completeHttp(runtime, id, null, {
        'statusCode': statusCode,
        'statusMessage': streamed.reasonPhrase ?? '',
        'headers': responseHeaders,
        'body': probeHead ? '' : parsed,
        'raw': probeHead ? '' : text,
        'bytes': responseBytes,
        'url': streamed.request?.url.toString() ?? url,
      });
    } catch (e) {
      if (generation != _runtimeGeneration || _abortedHttpIds.remove(id)) return;
      _completeHttp(runtime, id, _httpErrorMessage(e), null);
    }
  }

  Future<List<int>> _readBodyBytes(
    http.StreamedResponse streamed, {
    required bool probeHead,
  }) async {
    final limit = probeHead ? 64 : 256 * 1024;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in streamed.stream) {
      final remain = limit - builder.length;
      if (remain <= 0) break;
      if (chunk.length <= remain) {
        builder.add(chunk);
      } else {
        builder.add(chunk.sublist(0, remain));
        break;
      }
    }
    return builder.takeBytes();
  }

  bool _looksLikeAudio(String contentType, String url) {
    final ct = contentType.toLowerCase();
    if (ct.startsWith('audio/') ||
        ct.contains('octet-stream') ||
        ct.contains('ogg') ||
        ct.contains('flac')) {
      return true;
    }
    final lower = url.toLowerCase();
    return lower.contains('.mp3') ||
        lower.contains('.flac') ||
        lower.contains('.m4a') ||
        lower.contains('.aac') ||
        lower.contains('.ogg');
  }

  int _totalBytesFromHeaders(Map<String, String> headers, int statusCode) {
    final range = headers['content-range'] ?? '';
    final match = RegExp(r'bytes\s+[^/]+/(\d+)', caseSensitive: false).firstMatch(range);
    if (match != null) return int.tryParse(match.group(1) ?? '') ?? 0;
    if (statusCode == 200 || statusCode == 206) {
      return int.tryParse(headers['content-length'] ?? '') ?? 0;
    }
    return 0;
  }

  String _httpErrorMessage(Object error) {
    final text = error.toString();
    if (error is HandshakeException ||
        error is TlsException ||
        text.contains('HandshakeException') ||
        text.contains('CERTIFICATE') ||
        text.contains('Handshake')) {
      return 'HTTPS 握手失败';
    }
    if (error is TimeoutException || text.contains('TimeoutException')) {
      return 'timeout';
    }
    if (error is SocketException || text.contains('SocketException')) {
      return 'network';
    }
    return text;
  }

  void _completeHttp(
    JavascriptRuntime runtime,
    int id,
    String? error,
    Map<String, Object?>? resp,
  ) {
    if (!identical(runtime, _runtime)) return;
    try {
      runtime.evaluate(
        'globalThis.__lxHttpDone(${jsonEncode({
              'id': id,
              'error': error,
              'resp': resp,
            })})',
      );
      runtime.executePendingJob();
    } catch (_) {}
  }

  String _timerPolyfill() => r'''
(function () {
  var nativeSetTimeout = setTimeout;
  globalThis.setTimeout = function (fn, timeout) {
    nativeSetTimeout(fn, timeout);
    return '' + __NATIVE_FLUTTER_JS__setTimeoutCount;
  };
  globalThis.clearTimeout = function (id) {
    if (id == null || id === '') return;
    try {
      __NATIVE_FLUTTER_JS__setTimeoutCallbacks['' + id] = function () {};
    } catch (e) {}
  };
  globalThis.setInterval = function (fn, timeout) {
    var handle = { cancelled: false };
    function loop() {
      if (handle.cancelled) return;
      try { fn(); } catch (e) {}
      if (!handle.cancelled) setTimeout(loop, timeout);
    }
    setTimeout(loop, timeout);
    return handle;
  };
  globalThis.clearInterval = function (handle) {
    if (handle) handle.cancelled = true;
  };
})();
''';

  String _lxPrelude() => r'''
(function () {
  function toArray(value) {
    if (value == null) return [];
    if (Array.isArray(value)) return value;
    if (typeof value === 'string') {
      try { return JSON.parse(value); } catch (e) { return []; }
    }
    return [];
  }
  var requestHandler = null;
  var httpSeq = 0;
  var httpCallbacks = {};
  globalThis.__lxHttpDone = function (payload) {
    var data = payload;
    if (typeof payload === 'string') {
      try { data = JSON.parse(payload); } catch (e) { return; }
    }
    if (!data) return;
    var cb = httpCallbacks[data.id];
    delete httpCallbacks[data.id];
    if (!cb) return;
    if (data.error) {
      cb(new Error(String(data.error)), null, null);
      return;
    }
    var resp = data.resp || {};
    cb(null, resp, resp.body);
  };
  globalThis.lx = {
    EVENT_NAMES: { request: 'request', inited: 'inited', updateAlert: 'updateAlert' },
    version: '2.0.0',
    env: 'mobile',
    currentScriptInfo: {
      name: '仓库音源整合',
      description: '',
      version: '',
      author: 'pdone',
      homepage: 'https://github.com/pdone/lx-music-source',
      rawScript: ''
    },
    request: function (url, options, callback) {
      options = options || {};
      var id = ++httpSeq;
      var finished = false;
      httpCallbacks[id] = function (err, resp, body) {
        if (finished) return;
        finished = true;
        callback(err, resp, body);
      };
      sendMessage('lx_http', JSON.stringify({ id: id, url: url, options: options }));
      return function () {
        if (finished) return;
        finished = true;
        delete httpCallbacks[id];
        sendMessage('lx_http_abort', JSON.stringify({ id: id }));
        callback(new Error('请求已取消'), null, null);
      };
    },
    send: function (eventName, data) {
      if (eventName === 'inited') {
        sendMessage('lx_inited', JSON.stringify(data || {}));
      }
      return Promise.resolve();
    },
    on: function (eventName, handler) {
      if (eventName !== 'request') {
        return Promise.reject(new Error('The event is not supported: ' + eventName));
      }
      requestHandler = handler;
      return Promise.resolve();
    },
    utils: {
      crypto: {
        md5: function (str) { return sendMessage('lx_md5', JSON.stringify(String(str || ''))); },
        aesEncrypt: function (data, mode, key, iv) {
          return toArray(sendMessage('lx_aes', JSON.stringify({ data: data, mode: mode, key: key, iv: iv })));
        },
        randomBytes: function (size) {
          var out = [];
          for (var i = 0; i < size; i++) out.push(Math.floor(Math.random() * 256));
          return out;
        },
        rsaEncrypt: function () { throw new Error('rsaEncrypt unavailable'); }
      },
      buffer: {
        from: function (value, encoding) {
          return toArray(sendMessage('lx_buf_from', JSON.stringify({ value: value, encoding: encoding || 'utf8' })));
        },
        bufToString: function (buf, format) {
          return sendMessage('lx_buf_to_string', JSON.stringify({ value: buf, format: format || 'utf8' }));
        }
      }
    }
  };
  globalThis.__lxDispatch = function (payload) {
    if (!requestHandler) return Promise.reject(new Error('音源未注册 request 处理函数'));
    return Promise.resolve(requestHandler.call(globalThis.lx, payload)).then(function (url) {
      if (typeof url !== 'string') throw new Error('音源未返回播放链接');
      return url;
    }).catch(function (err) {
      var message = (err && err.message) ? String(err.message) : String(err || '解析失败');
      throw new Error(message);
    });
  };
})();
''';

  String _urlPolyfill() => r'''
if (typeof URL === 'undefined') {
  globalThis.URL = function (url, base) {
    var href = String(url || '');
    if (base && href.indexOf('http') !== 0) {
      var b = String(base);
      if (href.indexOf('//') === 0) href = b.split(':')[0] + ':' + href;
      else if (href.charAt(0) === '/') {
        var m = b.match(/^(https?:\/\/[^\/]+)/);
        href = (m ? m[1] : '') + href;
      } else {
        href = b.replace(/\/[^\/]*$/, '/') + href;
      }
    }
    this.href = href;
    var matched = href.match(/^(https?:)\/\/([^\/]+)(\/[^?#]*)?(\?[^#]*)?/);
    this.protocol = matched ? matched[1] : '';
    this.host = matched ? matched[2] : '';
    this.hostname = this.host;
    this.pathname = matched && matched[3] ? matched[3] : '/';
    this.search = matched && matched[4] ? matched[4] : '';
    this.origin = this.protocol && this.host ? (this.protocol + '//' + this.host) : '';
  };
}
''';
}
