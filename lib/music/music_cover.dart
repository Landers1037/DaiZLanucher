import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<Uint8List?> loadMusicCoverBytes(String url) async {
  if (!url.startsWith('http')) return null;
  try {
    final response = await http
        .get(
          Uri.parse(url),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        response.bodyBytes.isNotEmpty) {
      return response.bodyBytes;
    }
  } catch (_) {}
  return null;
}
