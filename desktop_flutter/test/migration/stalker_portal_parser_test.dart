import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/stalker_account_parser.dart';
import 'package:test/test.dart';

void main() {
  const parserFactory = StalkerPortalParser.new;
  const portal = 'http://portal.example/c';
  const mac = '00:11:22:33:44:55';
  const serial = 'AABBCCDDEE';
  const device1 = 'AABBCCDDEEFF001122334455667788AA';
  const device2 = 'AABBCCDDEEFF001122334455667788BB';
  const signature =
      'AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899';

  Account account({
    String name = 'portal.example',
    String url = portal,
    String type = 'STALKER_PORTAL',
    String? macAddress,
    String? macAddressList,
    String? serialNumber,
    String? deviceId1,
    String? deviceId2,
    String? signatureValue,
  }) => Account(
    accountName: name,
    dbId: null,
    token: null,
    portalUrl: url,
    action: AccountAction.itv,
    cacheEnabled: true,
    providerSettings: {
      'type': type,
      'macAddress': macAddress,
      'macAddressList': macAddressList,
      'serialNumber': serialNumber,
      'deviceId1': deviceId1,
      'deviceId2': deviceId2,
      'signature': signatureValue,
    },
  );

  group('StalkerPortalParserTest', () {
    for (final type in ['M3U8_URL', 'XTREME_API']) {
      test('groupedMacOnlyImportDoesNotReuseAnotherAccountType_$type', () {
        final existing = account(
          type: type,
          url: 'http://portal.example/playlist.m3u8',
        );
        final store = <String, Account>{existing.accountName: existing};
        final parser = parserFactory(
          findAccount: (name) => store[name],
          saveAccount: (value) => store[value.accountName] = value,
        );

        final imported = parser.parseAndSave(
          'http://portal.example/c\n00:11:22:33:44:55',
          true,
          false,
        );

        expect(imported, hasLength(1));
        expect(imported.single.accountName, 'portal.example(2)');
        expect(imported.single.providerSettings['type'], 'STALKER_PORTAL');
        expect(existing.providerSettings['macAddressList'], isNull);
        expect(existing.providerSettings['type'], type);
        expect(store, hasLength(2));
      });
    }

    test('testParseAndSave', () {
      final saved = <Account>[];
      final parser = parserFactory(
        findAccount: (_) => null,
        saveAccount: saved.add,
      );
      const text = '''
Portal URL: http://mock.portal.one/c/
MAC: 00:1A:79:AA:BB:01
SNcut = ABCDEF1234567
Device ID 1 = 1111111111111111111111111111111111111111111111111111111111111111
Device ID 2 = 2222222222222222222222222222222222222222222222222222222222222222
Signature = 3333333333333333333333333333333333333333333333333333333333333333

Portal URL: http://mock.portal.two/c/
MAC: 00:1A:79:AA:BB:02
SNcut = FEDCBA7654321
Device ID 1 = AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
Device ID 2 = BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
Signature = CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC
''';

      parser.parseAndSave(text, false, false);
      expect(saved, hasLength(2));
      final byMac = {
        for (final value in saved)
          (value.providerSettings['macAddress'] as String).toUpperCase(): value,
      };
      final expected = [
        [
          'http://mock.portal.one/c/',
          '00:1A:79:AA:BB:01',
          'ABCDEF1234567',
          '1111111111111111111111111111111111111111111111111111111111111111',
          '2222222222222222222222222222222222222222222222222222222222222222',
          '3333333333333333333333333333333333333333333333333333333333333333',
        ],
        [
          'http://mock.portal.two/c/',
          '00:1A:79:AA:BB:02',
          'FEDCBA7654321',
          'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
          'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
          'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC',
        ],
      ];
      for (final row in expected) {
        final value = byMac[row[1].toUpperCase()];
        expect(value, isNotNull, reason: row[1]);
        expect(value!.portalUrl, row[0]);
        expect(value.providerSettings['macAddress'], row[1]);
        expect(value.providerSettings['serialNumber'], row[2]);
        expect(value.providerSettings['deviceId1'], row[3]);
        expect(value.providerSettings['deviceId2'], row[4]);
        expect(value.providerSettings['signature'], row[5]);
      }
    });

    test('testGenericDeviceIdDoesNotMatchDeviceId1Or2', () {
      const first = '11111111111111111111111111111111';
      const second = '22222222222222222222222222222222';
      final saved = <Account>[];
      parserFactory(
        findAccount: (_) => null,
        saveAccount: saved.add,
      ).parseAndSave(
        '$portal\n00:1A:79:AA:BB:CC\nDevice ID 1: $first\nDevice ID 2: $second\n',
        false,
        false,
      );
      expect(saved, hasLength(1));
      expect(saved.single.providerSettings['deviceId1'], first);
      expect(saved.single.providerSettings['deviceId2'], second);
    });

    test('testDevice1AndDevice2ShortFormatWithoutIdWord', () {
      const first =
          'F6B39683C6851BCD12536C8EB878F5EB11DF87CE3AAB52B27992793B54A82AFE';
      const second =
          '24C9B55F6DDDB5305A7DD81F8DCF1335FF578357BA2775E58994DAFA2E1F609A';
      final saved = <Account>[];
      parserFactory(
        findAccount: (_) => null,
        saveAccount: saved.add,
      ).parseAndSave(
        '$portal\n00:1A:79:AA:BB:CC\nDevice1 = $first\nDevice2 = $second\n',
        false,
        false,
      );
      expect(saved, hasLength(1));
      expect(saved.single.providerSettings['deviceId1'], first);
      expect(saved.single.providerSettings['deviceId2'], second);
    });

    for (final keyword in ['Device ID', 'Device', 'ID']) {
      test('testGenericDeviceIdKeywordPopulatesBothDeviceIds_$keyword', () {
        const value =
            'E18F48B48882B72D1CDD92530D8E1F7AEB0C6378B1C1FBEDC169F9A4D4CECA53';
        final saved = <Account>[];
        parserFactory(
          findAccount: (_) => null,
          saveAccount: saved.add,
        ).parseAndSave(
          '$portal\n00:1A:79:AA:BB:CC\n$keyword: $value\n',
          false,
          false,
        );
        expect(saved, hasLength(1));
        expect(saved.single.providerSettings['deviceId1'], value);
        expect(saved.single.providerSettings['deviceId2'], value);
      });
    }

    test('helperMethods_groupMacs_andDetectExtraParams', () {
      final existing = account(macAddress: mac, macAddressList: mac);
      final parser = parserFactory(
        findAccount: (name) => name == 'portal.example' ? existing : null,
        saveAccount: (_) {},
      );
      parser.appendMacAddress(existing, '00:11:22:33:44:66');
      expect(existing.providerSettings['macAddressList'], contains(mac));
      expect(
        existing.providerSettings['macAddressList'],
        contains('00:11:22:33:44:66'),
      );

      final simple = account(macAddress: '00:11:22:33:44:66');
      final grouped = <String, Account>{};
      final created = <Account>[];
      parser.saveGroupedAccount(simple, grouped, created, <String>{});
      expect(grouped, hasLength(1));
      expect(created, isEmpty);
      expect(
        grouped['portal.example']?.providerSettings['macAddressList'],
        '$mac,00:11:22:33:44:66',
      );

      final metadata = account();
      parser.applyLineMetadata(metadata, 'POST');
      parser.applyLineMetadata(metadata, 'Europe/Paris');
      expect(metadata.providerSettings['httpMethod'], 'POST');
      expect(metadata.providerSettings['timezone'], 'Europe/Paris');
      expect(parser.detectTimezone('timezone Europe/Paris'), 'Europe/Paris');
    });

    test('groupedImportReusesExistingExtraParamAccountWhenIdentityMatches', () {
      final existing = account(
        name: 'portal.example(1)',
        macAddress: mac,
        macAddressList: mac,
        serialNumber: serial,
        deviceId1: device1,
        deviceId2: device2,
        signatureValue: signature,
      );
      final saved = <Account>[];
      const text =
          '''
$portal
00:11:22:33:44:66
serial: $serial
device id 1: $device1
device id 2: $device2
signature: $signature
''';
      parserFactory(
        findAccount: (name) => name == 'portal.example(1)' ? existing : null,
        saveAccount: saved.add,
      ).parseAndSave(text, true, false);
      expect(saved, hasLength(1));
      expect(saved.single, same(existing));
      expect(
        existing.providerSettings['macAddressList'],
        '$mac,00:11:22:33:44:66',
      );
    });

    test('groupedImportWithoutExtraParamsCreatesSeparateMacOnlyAccount', () {
      final existing = account(
        name: 'portal.example(1)',
        macAddress: mac,
        macAddressList: mac,
        serialNumber: serial,
        deviceId1: device1,
        deviceId2: device2,
        signatureValue: signature,
      );
      final saved = <Account>[];
      parserFactory(
        findAccount: (name) => name == 'portal.example(1)' ? existing : null,
        saveAccount: saved.add,
      ).parseAndSave(
        '$portal\n00:11:22:33:44:66\n00:11:22:33:44:77\n',
        true,
        false,
      );
      expect(saved, hasLength(1));
      final plain = saved.single;
      expect(plain, isNot(same(existing)));
      expect(plain.accountName, 'portal.example');
      expect(
        plain.providerSettings['macAddressList'],
        '00:11:22:33:44:66,00:11:22:33:44:77',
      );
      expect(plain.providerSettings['serialNumber'], isNull);
      expect(plain.providerSettings['deviceId1'], isNull);
      expect(plain.providerSettings['deviceId2'], isNull);
      expect(plain.providerSettings['signature'], isNull);
    });

    test('groupedImportCreatesSeparateMacOnlyAccountAlongsideExtraParamAccountInSameBatch', () {
      final saved = <Account>[];
      final text =
          '''
$portal
00:11:22:33:44:55
serial: $serial
device id 1: $device1
device id 2: $device2
signature: $signature
00:11:22:33:44:66
00:11:22:33:44:77
''';
      parserFactory(
        findAccount: (_) => null,
        saveAccount: saved.add,
      ).parseAndSave(text, true, false);
      expect(saved, hasLength(2));
      final extra = saved.singleWhere(
        (value) => value.providerSettings['serialNumber'] == serial,
      );
      expect(extra.providerSettings['macAddressList'], mac);
      final plain = saved.singleWhere(
        (value) => value.providerSettings['serialNumber'] == null,
      );
      expect(plain.accountName, 'portal.example(2)');
      expect(
        plain.providerSettings['macAddressList'],
        '00:11:22:33:44:66,00:11:22:33:44:77',
      );
    });
  });
}
