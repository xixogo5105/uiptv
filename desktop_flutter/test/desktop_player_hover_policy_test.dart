import 'package:flutter_test/flutter_test.dart';

import 'package:desktop_flutter/player/desktop_player_hover_policy.dart';

void main() {
  test('hovering over a hidden control bar reveals and keeps it visible', () {
    final activity = DesktopPlayerHoverPolicy.onPointerActivity(
      controlsManuallyHidden: false,
      pointerOverControls: true,
    );

    expect(activity.revealControls, isTrue);
    expect(activity.scheduleIdleHide, isFalse);
  });

  test('hovering elsewhere reveals the bar and starts the idle timer', () {
    final activity = DesktopPlayerHoverPolicy.onPointerActivity(
      controlsManuallyHidden: false,
      pointerOverControls: false,
    );

    expect(activity.revealControls, isTrue);
    expect(activity.scheduleIdleHide, isTrue);
  });

  test('pointer activity respects the explicit hide-bar action', () {
    final activity = DesktopPlayerHoverPolicy.onPointerActivity(
      controlsManuallyHidden: true,
      pointerOverControls: false,
    );

    expect(activity.revealControls, isFalse);
    expect(activity.scheduleIdleHide, isFalse);
  });
}
