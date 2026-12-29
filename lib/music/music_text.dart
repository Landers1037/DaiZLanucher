String decodeMusicText(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  return raw
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .trim();
}

int parseDurationMs(Object? raw) {
  if (raw is num) {
    final value = raw.toDouble();
    if (value <= 0) return 0;
    return value > 10000 ? value.round() : (value * 1000).round();
  }
  final text = raw?.toString().trim() ?? '';
  if (text.isEmpty) return 0;
  if (text.contains(':')) {
    final parts = text.split(':');
    var seconds = 0;
    for (final part in parts) {
      seconds = seconds * 60 + (int.tryParse(part) ?? 0);
    }
    return seconds * 1000;
  }
  final value = double.tryParse(text) ?? 0;
  if (value <= 0) return 0;
  return value > 10000 ? value.round() : (value * 1000).round();
}

List<LyricLineData> parseLrc(String raw) {
  final lines = <LyricLineData>[];
  final timeExp = RegExp(r'\[(\d{1,2}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  for (final rawLine in raw.split(RegExp(r'\r\n|\n|\r'))) {
    final matches = timeExp.allMatches(rawLine).toList();
    if (matches.isEmpty) continue;
    final text = rawLine.replaceAll(timeExp, '').trim();
    if (text.isEmpty) continue;
    for (final match in matches) {
      final min = int.tryParse(match.group(1) ?? '') ?? 0;
      final sec = int.tryParse(match.group(2) ?? '') ?? 0;
      final frac = match.group(3) ?? '0';
      final ms = frac.length == 1
          ? int.parse(frac) * 100
          : frac.length == 2
              ? int.parse(frac) * 10
              : int.parse(frac.padRight(3, '0').substring(0, 3));
      lines.add(LyricLineData(timeMs: ((min * 60) + sec) * 1000 + ms, text: text));
    }
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

class LyricLineData {
  const LyricLineData({required this.timeMs, required this.text});

  final int timeMs;
  final String text;
}

int lyricIndexForPosition(List<LyricLineData> lines, int positionMs) {
  if (lines.isEmpty) return -1;
  var index = 0;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].timeMs <= positionMs) {
      index = i;
    } else {
      break;
    }
  }
  return index;
}
