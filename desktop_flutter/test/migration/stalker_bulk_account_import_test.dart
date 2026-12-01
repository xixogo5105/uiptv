import 'package:desktop_flutter/backend/stalker_bulk_account_import.dart';
import 'package:test/test.dart';

void main() {
  group('TextParserServiceIntegrationTest', () {
    test(
      'saveBulkAccounts_stalkerGroupingSeparatesMacOnlyAndExtraParamAccounts',
      () {
        const url = 'http://portal.example/c';
        const serialA = 'AABBCCDDEE';
        const device1A = 'AABBCCDDEEFF001122334455667788AA';
        const device2A = 'AABBCCDDEEFF001122334455667788BB';
        const signatureA =
            'AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899';
        const serialB = '1122334455';
        const device1B = '11223344556677889900AABBCCDDEEFF';
        const device2B = 'FFEEDDCCBBAA00998877665544332211';
        const signatureB =
            '99887766554433221100FFEEDDCCBBAA99887766554433221100FFEEDDCCBBAA';
        final store = <ImportedStalkerAccount>[];
        final importer = StalkerBulkAccountImporter();

        final initialImport = [
          _block(url, ['00:11:22:33:44:10', '00:11:22:33:44:11']),
          _block(url, [
            '00:11:22:33:44:20',
            'serial: $serialA',
            'device id 1: $device1A',
            'device id 2: $device2A',
            'signature: $signatureA',
          ]),
          _block(url, [
            '00:11:22:33:44:21',
            'serial: $serialA',
            'device id 1: $device1A',
            'device id 2: $device2A',
            'signature: $signatureA',
          ]),
          _block(url, [
            '00:11:22:33:44:30',
            'serial: $serialB',
            'device id 1: $device1B',
            'device id 2: $device2B',
            'signature: $signatureB',
          ]),
        ].join('\n');

        final created = _import(importer, store, initialImport);
        expect(created, hasLength(3));

        final followUpImport = [
          _block(url, ['00:11:22:33:44:12', '00:11:22:33:44:13']),
          _block(url, [
            '00:11:22:33:44:22',
            'serial: $serialA',
            'device id 1: $device1A',
            'device id 2: $device2A',
            'signature: $signatureA',
          ]),
          _block(url, [
            '00:11:22:33:44:31',
            'serial: $serialB',
            'device id 1: $device1B',
            'device id 2: $device2B',
            'signature: $signatureB',
          ]),
        ].join('\n');

        final updated = _import(importer, store, followUpImport);
        expect(updated, hasLength(3));
        final accounts = [
          ...store,
        ]..sort((left, right) => left.accountName.compareTo(right.accountName));
        expect(accounts, hasLength(3));
        expect(accounts.map((account) => account.accountName).toList(), [
          'portal.example',
          'portal.example(2)',
          'portal.example(3)',
        ]);

        final macOnly = accounts.singleWhere(
          (account) => account.serialNumber == null,
        );
        _expectMacs(macOnly.macAddressList, [
          '00:11:22:33:44:10',
          '00:11:22:33:44:11',
          '00:11:22:33:44:12',
          '00:11:22:33:44:13',
        ]);
        expect(macOnly.deviceId1, isNull);
        expect(macOnly.deviceId2, isNull);
        expect(macOnly.signature, isNull);

        final extraA = accounts.singleWhere(
          (account) => account.serialNumber == serialA,
        );
        _expectMacs(extraA.macAddressList, [
          '00:11:22:33:44:20',
          '00:11:22:33:44:21',
          '00:11:22:33:44:22',
        ]);
        expect(extraA.deviceId1, device1A);
        expect(extraA.deviceId2, device2A);
        expect(extraA.signature, signatureA);

        final extraB = accounts.singleWhere(
          (account) => account.serialNumber == serialB,
        );
        _expectMacs(extraB.macAddressList, [
          '00:11:22:33:44:30',
          '00:11:22:33:44:31',
        ]);
        expect(extraB.deviceId1, device1B);
        expect(extraB.deviceId2, device2B);
        expect(extraB.signature, signatureB);
        expect(macOnly.accountName, isNotNull);
        expect(extraA.accountName, isNotNull);
        expect(extraB.accountName, isNotNull);
      },
    );

    test('saveBulkAccounts_stalkerSingleValidAccountKeepsBaseName', () {
      const input = '''http://single.portal.example/c
00:11:22:33:44:55
serial: AABBCCDDEE
device id 1: AABBCCDDEEFF001122334455667788AA
signature: AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899
''';
      final store = <ImportedStalkerAccount>[];

      final created = _import(StalkerBulkAccountImporter(), store, input);

      expect(created, hasLength(1));
      expect(created.first.accountName, 'single.portal.example');
    });

    test('saveBulkAccounts_stalkerMacOnlyGroupingSkipsDeviceBoundBaseName', () {
      const url = 'http://mixed.portal.example/c';
      final input = [
        _block(url, [
          '00:11:22:33:44:10',
          'serial: AABBCCDDEE',
          'device id 1: AABBCCDDEEFF001122334455667788AA',
        ]),
        _block(url, ['00:11:22:33:44:20']),
      ].join('\n');
      final store = <ImportedStalkerAccount>[];
      final importer = StalkerBulkAccountImporter();

      final firstImport = _import(importer, store, input);
      expect(firstImport, hasLength(2));
      final deviceBound = _find(store, 'mixed.portal.example');
      final macOnly = _find(store, 'mixed.portal.example(2)');
      expect(deviceBound, isNotNull);
      expect(deviceBound!.serialNumber, isNotNull);
      expect(macOnly, isNotNull);
      expect(macOnly!.serialNumber, isNull);
      expect(macOnly.macAddressList, '00:11:22:33:44:20');

      _import(importer, store, _block(url, ['00:11:22:33:44:21']));

      expect(deviceBound.macAddressList, '00:11:22:33:44:10');
      final reloadedMacOnly = _find(store, 'mixed.portal.example(2)');
      expect(
        reloadedMacOnly!.macAddressList,
        '00:11:22:33:44:20,00:11:22:33:44:21',
      );
    });
  });
}

String _block(String url, List<String> lines) => '$url\n${lines.join('\n')}\n';

List<ImportedStalkerAccount> _import(
  StalkerBulkAccountImporter importer,
  List<ImportedStalkerAccount> store,
  String input,
) => importer.saveBulkAccounts(
  input,
  groupAccounts: true,
  replaceExisting: false,
  findAccount: (name) => _find(store, name),
  saveAccount: (account) {
    final index = store.indexWhere(
      (item) => item.accountName == account.accountName,
    );
    if (index < 0) {
      store.add(account);
    } else {
      store[index] = account;
    }
  },
);

ImportedStalkerAccount? _find(List<ImportedStalkerAccount> store, String name) {
  for (final account in store) {
    if (account.accountName == name) return account;
  }
  return null;
}

void _expectMacs(String actual, List<String> expected) {
  final sortedActual = actual.split(',')..sort();
  final sortedExpected = [...expected]..sort();
  expect(sortedActual, sortedExpected);
}
