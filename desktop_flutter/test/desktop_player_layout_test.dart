// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desktop_flutter/player/desktop_player_layout.dart';

void main() {
  test('control bar width adapts to the player display mode', () {
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1200,
        wideView: false,
        isFullscreen: false,
        isFloating: false,
      ),
      DesktopPlayerLayout.narrowControlBarWidth,
    );
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1200,
        wideView: true,
        isFullscreen: false,
        isFloating: false,
      ),
      DesktopPlayerLayout.maximumControlBarWidth,
    );
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1200,
        wideView: false,
        isFullscreen: true,
        isFloating: false,
      ),
      DesktopPlayerLayout.maximumControlBarWidth,
    );
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1200,
        wideView: false,
        isFullscreen: false,
        isFloating: true,
      ),
      DesktopPlayerLayout.floatingControlBarWidth,
    );
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 400,
        wideView: false,
        isFullscreen: false,
        isFloating: true,
      ),
      400,
    );
  });

  test('only VOD and series show the progress and transport row', () {
    expect(DesktopPlayerLayout.showsTimeline(mode: 'itv'), isFalse);
    expect(DesktopPlayerLayout.showsTimeline(mode: 'vod'), isTrue);
    expect(DesktopPlayerLayout.showsTimeline(mode: 'series'), isTrue);
  });

  test('seek controls are reserved for on-demand playback', () {
    expect(
      DesktopPlayerLayout.showsSeekButtonsInToolbar(
        mode: 'itv',
        playerWidth: 1200,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.showsSeekButtonsBesideTimeline(
        mode: 'itv',
        playerWidth: 700,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.showsSeekButtonsInToolbar(
        mode: 'vod',
        playerWidth: 1200,
      ),
      isTrue,
    );
    expect(
      DesktopPlayerLayout.showsSeekButtonsBesideTimeline(
        mode: 'vod',
        playerWidth: 700,
      ),
      isTrue,
    );
  });

  test('channel navigation follows the active playable queue and disables at its ends', () {
    expect(DesktopPlayerLayout.showsChannelNavigation(queueLength: 1), isFalse);
    expect(DesktopPlayerLayout.showsChannelNavigation(queueLength: 2), isTrue);
    expect(
      DesktopPlayerLayout.canNavigateChannel(
        currentIndex: 0,
        queueLength: 1,
        next: false,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.canNavigateChannel(
        currentIndex: 0,
        queueLength: 1,
        next: true,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.canNavigateChannel(
        currentIndex: 0,
        queueLength: 2,
        next: false,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.canNavigateChannel(
        currentIndex: 0,
        queueLength: 2,
        next: true,
      ),
      isTrue,
    );
    expect(
      DesktopPlayerLayout.canNavigateChannel(
        currentIndex: 1,
        queueLength: 2,
        next: true,
      ),
      isFalse,
    );
  });

  test('embedded player controls stay within the JavaFX width cap', () {
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1800,
        wideView: true,
        isFullscreen: false,
        isFloating: false,
      ),
      640,
    );
    expect(
      DesktopPlayerLayout.controlBarMaxWidth(
        playerWidth: 1800,
        wideView: false,
        isFullscreen: true,
        isFloating: false,
      ),
      640,
    );
  });

  test('seek buttons move beside the timeline below 900px', () {
    expect(
      DesktopPlayerLayout.movesSeekButtonsToTimeline(playerWidth: 899),
      isTrue,
    );
    expect(
      DesktopPlayerLayout.movesSeekButtonsToTimeline(playerWidth: 900),
      isFalse,
    );
  });

  test(
    'narrow embedded playback shows inline EPG without a control button',
    () {
      expect(
        DesktopPlayerLayout.showsInlineEpg(
          wideView: true,
          isFullscreen: false,
          isFloating: false,
        ),
        isTrue,
      );
      expect(
        DesktopPlayerLayout.showsEpgControl(
          wideView: true,
          isFullscreen: false,
        ),
        isFalse,
      );
    },
  );

  test('wide playback uses the EPG control and no inline details', () {
    expect(
      DesktopPlayerLayout.showsInlineEpg(
        wideView: false,
        isFullscreen: false,
        isFloating: false,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.showsEpgControl(wideView: false, isFullscreen: false),
      isTrue,
    );
  });

  test(
    'playback statistics stay out of narrow and floating player layouts',
    () {
      expect(
        DesktopPlayerLayout.showsPlayerStats(
          wideView: false,
          isFullscreen: false,
          isFloating: false,
          isWindowPip: false,
        ),
        isTrue,
      );
      expect(
        DesktopPlayerLayout.showsPlayerStats(
          wideView: true,
          isFullscreen: false,
          isFloating: false,
          isWindowPip: false,
        ),
        isFalse,
      );
      expect(
        DesktopPlayerLayout.showsPlayerStats(
          wideView: true,
          isFullscreen: true,
          isFloating: false,
          isWindowPip: false,
        ),
        isTrue,
      );
      expect(
        DesktopPlayerLayout.showsPlayerStats(
          wideView: false,
          isFullscreen: false,
          isFloating: true,
          isWindowPip: false,
        ),
        isFalse,
      );
      expect(
        DesktopPlayerLayout.showsPlayerStats(
          wideView: false,
          isFullscreen: false,
          isFloating: false,
          isWindowPip: true,
        ),
        isFalse,
      );
    },
  );

  test('fullscreen uses the EPG control even from narrow view', () {
    expect(
      DesktopPlayerLayout.showsInlineEpg(
        wideView: true,
        isFullscreen: true,
        isFloating: false,
      ),
      isFalse,
    );
    expect(
      DesktopPlayerLayout.showsEpgControl(wideView: true, isFullscreen: true),
      isTrue,
    );
  });

  test('floating playback does not show inline EPG', () {
    expect(
      DesktopPlayerLayout.showsInlineEpg(
        wideView: false,
        isFullscreen: false,
        isFloating: true,
      ),
      isFalse,
    );
  });

  test('floating playback does not expose the EPG control', () {
    expect(
      DesktopPlayerLayout.showsEpgControl(
        wideView: true,
        isFullscreen: false,
        isFloating: true,
      ),
      isFalse,
    );
  });

  test('EPG is available for live playback only', () {
    expect(DesktopPlayerLayout.supportsEpgForMode(mode: 'itv'), isTrue);
    expect(DesktopPlayerLayout.supportsEpgForMode(mode: 'ITV'), isTrue);
    expect(DesktopPlayerLayout.supportsEpgForMode(mode: 'vod'), isFalse);
    expect(DesktopPlayerLayout.supportsEpgForMode(mode: 'series'), isFalse);
  });

  testWidgets('wide embedded layout gives catalogue more width', (
    tester,
  ) async {
    await _pumpLayout(tester, wideView: true);

    final content = tester.getRect(find.byKey(const Key('content')));
    final player = tester.getRect(find.byKey(const Key('player')));
    expect(player.left, greaterThan(content.right));
    expect(content.width, greaterThan(player.width));
    expect(player.height / player.width, closeTo(9 / 16, 0.01));
  });

  testWidgets('narrow embedded layout gives player more width', (tester) async {
    await _pumpLayout(tester, wideView: false);

    final content = tester.getRect(find.byKey(const Key('content')));
    final player = tester.getRect(find.byKey(const Key('player')));
    expect(player.left, greaterThan(content.right));
    expect(player.width, greaterThan(content.width));
  });

  testWidgets('narrow window stacks the embedded player above content', (
    tester,
  ) async {
    await _pumpLayout(tester, width: 800, height: 800);

    final content = tester.getRect(find.byKey(const Key('content')));
    final player = tester.getRect(find.byKey(const Key('player')));
    expect(player.width, closeTo(content.width, 1));
    expect(player.top, lessThan(content.top));
    expect(player.bottom, lessThanOrEqualTo(content.top));
  });

  testWidgets('floating mode overlays a draggable player inside the app', (
    tester,
  ) async {
    await _pumpLayout(tester, isFloating: true);

    expect(find.byKey(const Key('content')), findsOneWidget);
    expect(find.byKey(const Key('player')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('desktop-pip-drag-handle')),
      findsOneWidget,
    );
    final player = tester.getRect(find.byKey(const Key('player')));
    expect(player.width, 420);
    expect(player.right, lessThan(1200));
    expect(player.bottom, lessThan(800));
    expect(
      player.overlaps(tester.getRect(find.byKey(const Key('content')))),
      isTrue,
    );
  });

  testWidgets('window PiP can be dragged from its content area', (
    tester,
  ) async {
    var dragStarts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopWindowDragArea(
          onDragStart: () => dragStarts++,
          child: const SizedBox.expand(
            child: ColoredBox(
              key: ValueKey('pip-window-drag-target'),
              color: Colors.black,
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byKey(const ValueKey('pip-window-drag-target')),
      const Offset(80, 45),
    );

    expect(dragStarts, 1);
  });

  testWidgets('window PiP drag area leaves seek drags with player controls', (
    tester,
  ) async {
    var windowDragStarts = 0;
    var seekDragStarts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopWindowDragArea(
          onDragStart: () => windowDragStarts++,
          child: GestureDetector(
            onHorizontalDragStart: (_) => seekDragStarts++,
            child: const SizedBox.expand(
              child: ColoredBox(
                key: ValueKey('pip-window-seek-target'),
                color: Colors.black,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byKey(const ValueKey('pip-window-seek-target')),
      const Offset(80, 0),
    );

    expect(seekDragStarts, 1);
    expect(windowDragStarts, 0);
  });

  testWidgets('floating player shrinks to fit a narrow app window', (
    tester,
  ) async {
    await _pumpLayout(tester, width: 220, height: 180, isFloating: true);

    final player = tester.getRect(find.byKey(const Key('player')));
    expect(player.left, greaterThanOrEqualTo(0));
    expect(player.top, greaterThanOrEqualTo(0));
    expect(player.right, lessThanOrEqualTo(220));
    expect(player.bottom, lessThanOrEqualTo(180));
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating player can be repositioned within the app layout', (
    tester,
  ) async {
    await _pumpLayout(tester, isFloating: true);
    final before = tester.getRect(find.byKey(const Key('player')));

    await tester.drag(
      find.byKey(const ValueKey('desktop-pip-drag-handle')),
      const Offset(-300, -200),
    );
    await tester.pumpAndSettle();

    final after = tester.getRect(find.byKey(const Key('player')));
    expect(after.left, lessThan(before.left));
    expect(after.top, lessThan(before.top));
    expect(after.left, greaterThanOrEqualTo(0));
    expect(after.top, greaterThanOrEqualTo(0));
  });

  testWidgets('fullscreen layout contains only the player', (tester) async {
    await _pumpLayout(tester, isFullscreen: true);

    expect(find.byKey(const Key('content')), findsNothing);
    expect(
      tester.getRect(find.byKey(const Key('player'))),
      const Rect.fromLTWH(0, 0, 1200, 800),
    );
  });

  testWidgets('window PiP layout shows only the existing player surface', (
    tester,
  ) async {
    await _pumpLayout(tester, isWindowPip: true);

    expect(find.byKey(const Key('content')), findsNothing);
    expect(
      tester.getRect(find.byKey(const Key('player'))),
      const Rect.fromLTWH(0, 0, 1200, 800),
    );
  });
}

Future<void> _pumpLayout(
  WidgetTester tester, {
  double width = 1200,
  double height = 800,
  bool wideView = false,
  bool isFullscreen = false,
  bool isFloating = false,
  bool isWindowPip = false,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DesktopPlayerLayout(
          content: const ColoredBox(key: Key('content'), color: Colors.blue),
          player: const ColoredBox(key: Key('player'), color: Colors.black),
          showPlayer: true,
          isFullscreen: isFullscreen,
          isFloating: isFloating,
          isWindowPip: isWindowPip,
          wideView: wideView,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
