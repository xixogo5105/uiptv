import 'dart:convert';

import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/screens/bulk_account_import_screen.dart';
import 'package:desktop_flutter/screens/desktop_about_dialog.dart';
import 'package:desktop_flutter/screens/desktop_cache_reload_screen.dart';
import 'package:desktop_flutter/screens/desktop_logs_screen.dart';
import 'package:desktop_flutter/screens/desktop_settings_screen.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('bulk account import screen renders source and data controls', (
    tester,
  ) async {
    await _pumpScreen(tester, BulkAccountImportScreen(api: _api()));

    expect(find.text('Stalker Portal'), findsOneWidget);
    expect(find.text('M3U Playlists'), findsOneWidget);
  });

  testWidgets('cache reload screen renders cache-supported account selection', (
    tester,
  ) async {
    await _pumpScreen(tester, DesktopCacheReloadScreen(api: _api()));

    expect(find.text('Reload Accounts Cache'), findsOneWidget);
    expect(find.text('Stalker Portal Accounts'), findsOneWidget);
  });

  testWidgets('M3U selects both playlist types without hiding other accounts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpScreen(tester, DesktopCacheReloadScreen(api: _api()));
    CheckboxListTile account(String name) => tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, name),
    );
    await tester.tap(find.widgetWithText(FilterChip, 'M3U'));
    await tester.pumpAndSettle();

    expect(account('Main account').value, isFalse);
    expect(account('Remote playlist').value, isTrue);
    expect(account('Local playlist').value, isTrue);

    await tester.tap(find.widgetWithText(FilterChip, 'M3U'));
    await tester.pumpAndSettle();
    expect(account('Remote playlist').value, isFalse);
    expect(account('Local playlist').value, isFalse);
  });

  testWidgets('completed reload displays run totals and account results', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpScreen(
      tester,
      DesktopCacheReloadScreen(
        api: _api(),
        initialSelectedAccountIds: const ['account-1', 'remote'],
      ),
    );
    await tester.tap(find.text('Start Cache Reload'));
    await tester.pumpAndSettle();

    expect(find.text('Run Summary'), findsOneWidget);
    expect(find.text('Completed: 2/2'), findsOneWidget);
    expect(find.text('Channels loaded: 7'), findsOneWidget);
    expect(find.text('Bad accounts: Remote playlist'), findsOneWidget);
    expect(find.widgetWithText(ExpansionTile, 'Main account'), findsOneWidget);
    expect(find.text('Expiry date: 14 Apr 27'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Icon &&
            widget.icon == Icons.circle &&
            widget.color == const Color(0xFFF9A825),
      ),
      findsWidgets,
    );
  });

  testWidgets('settings screen renders responsive settings cards', (
    tester,
  ) async {
    await _pumpScreen(tester, DesktopSettingsScreen(api: _api()));

    expect(find.text('Video Players'), findsWidgets);
    expect(find.text('Backup & Restore'), findsWidgets);
    expect(find.text('Internal Web Server'), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav-players')), findsOneWidget);
  });

  testWidgets('settings subsection navigation jumps to its control group', (
    tester,
  ) async {
    await _pumpScreen(tester, DesktopSettingsScreen(api: _api()));

    final control = find.text('Wide View').last;
    final initialTop = tester.getTopLeft(control).dy;
    await tester.tap(
      find.byKey(const ValueKey('settings-nav-sub-players-playback')),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(control).dy, lessThan(initialTop));
  });

  testWidgets('settings search filters sections from the all view', (
    tester,
  ) async {
    await _pumpScreen(tester, DesktopSettingsScreen(api: _api()));

    await tester.enterText(find.byType(TextField).first, 'Backup');
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.upload_file), findsOneWidget);
    expect(find.byType(RadioListTile<String>), findsNothing);
  });

  testWidgets('settings navigation adapts to a narrow window', (tester) async {
    tester.view.physicalSize = const Size(640, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpScreen(tester, DesktopSettingsScreen(api: _api()));

    expect(
      find.byKey(const ValueKey('settings-nav-sub-theme-cache')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings opens in a dismissible dialog with all sections', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showDesktopSettingsDialog(context: context, api: _api()),
              child: const Text('Open settings'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-close')), findsOneWidget);
    expect(find.text('Video Players'), findsWidgets);
    expect(find.text('Internal Web Server'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('settings-close')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-close')), findsNothing);
  });

  testWidgets('logs screen renders app log actions', (tester) async {
    await _pumpScreen(tester, DesktopLogsScreen(api: _api()));

    expect(find.text('UIPTV Logs'), findsOneWidget);
    expect(find.text('Web Logs'), findsOneWidget);
    expect(find.text('Detach'), findsOneWidget);
  });

  testWidgets('about dialog renders runtime metadata', (tester) async {
    await _pumpScreen(tester, DesktopAboutDialog(api: _api()));

    expect(find.text('DESKTOP APP'), findsOneWidget);
    expect(find.text('UIPTV 1.1.5'), findsOneWidget);
    expect(find.text('25 (OpenJDK)'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/icons/uiptv-app.png',
      ),
      findsOneWidget,
    );
  });

  testWidgets('about dialog fits a narrow desktop window', (tester) async {
    tester.view.physicalSize = const Size(640, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpScreen(tester, DesktopAboutDialog(api: _api()));

    expect(find.text('DESKTOP APP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpScreen(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SizedBox.expand(child: screen)),
    ),
  );
  await tester.pumpAndSettle();
}

UiptvApiClient _api() {
  return UiptvApiClient(
    baseUrl: 'http://127.0.0.1:8888',
    bearerToken: 'headless-test-token',
    httpClient: MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/translations') {
        final keys =
            request.url.queryParameters['keys']?.split(',') ?? const [];
        final labels = {for (final key in keys) key: key};
        labels.addAll({
          'autoSettings': 'Settings',
          'autoReloadAccountsCache': 'Reload Accounts Cache',
          'autoStartCacheReload': 'Start Cache Reload',
          'autoRunSummary': 'Run Summary',
          'manageAccountInfoExpireDate': 'Expiry date',
          'reloadSummaryCompleted': 'Completed: {0}/{1}',
          'reloadSummaryChannelsLoaded': 'Channels loaded: {0}',
          'reloadSummaryBadAccounts': 'Bad accounts: {0}',
          'reloadStalkerPortalAccounts': 'Stalker Portal Accounts',
          'autoUiptvLogs': 'UIPTV Logs',
          'autoWebLogs': 'Web Logs',
          'autoDetach': 'Detach',
          'autoAboutUiptvTitle': 'UIPTV {0}',
          'autoAboutUiptvRuntime': '{0} ({1})',
          'configVideoPlayers': 'Video Players',
          'configWideView': 'Wide View',
          'configDatabaseSyncTitle': 'Backup & Restore',
          'configWebServer': 'Internal Web Server',
        });
        return http.Response(jsonEncode(labels), 200);
      }
      if (path == '/api/v1/cache-reloads' ||
          path == '/api/v1/cache-reloads/job-1') {
        return http.Response(
          jsonEncode({
            'jobId': 'job-1',
            'status': 'completed',
            'completed': 2,
            'total': 2,
            'accounts': [
              {
                'dbId': 'account-1',
                'accountName': 'Main account',
                'status': 'done',
                'channelCount': 20,
                'fetchedChannelCount': 7,
                'accountInfo': {
                  'expiryDate': '14 Apr 27',
                  'expiryState': 'warning',
                },
              },
              {
                'dbId': 'remote',
                'accountName': 'Remote playlist',
                'status': 'failed',
                'channelCount': 0,
              },
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/cache-reloads/accounts') {
        return http.Response(
          jsonEncode([
            {
              'dbId': 'account-1',
              'accountName': 'Main account',
              'type': 'STALKER_PORTAL',
              'pinToTop': false,
              'cacheEnabled': true,
              'webPlaybackProxy': false,
            },
            {
              'dbId': 'remote',
              'accountName': 'Remote playlist',
              'type': 'M3U8_URL',
            },
            {
              'dbId': 'local',
              'accountName': 'Local playlist',
              'type': 'M3U8_LOCAL',
            },
          ]),
          200,
        );
      }
      if (path == '/api/v1/settings') {
        return http.Response(
          jsonEncode({
            'playerPath1': '',
            'playerPath2': '',
            'playerPath3': '',
            'defaultPlayerPath': '__embedded_player__',
            'embeddedPlayerPath': '__embedded_player__',
            'webBrowserPlayerPath': '__web_browser_player__',
            'embeddedPlayer': true,
            'wideView': false,
            'resolveChainAndDeepRedirects': false,
            'enableThumbnails': true,
            'showBookmarkAndAccountCounts': false,
            'epgEnabled': true,
            'themeMode': 'system',
            'languageLocale': 'en-US',
            'languageOptions': [
              {'tag': 'en-US', 'name': 'English (United States)'},
            ],
            'uiZoomPercent': 100,
            'uiZoomOptions': [75, 100, 125],
            'cacheExpiryDays': 30,
            'serverPort': '8080',
            'httpsServerPort': '8443',
            'httpsServerEnabled': false,
            'autoRunServerOnStartup': false,
            'webPlaybackProxyEnabled': false,
            'tmdbTokenConfigured': false,
            'filterLockConfigured': false,
            'restartRequired': false,
          }),
          200,
        );
      }
      if (path == '/api/v1/settings/server') {
        return http.Response(
          jsonEncode({
            'running': false,
            'httpUrl': 'http://127.0.0.1:8080',
            'httpsUrl': '',
          }),
          200,
        );
      }
      if (path == '/api/v1/filter-lock') {
        return http.Response(
          jsonEncode({
            'passwordConfigured': false,
            'unlocked': true,
            'unlockWindowMinutes': 10,
            'minimumPasswordLength': 6,
          }),
          200,
        );
      }
      if (path == '/api/v1/filter-lock/filters') {
        return http.Response(
          jsonEncode({
            'filterCategoriesList': '',
            'filterChannelsList': '',
            'restrictionsActive': true,
          }),
          200,
        );
      }
      if (path == '/api/v1/about') {
        return http.Response(
          jsonEncode({
            'version': '1.1.5',
            'javaVersion': '25',
            'vmName': 'OpenJDK',
            'osName': 'macOS',
            'osArch': 'aarch64',
            'projectUrl': 'https://github.com/xixogo5105/uiptv',
            'helpUrl': 'https://github.com/xixogo5105/uiptv/blob/main/GUIDE.md',
            'releaseUrl': 'https://github.com/xixogo5105/uiptv/releases/latest',
          }),
          200,
        );
      }
      if (path == '/api/v1/logs') {
        return http.Response(jsonEncode({'lines': []}), 200);
      }
      return http.Response(jsonEncode({'error': 'Not found'}), 404);
    }),
  );
}
