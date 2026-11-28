import 'package:flutter/services.dart';

double? desktopPlayerVolumeChangeForKeyEvent(KeyEvent event) {
  if (event is! KeyDownEvent) return null;
  if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
      event.character == '+') {
    return 5;
  }
  if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
      event.character == '-') {
    return -5;
  }
  return null;
}
