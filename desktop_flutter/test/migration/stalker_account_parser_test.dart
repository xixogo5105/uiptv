import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/stalker_account_parser.dart';
import 'package:test/test.dart';

void main() {
  group('StalkerAttributeParserDefaultMethodsTest', () {
    const parser = StalkerAttributeParser();

    test('lineContainsKeyword_usesNormalizedCaseInsensitiveMatching', () {
      expect(
        parser.lineContainsKeyword('ＭＡＣ Address Present', ['mac']),
        isTrue,
      );
      expect(
        parser.lineContainsKeyword('Device serial number', [
          'serial',
          'signature',
        ]),
        isTrue,
      );
    });

    test('extractHexValueFromLine_returnsLastMeaningfulHexToken', () {
      expect(
        parser.extractHexValueFromLine('MAC => 12345 AABBCCDDEEFF'),
        'AABBCCDDEEFF',
      );
      expect(
        parser.extractHexValueFromLine('noise abcdef12\u0007'),
        'abcdef12',
      );
      expect(parser.extractHexValueFromLine('MAC => xx-yy'), isNull);
    });
  });

  group('StalkerPortalParserDeviceIdTest', () {
    const parser = StalkerAccountParser();
    const mac1 = '02:00:00:00:00:00';
    const mac2 = '02:00:00:00:00:01';
    const portal = 'http://provider.invalid/stalker_portal/c/';
    final device1 = '0123456789ABCDEF' * 4;
    final device2 = 'FEDCBA9876543210' * 4;

    test(
      'testDeviceId1Slash2StillCreatesSeparateAccountWhenExtraParamsExist',
      () {
        final saved = <Account>[];

        parser.parseAndSave(
          '$portal\n$mac1\n$mac2\nDEVICE ID 1/2 : $device1\n',
          groupAccounts: true,
          findAccount: (_) => null,
          saveAccount: saved.add,
        );

        expect(saved, hasLength(2));
        final simple = saved.singleWhere(
          (account) => account.providerSettings['macAddress'] == mac1,
        );
        expect(simple.providerSettings['macAddressList'], mac1);
        expect(simple.providerSettings['deviceId1'], isNull);
        expect(simple.providerSettings['deviceId2'], isNull);
        final extra = saved.singleWhere(
          (account) => account.providerSettings['macAddress'] == mac2,
        );
        expect(extra.providerSettings['macAddressList'], mac2);
        expect(extra.providerSettings['deviceId1'], device1);
        expect(extra.providerSettings['deviceId2'], device1);
      },
    );

    test(
      'testMatchingExtraParamAccountsGroupMacsIntoSingleSeparateAccount',
      () {
        const serial = 'ABCDEF123456';
        final signature = 'A' * 64;
        final attributes =
            'SN: $serial\n'
            'DEVICE ID 1 : $device1\n'
            'DEVICE ID 2 : $device2\n'
            'SIGNATURE : $signature\n';
        final saved = <Account>[];

        parser.parseAndSave(
          '$portal\n$mac1\n$attributes$mac2\n$attributes',
          groupAccounts: true,
          findAccount: (_) => null,
          saveAccount: saved.add,
        );

        expect(saved, hasLength(1));
        final settings = saved.single.providerSettings;
        expect(settings['macAddressList'], '$mac1,$mac2');
        expect(settings['serialNumber'], serial);
        expect(settings['deviceId1'], device1);
        expect(settings['deviceId2'], device2);
        expect(settings['signature'], signature);
      },
    );
  });
}
