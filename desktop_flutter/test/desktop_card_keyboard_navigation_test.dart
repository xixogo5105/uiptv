// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_flutter/screens/desktop_card_keyboard_navigation.dart';

void main() {
  group('desktopCardNavigationTargetIndex', () {
    test('moves in row and column directions and clamps at grid edges', () {
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.arrowLeft,
        ),
        3,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.arrowRight,
        ),
        5,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.arrowUp,
        ),
        1,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.arrowDown,
        ),
        7,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 0,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.arrowUp,
        ),
        0,
      );
    });

    test('Home and End move to the first and final item', () {
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.home,
        ),
        0,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 4,
          itemCount: 9,
          crossAxisCount: 3,
          key: LogicalKeyboardKey.end,
        ),
        8,
      );
      expect(
        desktopCardNavigationTargetIndex(
          currentIndex: 0,
          itemCount: 0,
          crossAxisCount: 1,
          key: LogicalKeyboardKey.arrowDown,
        ),
        isNull,
      );
    });
  });

  group('desktopCardSelectionAfterClick', () {
    test('plain click replaces selection and shortcut click toggles', () {
      final plain = desktopCardSelectionAfterClick(
        selectedIndices: {1, 3},
        anchorIndex: 1,
        clickedIndex: 2,
        itemCount: 5,
        shortcutPressed: false,
        shiftPressed: false,
      );
      final shortcut = desktopCardSelectionAfterClick(
        selectedIndices: {1, 3},
        anchorIndex: 1,
        clickedIndex: 3,
        itemCount: 5,
        shortcutPressed: true,
        shiftPressed: false,
      );
      expect(plain.indices, {2});
      expect(plain.anchorIndex, 2);
      expect(shortcut.indices, {1});
      expect(shortcut.anchorIndex, 3);
    });

    test('shift click selects an inclusive range from the anchor', () {
      final selection = desktopCardSelectionAfterClick(
        selectedIndices: {0, 4},
        anchorIndex: 1,
        clickedIndex: 3,
        itemCount: 5,
        shortcutPressed: false,
        shiftPressed: true,
      );
      expect(selection.indices, {1, 2, 3});
      expect(selection.anchorIndex, 1);
    });
  });

  testWidgets(
    'focused navigator selects with arrows and activates with Enter',
    (tester) async {
      var selected = -1;
      var activated = -1;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 240,
              child: DesktopCardKeyboardNavigator(
                itemCount: 3,
                crossAxisCount: 1,
                selectedIndex: selected,
                onSelected: (index) => selected = index,
                onActivate: (index) => activated = index,
                child: ListView(
                  children: [
                    for (var index = 0; index < 3; index++)
                      SizedBox(height: 60, child: Text('item $index')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('item 0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      expect(selected, 1);
      expect(activated, 1);
      activated = -1;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(activated, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shortcut-A selects all and Delete invokes the bulk action', (
    tester,
  ) async {
    var selected = <int>{0};
    var deleted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              height: 240,
              child: DesktopCardKeyboardNavigator(
                itemCount: 3,
                crossAxisCount: 1,
                selectedIndex: 0,
                selectedIndices: selected,
                onSelected: (_) {},
                onSelectionChanged: (indices) =>
                    setState(() => selected = Set<int>.of(indices)),
                onDeleteSelected: () => deleted = true,
                onActivate: (_) {},
                child: ListView(
                  children: [
                    for (var index = 0; index < 3; index++)
                      SizedBox(height: 60, child: Text('multi $index')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('multi 0'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(selected, {0, 1});

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(selected, {0, 1, 2});

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(selected, {0, 1, 2});

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(deleted, isTrue);
    expect(tester.takeException(), isNull);
  });
}
