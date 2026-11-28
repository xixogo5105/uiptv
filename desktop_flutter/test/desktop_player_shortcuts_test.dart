import 'package:desktop_flutter/player/desktop_player_shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('I key toggles embedded playback statistics', () {
    expect(
      desktopPlayerStatsToggleForKeyEvent(
        _keyDown(LogicalKeyboardKey.keyI, character: 'i'),
      ),
      isTrue,
    );
    expect(
      desktopPlayerStatsToggleForKeyEvent(
        _keyDown(LogicalKeyboardKey.keyI, character: 'I'),
      ),
      isTrue,
    );
    expect(
      desktopPlayerStatsToggleForKeyEvent(
        const KeyUpEvent(
          physicalKey: PhysicalKeyboardKey.keyI,
          logicalKey: LogicalKeyboardKey.keyI,
          timeStamp: Duration.zero,
        ),
      ),
      isFalse,
    );
  });

  test('plus and up increase embedded player volume by one step', () {
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        _keyDown(LogicalKeyboardKey.arrowUp),
      ),
      5,
    );
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        _keyDown(LogicalKeyboardKey.equal, character: '+'),
      ),
      5,
    );
  });

  test('minus and down decrease embedded player volume by one step', () {
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        _keyDown(LogicalKeyboardKey.arrowDown),
      ),
      -5,
    );
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        _keyDown(LogicalKeyboardKey.minus, character: '-'),
      ),
      -5,
    );
  });

  test('unrelated keys and held-key repeats do not trigger volume changes', () {
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        _keyDown(LogicalKeyboardKey.keyA, character: 'a'),
      ),
      isNull,
    );
    expect(
      desktopPlayerVolumeChangeForKeyEvent(
        KeyRepeatEvent(
          physicalKey: PhysicalKeyboardKey.equal,
          logicalKey: LogicalKeyboardKey.equal,
          character: '+',
          timeStamp: Duration.zero,
        ),
      ),
      isNull,
    );
  });
}

KeyDownEvent _keyDown(LogicalKeyboardKey key, {String? character}) =>
    KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: key,
      character: character,
      timeStamp: Duration.zero,
    );
