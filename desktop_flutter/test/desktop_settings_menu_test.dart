import 'package:desktop_flutter/widgets/desktop_settings_menu.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settings menu translation request includes state-specific labels', () {
    expect(
      desktopSettingsMenuTranslationKeys,
      containsAll([
        'autoEnablePlainTextMode',
        'autoDisablePlainTextMode',
        'epgEnableMode',
        'epgDisableMode',
        'autoEnableParentalLockAccess',
        'autoDisableParentalLockAccess',
      ]),
    );
  });

  testWidgets('settings menu fallbacks also describe the next action', (
    tester,
  ) async {
    Future<void> showMenu({
      required bool thumbnailsEnabled,
      required bool epgEnabled,
      required bool pauseFiltering,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                DesktopSettingsMenu(
                  labels: const {},
                  onSelected: (_) {},
                  pauseFiltering: pauseFiltering,
                  thumbnailsEnabled: thumbnailsEnabled,
                  epgEnabled: epgEnabled,
                  themeMode: 'system',
                  stayOnTop: false,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
    }

    await showMenu(
      thumbnailsEnabled: true,
      epgEnabled: true,
      pauseFiltering: false,
    );
    expect(find.text('Switch to plain text mode'), findsOneWidget);
    expect(find.text('Disable EPG mode'), findsOneWidget);
    expect(find.text('Disable parental lock access'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await showMenu(
      thumbnailsEnabled: false,
      epgEnabled: false,
      pauseFiltering: true,
    );
    expect(find.text('Switch to thumbnail card mode'), findsOneWidget);
    expect(find.text('Enable EPG mode'), findsOneWidget);
    expect(find.text('Enable parental lock access'), findsOneWidget);
  });

  testWidgets('settings menu exposes the JavaFX gear actions', (tester) async {
    final labels = {
      'autoSettings': 'Settings',
      'autoImportBulkAccounts': 'Import Bulk Accounts',
      'autoReloadAccountsCache': 'Reload Accounts Cache',
      'autoLogs': 'Logs',
      'autoDisableParentalLockAccess': 'Disable parental lock access',
      'autoEnablePlainTextMode': 'Switch to plain text mode',
      'epgDisableMode': 'Disable EPG mode',
      'autoEnableDarkTheme': 'Switch to dark theme',
      'autoStayOnTop': 'Stay on top',
      'configLightweightModeSwitchTitle': 'Switch to Lightweight Mode',
      'autoHelp': 'Help',
      'autoCheckForUpdates2': 'Check for updates...',
      'autoAbout': 'About',
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              DesktopSettingsMenu(
                labels: labels,
                onSelected: (_) {},
                pauseFiltering: false,
                thumbnailsEnabled: true,
                epgEnabled: true,
                themeMode: 'light',
                stayOnTop: false,
              ),
            ],
          ),
        ),
      ),
    );

    final gear = tester.widget<Icon>(find.byIcon(Icons.settings));
    expect(gear.color, const Color(0xFF16A34A));

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    for (final label in labels.values) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('theme and toggle labels describe the next available action', (
    tester,
  ) async {
    Future<void> showMenu({
      required String themeMode,
      required bool thumbnailsEnabled,
      required bool epgEnabled,
      required bool pauseFiltering,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                DesktopSettingsMenu(
                  labels: const {
                    'autoDisableDarkTheme': 'Switch to light theme',
                    'autoEnableDarkTheme': 'Switch to dark theme',
                    'autoUseSystemTheme': 'Switch to system theme',
                    'autoEnablePlainTextMode': 'Switch to plain text mode',
                    'autoDisablePlainTextMode': 'Switch to thumbnail card mode',
                    'epgEnableMode': 'Enable EPG mode',
                    'epgDisableMode': 'Disable EPG mode',
                    'autoEnableParentalLockAccess':
                        'Enable parental lock access',
                    'autoDisableParentalLockAccess':
                        'Disable parental lock access',
                  },
                  onSelected: (_) {},
                  pauseFiltering: pauseFiltering,
                  thumbnailsEnabled: thumbnailsEnabled,
                  epgEnabled: epgEnabled,
                  themeMode: themeMode,
                  stayOnTop: false,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
    }

    await showMenu(
      themeMode: 'system',
      thumbnailsEnabled: true,
      epgEnabled: false,
      pauseFiltering: false,
    );
    expect(find.text('Switch to light theme'), findsOneWidget);
    expect(find.text('Switch to plain text mode'), findsOneWidget);
    expect(find.text('Enable EPG mode'), findsOneWidget);
    expect(find.text('Disable parental lock access'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await showMenu(
      themeMode: 'light',
      thumbnailsEnabled: false,
      epgEnabled: true,
      pauseFiltering: true,
    );
    expect(find.text('Switch to dark theme'), findsOneWidget);
    expect(find.text('Switch to thumbnail card mode'), findsOneWidget);
    expect(find.text('Disable EPG mode'), findsOneWidget);
    expect(find.text('Enable parental lock access'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await showMenu(
      themeMode: 'dark',
      thumbnailsEnabled: true,
      epgEnabled: false,
      pauseFiltering: false,
    );
    expect(find.text('Switch to system theme'), findsOneWidget);
  });
}
