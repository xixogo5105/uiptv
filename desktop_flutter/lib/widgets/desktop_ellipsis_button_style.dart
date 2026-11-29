// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Gives overflow controls a visible circular outline before the pointer enters
/// the button, matching the desktop action affordances in JavaFX.
ButtonStyle desktopEllipsisButtonStyle(
  BuildContext context, {
  double diameter = 24,
}) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  final outline = dark
      ? Colors.white.withValues(alpha: 0.72)
      : const Color(0xFF59616D);
  final restingFill = dark
      ? Colors.white.withValues(alpha: 0.045)
      : const Color(0xFF1F2937).withValues(alpha: 0.035);

  return ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size.square(diameter)),
    maximumSize: WidgetStatePropertyAll(Size.square(diameter)),
    fixedSize: WidgetStatePropertyAll(Size.square(diameter)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    visualDensity: VisualDensity.compact,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: WidgetStatePropertyAll(
      CircleBorder(side: BorderSide(color: outline, width: 1.15)),
    ),
    foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurfaceVariant),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return theme.colorScheme.primary.withValues(alpha: 0.18);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return theme.colorScheme.primary.withValues(alpha: 0.12);
      }
      return restingFill;
    }),
  );
}
