class DesktopPlayerHoverPolicy {
  const DesktopPlayerHoverPolicy._();

  static ({bool revealControls, bool scheduleIdleHide}) onPointerActivity({
    required bool controlsManuallyHidden,
    required bool pointerOverControls,
  }) {
    if (controlsManuallyHidden) {
      return (revealControls: false, scheduleIdleHide: false);
    }
    return (revealControls: true, scheduleIdleHide: !pointerOverControls);
  }
}
