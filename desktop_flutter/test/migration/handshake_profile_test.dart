import 'package:desktop_flutter/backend/handshake_profile.dart';
import 'package:test/test.dart';

void main() {
  const reader = HandshakeProfileReader();

  group('HandshakeServiceProfileInferenceTest', () {
    test('deriveAccountStatus_activeWhenStatusZeroAndNotBlocked', () {
      expect(
        reader.deriveAccountStatus({'status': 0, 'blocked': '0'}),
        HandshakeAccountStatus.active,
      );
    });

    test('deriveAccountStatus_suspendedWhenBlocked', () {
      expect(
        reader.deriveAccountStatus({'status': 0, 'blocked': '1'}),
        HandshakeAccountStatus.suspended,
      );
    });

    test('deriveAccountStatus_activeWhenNotBlockedEvenIfStatusNonZero', () {
      expect(
        reader.deriveAccountStatus({'status': 2, 'blocked': '0'}),
        HandshakeAccountStatus.active,
      );
    });

    test('deriveExpiryDate_prefersTariffExpiredDate', () {
      expect(
        reader.deriveExpiryDate({
          'tariff_expired_date': '2027-02-16 00:00:00',
          'expire_billing_date': '0000-00-00 00:00:00',
          'extend_at': '1773074900',
        }),
        '2027-02-16 00:00:00',
      );
    });

    test('deriveExpiryDate_fallsBackToExtendAt', () {
      expect(
        reader.deriveExpiryDate({
          'tariff_expired_date': null,
          'expire_billing_date': '0000-00-00 00:00:00',
          'extend_at': '1700000000',
        }),
        '2023-11-14 22:13:20',
      );
    });

    test('applyAccountInfoDetails_overridesExistingExpiryWithEndDate', () {
      final info = HandshakeAccountInfo()..expireDate = '2026-08-31 00:00:00';
      expect(
        reader.applyAccountInfoDetails(
          info,
          '{"js":{"end_date":"2027-04-09"}}',
        ),
        isTrue,
      );
      expect(info.expireDate, '2027-04-09 00:00:00');
    });

    test(
      'applyAllowedStbTypes_setsPreferredWhenMag250MissingAndClearsWhenPresent',
      () {
        final info = HandshakeAccountInfo();
        expect(
          reader.applyAllowedStbTypes(info, {
            'allowed_stb_types': ['mag270', 'mag275'],
          }),
          isTrue,
        );
        expect(info.preferredStbType, 'mag270');
        expect(info.allowedStbTypesJson, isNotNull);

        expect(
          reader.applyAllowedStbTypes(info, {
            'allowed_stb_types': ['mag250', 'mag275'],
          }),
          isTrue,
        );
        expect(
          info.preferredStbType == null || info.preferredStbType!.isEmpty,
          isTrue,
        );
      },
    );

    test('applyPasswordHashes_hashesAndVerifies', () {
      final info = HandshakeAccountInfo();
      expect(
        reader.applyPasswordHashes(info, {
          'pass': 'pass1',
          'parent_password': 'parent1',
          'password': 'login1',
          'settings_password': 'settings1',
          'account_page_by_password': 'page1',
        }),
        isTrue,
      );
      expect(reader.verifyPassword('pass1', info.passHash), isTrue);
      expect(reader.verifyPassword('parent1', info.parentPasswordHash), isTrue);
      expect(reader.verifyPassword('login1', info.passwordHash), isTrue);
      expect(
        reader.verifyPassword('settings1', info.settingsPasswordHash),
        isTrue,
      );
      expect(
        reader.verifyPassword('page1', info.accountPagePasswordHash),
        isTrue,
      );
      expect(reader.verifyPassword('wrong', info.passHash), isFalse);
    });

    test('applyProfileDetails_storesRawProfileJson', () {
      final info = HandshakeAccountInfo();
      const rawJson = '{"js":{"id":"3956661","blocked":"0"}}';
      expect(reader.applyProfileDetails(info, rawJson), isTrue);
      expect(info.profileJson, rawJson);
    });
  });
}
