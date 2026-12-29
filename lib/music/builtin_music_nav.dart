import 'package:flutter/foundation.dart';

class BuiltinMusicNav {
  BuiltinMusicNav._();

  static final ValueNotifier<bool> visible = ValueNotifier<bool>(false);

  static void open() {
    visible.value = true;
  }

  static void close() {
    visible.value = false;
  }
}
