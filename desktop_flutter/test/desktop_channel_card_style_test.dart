import 'package:desktop_flutter/screens/desktop_channel_card_style.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bookmark typography matches JavaFX font-relative sizing', () {
    expect(DesktopChannelCardStyle.bookmarkTitleFontSize, 12.74);
    expect(DesktopChannelCardStyle.bookmarkSubtitleFontSize, 11.44);
  });

  test(
    'selected channel styling uses bluish Material 3 accent in both themes',
    () {
      for (final brightness in Brightness.values) {
        final colorScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF2B59C3),
          brightness: brightness,
        );

        expect(
          DesktopChannelCardStyle.background(colorScheme, selected: true),
          colorScheme.primaryContainer,
        );
        expect(
          DesktopChannelCardStyle.border(colorScheme, selected: true),
          colorScheme.primary.withValues(alpha: 0.55),
        );
        expect(
          DesktopChannelCardStyle.foreground(colorScheme, selected: true),
          colorScheme.onPrimaryContainer,
        );
        expect(
          DesktopChannelCardStyle.mutedForeground(colorScheme, selected: true),
          colorScheme.onPrimaryContainer.withValues(alpha: 0.78),
        );
      }
    },
  );
}
