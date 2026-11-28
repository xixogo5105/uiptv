import 'dart:ui' show Offset, Rect, Size;

import 'package:desktop_flutter/player/desktop_pip_window_placement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_retriever/screen_retriever.dart';

void main() {
  group('DesktopPipWindowPlacement', () {
    test('places PiP at the usable bottom-right with a 20 px inset', () {
      const display = Display(
        id: 'primary',
        size: Size(1920, 1080),
        visiblePosition: Offset(0, 24),
        visibleSize: Size(1920, 1056),
      );

      final position = DesktopPipWindowPlacement.bottomRightPosition(
        displays: const [display],
        fallbackDisplay: display,
        currentWindowBounds: const Rect.fromLTWH(300, 200, 1200, 700),
        pipWindowSize: const Size(520, 360),
      );

      expect(position, const Offset(1380, 700));
    });

    test('uses the display containing most of the current app window', () {
      const primary = Display(
        id: 'primary',
        size: Size(1920, 1080),
        visiblePosition: Offset.zero,
        visibleSize: Size(1920, 1080),
      );
      const secondary = Display(
        id: 'secondary',
        size: Size(1280, 800),
        visiblePosition: Offset(-1280, 0),
        visibleSize: Size(1280, 800),
      );

      final position = DesktopPipWindowPlacement.bottomRightPosition(
        displays: const [primary, secondary],
        fallbackDisplay: primary,
        currentWindowBounds: const Rect.fromLTWH(-1200, 100, 1100, 650),
        pipWindowSize: const Size(520, 360),
      );

      expect(position, const Offset(-540, 420));
    });

    test(
      'prefers the display under the window center when it spans displays',
      () {
        const left4k = Display(
          id: 'left-4k',
          size: Size(3840, 2160),
          visiblePosition: Offset(-3840, 0),
          visibleSize: Size(3840, 2160),
        );
        const active1080p = Display(
          id: 'active-1080p',
          size: Size(1920, 1080),
          visiblePosition: Offset.zero,
          visibleSize: Size(1920, 1080),
        );

        final display = DesktopPipWindowPlacement.displayForWindow(
          const [left4k, active1080p],
          left4k,
          const Rect.fromLTWH(-1900, -1000, 3900, 3000),
        );

        expect(display.id, 'active-1080p');
      },
    );

    test('fits PiP to the selected display work area', () {
      const display = Display(
        id: 'small',
        size: Size(400, 250),
        visiblePosition: Offset(100, 50),
        visibleSize: Size(400, 250),
      );

      final fittedSize = DesktopPipWindowPlacement.fitWindowSize(
        display: display,
        requestedSize: const Size(520, 360),
      );
      final position = DesktopPipWindowPlacement.bottomRightPositionOnDisplay(
        display: display,
        pipWindowSize: fittedSize,
      );

      expect(fittedSize, const Size(360, 210));
      expect(position, const Offset(120, 70));
    });

    test('keeps PiP inside a work area smaller than the window', () {
      const display = Display(
        id: 'small',
        size: Size(400, 250),
        visiblePosition: Offset(100, 50),
        visibleSize: Size(400, 250),
      );

      final position = DesktopPipWindowPlacement.bottomRightPosition(
        displays: const [display],
        fallbackDisplay: display,
        currentWindowBounds: const Rect.fromLTWH(120, 60, 350, 200),
        pipWindowSize: const Size(520, 360),
      );

      expect(position, const Offset(100, 50));
    });

    test('uses the primary display when display enumeration is empty', () {
      const primary = Display(
        id: 'primary',
        size: Size(1920, 1080),
        visiblePosition: Offset.zero,
        visibleSize: Size(1920, 1080),
      );

      final position = DesktopPipWindowPlacement.bottomRightPosition(
        displays: const [],
        fallbackDisplay: primary,
        currentWindowBounds: const Rect.fromLTWH(0, 0, 0, 0),
        pipWindowSize: const Size(520, 360),
      );

      expect(position, const Offset(1380, 700));
    });
  });
}
