import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_flutter/widgets/desktop_hover_action.dart';

void main() {
  testWidgets('hover action does not resize adjacent title text', (
    tester,
  ) async {
    var visible = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MouseRegion(
              onEnter: (_) => setState(() => visible = true),
              onExit: (_) => setState(() => visible = false),
              child: SizedBox(
                width: 240,
                child: Row(
                  children: [
                    const Expanded(child: Text('A long channel title')),
                    DesktopHoverAction(
                      visible: visible,
                      extent: 48,
                      child: const IconButton(
                        onPressed: null,
                        icon: Icon(Icons.more_horiz),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final title = find.text('A long channel title');
    final initialSize = tester.getSize(title);
    final initialStyle = tester.widget<Text>(title).style;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(Row)));
    await mouse.moveTo(tester.getCenter(find.byType(Row)));
    await tester.pump(const Duration(milliseconds: 150));

    expect(tester.getSize(title), initialSize);
    expect(tester.widget<Text>(title).style, initialStyle);
    expect(tester.takeException(), isNull);
  });
}
