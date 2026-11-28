// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_flutter/screens/desktop_pill_bar.dart';
import 'package:desktop_flutter/screens/desktop_account_type_filter.dart';

void main() {
  testWidgets('light pill bar and selected item use JavaFX colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(
          body: SizedBox(
            width: 500,
            child: DesktopPillBar(
              barKey: 'pill-bar',
              optionKeyPrefix: 'pill',
              options: const [('recent', 'Recent'), ('all', 'All')],
              selectedValue: 'recent',
              onSelected: (_) {},
              compactAsDropdown: false,
            ),
          ),
        ),
      ),
    );

    final bar = tester.widget<Container>(find.byKey(const Key('pill-bar')));
    expect((bar.decoration! as BoxDecoration).color, const Color(0xFFF5F5F5));
    final selectedMaterial = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const Key('pill-recent')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(selectedMaterial.color, Colors.white);
    expect(selectedMaterial.elevation, 0);
    final selectedDecoration =
        tester
                .widget<Container>(
                  find
                      .descendant(
                        of: find.byKey(const Key('pill-recent')),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    expect(selectedDecoration.boxShadow, hasLength(1));
    expect(selectedDecoration.boxShadow!.single.blurRadius, 10);
    expect(selectedDecoration.boxShadow!.single.offset, const Offset(0, 2));
    expect(selectedDecoration.boxShadow!.single.color.a, closeTo(0.13, 0.01));
    final selectedInkWell = tester.widget<InkWell>(
      find.byKey(const Key('pill-recent')),
    );
    expect(
      selectedInkWell.overlayColor!.resolve({WidgetState.hovered}),
      Colors.transparent,
    );
  });

  testWidgets('dark selected pill has the subtle JavaFX outline', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 500,
            child: DesktopPillBar(
              barKey: 'pill-bar',
              optionKeyPrefix: 'pill',
              options: const [('recent', 'Recent'), ('all', 'All')],
              selectedValue: 'recent',
              onSelected: (_) {},
              compactAsDropdown: false,
            ),
          ),
        ),
      ),
    );

    final selectedPill = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const Key('pill-recent')),
        matching: find.byType(Container),
      ),
    );
    final decoration = selectedPill.decoration! as BoxDecoration;
    final selectedMaterial = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const Key('pill-recent')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(selectedMaterial.color, Colors.white.withValues(alpha: 0.16));
    expect(decoration.border, isA<Border>());
    expect(decoration.border!.top.color.a, closeTo(0.28, 0.01));
    expect(decoration.boxShadow!.single.blurRadius, 10);
    expect(decoration.boxShadow!.single.offset, const Offset(0, 2));
    expect(decoration.boxShadow!.single.color.a, closeTo(0.45, 0.01));
  });

  testWidgets('compact provider filter has no extra selected-row panel', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 220,
            child: DesktopAccountTypeFilter(
              selectedType: 'STALKER_PORTAL',
              allLabel: 'All',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('account-type-pill-dropdown')));
    await tester.pumpAndSettle();
    final selectedOption = find.byKey(
      const Key('account-type-pill-dropdown-option-STALKER_PORTAL'),
    );
    expect(selectedOption, findsOneWidget);
    expect(
      find.descendant(of: selectedOption, matching: find.byType(Container)),
      findsNothing,
    );
    expect(
      find.descendant(of: selectedOption, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact dropdown keeps hover ink inside its rounded trigger', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(
          body: SizedBox(
            width: 170,
            child: DesktopPillBar(
              barKey: 'category-dropdown',
              dropdownKey: 'category-dropdown',
              options: const [
                ('recent', 'Recent'),
                ('movies', 'Movies'),
                ('all', 'All'),
              ],
              selectedValue: 'movies',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    final trigger = tester.widget<PopupMenuButton<String>>(
      find.byKey(const Key('category-dropdown')),
    );
    expect(
      trigger.style!.overlayColor!.resolve({WidgetState.hovered}),
      Colors.transparent,
    );
    expect(
      trigger.style!.shape!.resolve({WidgetState.hovered}),
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
  });
}
