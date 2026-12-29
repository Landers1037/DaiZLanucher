import 'dart:math';

enum BuiltinPlayMode {
  sequential,
  shuffle,
  repeatOne;

  BuiltinPlayMode get next {
    switch (this) {
      case BuiltinPlayMode.sequential:
        return BuiltinPlayMode.shuffle;
      case BuiltinPlayMode.shuffle:
        return BuiltinPlayMode.repeatOne;
      case BuiltinPlayMode.repeatOne:
        return BuiltinPlayMode.sequential;
    }
  }

  String get label {
    switch (this) {
      case BuiltinPlayMode.sequential:
        return '顺序播放';
      case BuiltinPlayMode.shuffle:
        return '随机播放';
      case BuiltinPlayMode.repeatOne:
        return '循环单首';
    }
  }

  static BuiltinPlayMode fromStorage(String? raw) {
    return BuiltinPlayMode.values.firstWhere(
      (item) => item.name == raw,
      orElse: () => BuiltinPlayMode.sequential,
    );
  }
}

class BuiltinShuffleCursor {
  List<int> order = const [];
  int cursor = 0;

  void rebuild({
    required int length,
    required int currentIndex,
    Random? random,
  }) {
    final rng = random ?? Random();
    if (length <= 0) {
      order = const [];
      cursor = 0;
      return;
    }
    final hasCurrent = currentIndex >= 0 && currentIndex < length;
    final rest = <int>[
      for (var i = 0; i < length; i++)
        if (!hasCurrent || i != currentIndex) i,
    ]..shuffle(rng);
    order = [
      if (hasCurrent) currentIndex,
      ...rest,
    ];
    cursor = 0;
  }

  int next({
    required int length,
    required int currentIndex,
    Random? random,
  }) {
    if (length <= 0) return 0;
    if (length == 1) return 0;
    if (order.length != length) {
      rebuild(length: length, currentIndex: currentIndex, random: random);
    }
    if (cursor < order.length - 1) {
      cursor += 1;
      return order[cursor];
    }
    final last = order.isEmpty ? currentIndex : order.last;
    rebuild(length: length, currentIndex: last, random: random);
    if (order.length > 1) {
      cursor = 1;
      return order[cursor];
    }
    return order.first;
  }

  int previous({
    required int length,
    required int currentIndex,
    Random? random,
  }) {
    if (length <= 0) return 0;
    if (length == 1) return 0;
    if (order.length != length) {
      rebuild(length: length, currentIndex: currentIndex, random: random);
    }
    if (cursor > 0) {
      cursor -= 1;
    } else {
      cursor = order.length - 1;
    }
    return order[cursor];
  }
}

int nextSequentialIndex(int index, int length) {
  if (length <= 0) return 0;
  return (index + 1) % length;
}

int previousSequentialIndex(int index, int length) {
  if (length <= 0) return 0;
  return (index - 1 + length) % length;
}
