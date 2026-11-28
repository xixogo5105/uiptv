import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';

class DesktopPipWindowPlacement {
  static const double edgeInset = 20;

  static Offset bottomRightPosition({
    required List<Display> displays,
    required Display fallbackDisplay,
    required Rect currentWindowBounds,
    required Size pipWindowSize,
    double inset = edgeInset,
  }) {
    final display = _displayForWindow(
      displays,
      fallbackDisplay,
      currentWindowBounds,
    );
    final workAreaOrigin = display.visiblePosition ?? Offset.zero;
    final workAreaSize = display.visibleSize ?? display.size;
    final workArea = Rect.fromLTWH(
      workAreaOrigin.dx,
      workAreaOrigin.dy,
      workAreaSize.width,
      workAreaSize.height,
    );

    return Offset(
      math.max(workArea.left, workArea.right - pipWindowSize.width - inset),
      math.max(workArea.top, workArea.bottom - pipWindowSize.height - inset),
    );
  }

  static Display _displayForWindow(
    List<Display> displays,
    Display fallbackDisplay,
    Rect windowBounds,
  ) {
    if (displays.isEmpty) return fallbackDisplay;

    Display? bestOverlapDisplay;
    var bestOverlapArea = 0.0;
    Display? nearestDisplay;
    var nearestDistance = double.infinity;
    final windowCenter = windowBounds.center;

    for (final display in displays) {
      final origin = display.visiblePosition ?? Offset.zero;
      final size = display.visibleSize ?? display.size;
      final workArea = Rect.fromLTWH(
        origin.dx,
        origin.dy,
        size.width,
        size.height,
      );
      final overlap = workArea.intersect(windowBounds);
      final overlapArea = overlap.isEmpty
          ? 0.0
          : overlap.width * overlap.height;
      if (overlapArea > bestOverlapArea) {
        bestOverlapArea = overlapArea;
        bestOverlapDisplay = display;
      }

      final distance = _distanceSquared(windowCenter, workArea.center);
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestDisplay = display;
      }
    }

    return bestOverlapDisplay ?? nearestDisplay ?? fallbackDisplay;
  }

  static double _distanceSquared(Offset first, Offset second) {
    final dx = first.dx - second.dx;
    final dy = first.dy - second.dy;
    return dx * dx + dy * dy;
  }
}
