// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desktop_flutter/screens/desktop_account_type_filter.dart';

void main() {
  testWidgets('account type filters show horizontal pills when wide enough', (
    tester,
  ) async {
    var selectedType = 'ALL';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 720,
            child: DesktopAccountTypeFilter(
              selectedType: selectedType,
              allLabel: 'All',
              onSelected: (value) => selectedType = value,
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('account-type-pill-bar')), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Stalker Portal'), findsOneWidget);
    expect(find.text('M3U8'), findsOneWidget);
    expect(find.text('Xtreme'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);

    await tester.tap(find.byKey(const Key('account-filter-STALKER_PORTAL')));
    expect(selectedType, 'STALKER_PORTAL');
  });

  testWidgets('account type filters convert to a dropdown when narrow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: DesktopAccountTypeFilter(
              selectedType: 'ALL',
              allLabel: 'All',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('account-type-pill-dropdown')), findsOneWidget);
    expect(find.byKey(const Key('account-type-pill-bar')), findsNothing);
  });
}
