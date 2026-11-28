import 'package:desktop_flutter/widgets/desktop_ellipsis_button_style.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('overflow action has a visible circular outline in dark mode', (
    tester,
  ) async {
    late ButtonStyle style;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) {
            style = desktopEllipsisButtonStyle(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final shape = style.shape!.resolve({})! as CircleBorder;
    expect(shape.side.color, Colors.white.withValues(alpha: 0.72));
    expect(shape.side.width, 1.15);
    expect(style.minimumSize!.resolve({}), const Size.square(24));
    expect(style.maximumSize!.resolve({}), const Size.square(24));
  });

  testWidgets(
    'overflow action uses a dark gray circular outline in light mode',
    (tester) async {
      late ButtonStyle style;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Builder(
            builder: (context) {
              style = desktopEllipsisButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final shape = style.shape!.resolve({})! as CircleBorder;
      expect(shape.side.color, const Color(0xFF59616D));
      expect(shape.side.width, 1.15);
    },
  );
}
