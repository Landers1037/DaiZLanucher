import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart';

class LxCrypto {
  static String md5Hex(String input) => md5.convert(utf8.encode(input)).toString();

  static Uint8List aesEncrypt({
    required Object data,
    required String mode,
    required Object key,
    Object? iv,
  }) {
    final bytes = bytesOf(data);
    final keyBytes = bytesOf(key);
    final normalized = mode.toLowerCase();
    if (normalized.contains('ecb')) {
      final encrypter = Encrypter(AES(Key(keyBytes), mode: AESMode.ecb));
      return Uint8List.fromList(encrypter.encryptBytes(bytes).bytes);
    }
    if (normalized.contains('cbc')) {
      final ivBytes = bytesOf(iv ?? '');
      final encrypter = Encrypter(AES(Key(keyBytes), mode: AESMode.cbc));
      return Uint8List.fromList(
        encrypter.encryptBytes(bytes, iv: IV(ivBytes)).bytes,
      );
    }
    throw UnsupportedError('不支持的 AES 模式: $mode');
  }

  static Uint8List bytesOf(Object? value) {
    if (value == null) return Uint8List(0);
    if (value is Uint8List) return value;
    if (value is List) {
      return Uint8List.fromList(value.map((e) => (e as num).toInt()).toList());
    }
    if (value is String) return Uint8List.fromList(utf8.encode(value));
    if (value is Map) {
      final data = value['data'];
      if (data is List) {
        return Uint8List.fromList(data.map((e) => (e as num).toInt()).toList());
      }
      final numericKeys = value.keys
          .map((key) => int.tryParse('$key'))
          .whereType<int>()
          .toList()
        ..sort();
      if (numericKeys.isNotEmpty && numericKeys.first == 0) {
        return Uint8List.fromList(
          numericKeys.map((index) => (value['$index'] as num?)?.toInt() ?? 0).toList(),
        );
      }
    }
    return Uint8List.fromList(utf8.encode(value.toString()));
  }

  static String bufToString(Object? value, String format) {
    final bytes = bytesOf(value);
    switch (format.toLowerCase()) {
      case 'hex':
        return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      case 'base64':
        return base64Encode(bytes);
      case 'binary':
        return String.fromCharCodes(bytes);
      default:
        return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static List<int> bufferFrom(Object? value, [String? encoding]) {
    if (value is List) {
      return value.map((e) => (e as num).toInt()).toList();
    }
    final text = value?.toString() ?? '';
    switch ((encoding ?? 'utf8').toLowerCase()) {
      case 'hex':
        final cleaned = text.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
        final out = <int>[];
        for (var i = 0; i + 1 < cleaned.length; i += 2) {
          out.add(int.parse(cleaned.substring(i, i + 2), radix: 16));
        }
        return out;
      case 'base64':
        return base64Decode(text);
      case 'binary':
        return text.codeUnits;
      default:
        return utf8.encode(text);
    }
  }
}
