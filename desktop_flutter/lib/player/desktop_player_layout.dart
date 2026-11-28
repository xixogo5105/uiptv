import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopPlayerLayout extends StatelessWidget {
  static const narrowLayoutBreakpoint = 900.0;
  static const narrowControlBarWidth = 540.0;
  static const floatingControlBarWidth = 540.0;
  static const wideControlBarWidth = 850.0;
  static const fullscreenControlBarWidth = 1000.0;
  static const maximumControlBarWidth = 640.0;

  static double controlBarMaxWidth({
    required double playerWidth,
    required bool wideView,
    required bool isFullscreen,
    required bool isFloating,
  }) {
    final preferredWidth = isFullscreen
        ? fullscreenControlBarWidth
        : isFloating
        ? floatingControlBarWidth
        : wideView
        ? wideControlBarWidth
        : narrowControlBarWidth;
    return math.min(
      playerWidth,
      math.min(preferredWidth, maximumControlBarWidth),
    );
  }

  static bool movesSeekButtonsToTimeline({required double playerWidth}) =>
      playerWidth < narrowLayoutBreakpoint;

  static bool showsTimeline({required String mode}) =>
      mode == 'vod' || mode == 'series';

  static bool showsSeekButtonsInToolbar({
    required String mode,
    required double playerWidth,
  }) =>
      showsTimeline(mode: mode) &&
      !movesSeekButtonsToTimeline(playerWidth: playerWidth);

  static bool showsSeekButtonsBesideTimeline({
    required String mode,
    required double playerWidth,
  }) =>
      showsTimeline(mode: mode) &&
      movesSeekButtonsToTimeline(playerWidth: playerWidth);

  static bool showsChannelNavigation({required int queueLength}) =>
      queueLength > 1;

  /// JavaFX exposes the guide only for live TV playback.
  static bool supportsEpgForMode({required String mode}) =>
      mode.toLowerCase() == 'itv';

  static bool canNavigateChannel({
    required int currentIndex,
    required int queueLength,
    required bool next,
  }) {
    if (queueLength <= 1 || currentIndex < 0 || currentIndex >= queueLength) {
      return false;
    }
    final targetIndex = currentIndex + (next ? 1 : -1);
    return targetIndex >= 0 && targetIndex < queueLength;
  }

  static bool showsInlineEpg({
    required bool wideView,
    required bool isFullscreen,
    required bool isFloating,
  }) => wideView && !isFullscreen && !isFloating;

  static bool showsEpgControl({
    required bool wideView,
    required bool isFullscreen,
    bool isFloating = false,
  }) => !isFloating && (!wideView || isFullscreen);

  static bool showsPlayerStats({
    required bool wideView,
    required bool isFullscreen,
    required bool isFloating,
    required bool isWindowPip,
  }) => !isFloating && !isWindowPip && (!wideView || isFullscreen);

  const DesktopPlayerLayout({
    super.key,
    required this.content,
    required this.player,
    this.playerFooter,
    required this.showPlayer,
    required this.isFullscreen,
    required this.isFloating,
    this.isWindowPip = false,
    required this.wideView,
  });

  final Widget content;
  final Widget player;
  final Widget? playerFooter;
  final bool showPlayer;
  final bool isFullscreen;
  final bool isFloating;
  final bool isWindowPip;
  final bool wideView;

  @override
  Widget build(BuildContext context) {
    if (isWindowPip) {
      return SizedBox.expand(child: player);
    }

    if (isFullscreen) {
      return SizedBox.expand(child: player);
    }

    if (!showPlayer) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        child: content,
      );
    }

    if (isFloating) {
      return _DesktopFloatingPlayerLayout(content: content, player: player);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < narrowLayoutBreakpoint) {
          final playerHeight = math.min(
            (constraints.maxWidth - 20) * 9 / 16 + 68,
            constraints.maxHeight * 0.58,
          );
          return Column(
            children: [
              SizedBox(
                height: playerHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                  child: player,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                  child: content,
                ),
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              flex: wideView ? 3 : 1,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 10),
                child: content,
              ),
            ),
            Expanded(
              flex: wideView ? 1 : 3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 10, 10),
                child: wideView
                    ? (playerFooter == null
                          ? Align(
                              alignment: Alignment.topCenter,
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: player,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AspectRatio(aspectRatio: 16 / 9, child: player),
                                const SizedBox(height: 8),
                                Expanded(child: playerFooter!),
                              ],
                            ))
                    : player,
              ),
            ),
          ],
        );
      },
    );
  }
}

class DesktopWindowDragArea extends StatelessWidget {
  const DesktopWindowDragArea({
    super.key,
    required this.child,
    required this.onDragStart,
  });

  final Widget child;
  final VoidCallback onDragStart;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onPanStart: (_) => onDragStart(),
    child: child,
  );
}

class _DesktopFloatingPlayerLayout extends StatefulWidget {
  const _DesktopFloatingPlayerLayout({
    required this.content,
    required this.player,
  });

  final Widget content;
  final Widget player;

  @override
  State<_DesktopFloatingPlayerLayout> createState() =>
      _DesktopFloatingPlayerLayoutState();
}

class _DesktopFloatingPlayerLayoutState
    extends State<_DesktopFloatingPlayerLayout> {
  Offset? _position;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Keep the floating player inside its app window, including on narrow
      // windows where a hard 200 px minimum would extend beyond the parent.
      final pipWidth = math.min(
        420.0,
        math.max(0.0, constraints.maxWidth - 36),
      );
      final desiredHeight = pipWidth * 9 / 16 + 50;
      final pipHeight = math.min(desiredHeight, constraints.maxHeight);
      final maxLeft = math.max(0.0, constraints.maxWidth - pipWidth);
      final maxTop = math.max(0.0, constraints.maxHeight - pipHeight);
      final left = (_position?.dx ?? math.max(0.0, maxLeft - 18))
          .clamp(0.0, maxLeft)
          .toDouble();
      final top = (_position?.dy ?? math.max(0.0, maxTop - 18))
          .clamp(0.0, maxTop)
          .toDouble();

      return Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: widget.content,
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: pipWidth,
            height: pipHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(child: widget.player),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: math.min(24.0, pipHeight),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.move,
                      child: GestureDetector(
                        key: const ValueKey('desktop-pip-drag-handle'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (details) {
                          setState(() {
                            _position = Offset(
                              ((_position?.dx ?? left) + details.delta.dx)
                                  .clamp(0.0, maxLeft)
                                  .toDouble(),
                              ((_position?.dy ?? top) + details.delta.dy)
                                  .clamp(0.0, maxTop)
                                  .toDouble(),
                            );
                          });
                        },
                        child: Center(
                          child: Container(
                            width: 58,
                            height: 16,
                            decoration: BoxDecoration(
                              color: const Color(0x66000000),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.drag_handle,
                              color: Colors.white70,
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
