// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_flutter/widgets/desktop_hover_action.dart';

void main() {
  testWidgets(
    'hidden action does not reserve space before the trailing icons',
    (tester) async {
      var visible = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  TextButton(
                    onPressed: () => setState(() => visible = true),
                    child: const Text('Reveal'),
                  ),
                  SizedBox(
                    width: 240,
                    child: Row(
                      children: [
                        const Expanded(child: Text('A long channel title')),
                        DesktopHoverAction(
                          visible: visible,
                          extent: 24,
                          child: const IconButton(
                            onPressed: null,
                            icon: Icon(Icons.more_horiz),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final title = find.text('A long channel title');
      final initialSize = tester.getSize(title);
      await tester.tap(find.text('Reveal'));
      await tester.pump(const Duration(milliseconds: 150));

      expect(tester.getSize(title).width, lessThan(initialSize.width));
      expect(tester.takeException(), isNull);
    },
  );
}
