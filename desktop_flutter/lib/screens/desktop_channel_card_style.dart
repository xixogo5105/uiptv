// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopChannelCardStyle {
  static const double bookmarkTitleFontSize = 13 * 0.98;
  static const double bookmarkSubtitleFontSize = 13 * 0.88;

  static Color background(ColorScheme colorScheme, {required bool selected}) =>
      selected ? colorScheme.primaryContainer : colorScheme.surface;

  static Color border(ColorScheme colorScheme, {required bool selected}) =>
      selected
      ? colorScheme.primary.withValues(alpha: 0.55)
      : colorScheme.outlineVariant;

  static Color foreground(ColorScheme colorScheme, {required bool selected}) =>
      selected ? colorScheme.onPrimaryContainer : colorScheme.onSurface;

  static Color mutedForeground(
    ColorScheme colorScheme, {
    required bool selected,
  }) => selected
      ? colorScheme.onPrimaryContainer.withValues(alpha: 0.78)
      : colorScheme.onSurfaceVariant;
}
