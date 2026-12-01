import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_lan_access_service.dart';
import 'package:test/test.dart';

void main() {
  test(
    'LAN access key persists only its salt and hash and can be revoked',
    () async {
      final directory = await Directory.systemTemp.createTemp('uiptv-lan-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/lan-access.json');
      final settings = DesktopLanAccessService(preferencesFile: file);

      expect(settings.isEnabled, isFalse);
      expect(settings.isAuthorized('invalid'), isFalse);
      final key = settings.enableAndCreateAccessKey();
      expect(key, hasLength(43));
      expect(settings.isEnabled, isTrue);
      expect(settings.isAuthorized(key), isTrue);

      final persisted = file.readAsStringSync();
      expect(persisted, isNot(contains(key)));
      final fields = jsonDecode(persisted) as Map<String, dynamic>;
      expect(
        fields.keys,
        containsAll([
          'lanAccessEnabled',
          'lanAccessKeySalt',
          'lanAccessKeyHash',
        ]),
      );
      if (!Platform.isWindows) {
        expect(file.statSync().mode & 0x1ff, 0x180);
        expect(directory.statSync().mode & 0x1ff, 0x1c0);
      }

      final reopened = DesktopLanAccessService(preferencesFile: file);
      expect(reopened.isEnabled, isTrue);
      expect(reopened.isAuthorized(key), isTrue);
      reopened.disable();
      expect(reopened.isEnabled, isFalse);
      expect(reopened.isAuthorized(key), isFalse);
    },
  );

  test('malformed LAN preferences fail closed', () async {
    final directory = await Directory.systemTemp.createTemp('uiptv-lan-bad-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/lan-access.json')
      ..writeAsStringSync('{broken');
    final settings = DesktopLanAccessService(preferencesFile: file);
    expect(settings.isEnabled, isFalse);
    expect(settings.isAuthorized('A' * 43), isFalse);
  });
}
