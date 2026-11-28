// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_flutter/widgets/desktop_channel_logo.dart';

void main() {
  testWidgets('missing channel logos use the JavaFX television fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DesktopChannelLogo(logo: '', selected: false)),
      ),
    );

    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.byIcon(Icons.live_tv_outlined), findsNothing);
    final tileFinder = find.byKey(const ValueKey('desktop-channel-logo-tile'));
    expect(
      tester.getSize(
        find.descendant(of: tileFinder, matching: find.byType(CustomPaint)),
      ),
      const Size(36, 36),
    );
    final tile = tester.widget<Container>(tileFinder);
    final decoration = tile.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(12));
    expect(decoration.border, isA<Border>());
  });

  testWidgets('selected missing logo matches JavaFX selected tile opacity', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DesktopChannelLogo(logo: '', selected: true)),
      ),
    );

    final tile = tester.widget<Container>(
      find.byKey(const ValueKey('desktop-channel-logo-tile')),
    );
    final decoration = tile.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(12));
    expect(decoration.color, Colors.white.withValues(alpha: 0.14));
    expect(decoration.border!.top.color, Colors.white.withValues(alpha: 0.25));
  });
}
