import 'dart:convert';

import 'package:desktop_flutter/backend/epg_settings_http.dart';
import 'package:test/test.dart';

void main() {
  group('EpgSettingsApiTest', () {
    test('configReportsDefaultOffAndNeverExposesSourceOrMappings', () {
      var enabled = false;
      const source = '/private/account-guide.xml.gz';
      const mappings = '{"private":{}}';
      final handler = DesktopEpgSettingsHttpHandler(
        readConfiguration: () => (
          enabled: enabled,
          globalSource: source,
          legacyMappingsJson: mappings,
        ),
        writeEnabled: (value) => enabled = value,
      );

      var response = handler.handle(method: 'GET', path: '/config');
      var json = jsonDecode(response.body) as Map<String, dynamic>;
      expect(json['epgEnabled'], isFalse);

      enabled = true;
      response = handler.handle(method: 'GET', path: '/config');
      json = jsonDecode(response.body) as Map<String, dynamic>;
      expect(json['epgEnabled'], isTrue);
      expect(json.containsKey('globalEpgSource'), isFalse);
      expect(json.containsKey('epgMappingsJson'), isFalse);
      expect(response.body.contains('private'), isFalse);
    });

    test('webConfigCannotChangeTheDesktopEpgSetting', () {
      var enabled = false;
      final handler = DesktopEpgSettingsHttpHandler(
        readConfiguration: () => (
          enabled: enabled,
          globalSource: '/private/guide.xml',
          legacyMappingsJson: '{}',
        ),
        writeEnabled: (value) => enabled = value,
      );

      for (final initial in [false, true]) {
        enabled = initial;
        handler.handle(
          method: 'POST',
          path: '/config',
          body: jsonEncode({'epgEnabled': !initial}),
        );
        expect(enabled, initial);

        final read = handler.handle(method: 'GET', path: '/config');
        final json = jsonDecode(read.body) as Map<String, dynamic>;
        expect(json['epgEnabled'], initial);
        expect(read.headers['Cache-Control'], 'no-store');
      }
    });
  });
}
