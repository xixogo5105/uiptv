import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/app/uiptv_desktop_app.dart';
import 'package:desktop_flutter/screens/desktop_account_editor.dart';

void main() {
  testWidgets('account editor creates a provider account at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(380, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var savedAccount = <String, dynamic>{};
    final api = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:8888',
      bearerToken: 'test-token',
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/accounts');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['accountName'], 'Adaptive playlist');
        expect(body['type'], 'M3U8_URL');
        expect(body['m3u8Path'], 'https://playlist.example/list.m3u');
        return http.Response(
          jsonEncode({
            'dbId': 'created-row',
            'accountName': 'Adaptive playlist',
            'type': 'M3U8_URL',
          }),
          201,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopAccountEditor(
            api: api,
            translations: const {},
            onSaved: (account) => savedAccount = account,
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.text('Account name'), findsOneWidget);
    expect(find.byKey(const ValueKey('verify-mac-addresses')), findsNothing);
    expect(
      tester.getCenter(find.byTooltip('Close')).dx,
      greaterThan(tester.getCenter(find.text('Save')).dx),
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('account-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M3U8 URL').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('account-accountName')),
      'Adaptive playlist',
    );
    await tester.enterText(
      find.byKey(const ValueKey('account-m3u8Path')),
      'https://playlist.example/list.m3u',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(savedAccount['dbId'], 'created-row');
    expect(tester.takeException(), isNull);
  });

  testWidgets('only local playlists offer a file browser', (tester) async {
    final api = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:8888',
      bearerToken: 'test-token',
      httpClient: MockClient((_) async => http.Response('', 500)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopAccountEditor(
            api: api,
            translations: const {'autoBrowse': 'Browse for a playlist'},
            onSaved: (_) {},
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.byTooltip('Browse for a playlist'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('account-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M3U8 LOCAL').last);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Browse for a playlist'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-m3u8Path')), findsOneWidget);
  });

  testWidgets('account editor uses the Material switch theme on macOS', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final api = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:8888',
      bearerToken: 'test-token',
      httpClient: MockClient((_) async => http.Response('', 500)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUiptvTheme(Brightness.dark),
        home: Scaffold(
          body: DesktopAccountEditor(
            api: api,
            translations: const {},
            onSaved: (_) {},
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.byType(Switch), findsNWidgets(5));
    expect(find.byType(CupertinoSwitch), findsNothing);
    final switchTheme = Theme.of(tester.element(find.byType(Switch).first))
        .switchTheme;
    expect(
      switchTheme.trackColor!.resolve({WidgetState.selected}),
      const Color(0xFF8AA8FF),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing the managed account reloads its details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(760, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final loadedAccountIds = <String>[];
    var macVerificationRequested = false;
    final api = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:8888',
      bearerToken: 'test-token',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/verify-mac')) {
          macVerificationRequested = true;
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {'macAddress': '00:11:22:33:44:55'});
          return http.Response(
            jsonEncode({
              'macAddress': '00:11:22:33:44:55',
              'valid': true,
              'expiryDate': '2027-04-14',
              'status': 'active',
            }),
            200,
          );
        }
        final accountId = request.url.path.split('/').last;
        loadedAccountIds.add(accountId);
        return http.Response(
          jsonEncode({
            'dbId': accountId,
            'accountName': 'Account $accountId',
            'type': 'STALKER_PORTAL',
            'url': 'https://$accountId.example/portal',
            'macAddress': '00:11:22:33:44:55',
            'macAddressList': '00:11:22:33:44:55',
          }),
          200,
        );
      }),
    );
    var selectedAccountId = 'first';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                Expanded(
                  child: DesktopAccountEditor(
                    key: ValueKey(selectedAccountId),
                    api: api,
                    translations: const {},
                    accountId: selectedAccountId,
                    onSaved: (_) {},
                    onCancel: () {},
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    selectedAccountId = 'second';
                  }),
                  child: const Text('Select second account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('account-accountName')),
          )
          .controller
          ?.text,
      'Account first',
    );
    expect(find.byKey(const ValueKey('verify-mac-addresses')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('verify-mac-addresses')));
    await tester.pumpAndSettle();
    expect(macVerificationRequested, isTrue);
    expect(find.text('Valid'), findsOneWidget);
    expect(find.textContaining('2027-04-14'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select second account'));
    await tester.pumpAndSettle();

    expect(loadedAccountIds, ['first', 'second']);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('account-accountName')),
          )
          .controller
          ?.text,
      'Account second',
    );
    expect(tester.takeException(), isNull);
  });
}
