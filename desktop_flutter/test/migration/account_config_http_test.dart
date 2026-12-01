import 'dart:convert';

import 'package:desktop_flutter/backend/account_config_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpAccountAndConfigJsonServerTest', () {
    test('accountServer_returnsPersistedAccountsAsJson', () {
      final handler = AccountJsonHttpHandler(
        listAccounts: () => const [
          {'accountName': 'acc-one', 'webPlaybackProxy': '0'},
          {'accountName': 'acc-two', 'webPlaybackProxy': '1'},
        ],
      );

      final response = handler.handle(method: 'GET');

      expect(response.statusCode, 200);
      expect(response.headers['Content-Type'], contains('application/json'));
      final accounts = jsonDecode(response.body) as List<dynamic>;
      expect(accounts, hasLength(2));
      expect(accounts[0]['accountName'], 'acc-one');
      expect(accounts[1]['accountName'], 'acc-two');
      expect(accounts[1]['webPlaybackProxy'], '1');
    });

    test('configServer_returnsTheThreeStateThemeSelection', () {
      final stored = <String, Object?>{};
      final handler = _configHandler(stored);

      for (final mode in ['light', 'dark', 'system']) {
        stored['themeMode'] = mode;
        final response = handler.handle(method: 'GET');

        expect(response.statusCode, 200);
        expect((jsonDecode(response.body) as Map)['themeMode'], mode);
      }
    });

    test('configServer_rejectsAThemeWrite', () {
      final stored = <String, Object?>{'themeMode': 'dark'};
      final handler = _configHandler(stored);

      final response = handler.handle(
        method: 'POST',
        body: jsonEncode({'themeMode': 'light'}),
      );

      expect(response.statusCode, 405);
      expect(stored['themeMode'], 'dark');
    });

    test('configServer_returnsThumbnailFlagFromConfiguration', () {
      final handler = _configHandler({
        'themeMode': 'light',
        'enableThumbnails': true,
        'webPlaybackProxyEnabled': true,
      });

      final response = handler.handle(method: 'GET');

      expect(response.statusCode, 200);
      final configuration = jsonDecode(response.body) as Map<String, dynamic>;
      expect(configuration['enableThumbnails'], isTrue);
      expect(configuration['webPlaybackProxyEnabled'], isTrue);
    });
  });
}

ConfigJsonHttpHandler _configHandler(Map<String, Object?> stored) =>
    ConfigJsonHttpHandler(
      readConfiguration: () => Map<String, Object?>.of(stored),
      saveConfiguration: (configuration) => stored.addAll(configuration),
    );
