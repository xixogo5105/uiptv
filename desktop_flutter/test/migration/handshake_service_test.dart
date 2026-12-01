import 'dart:convert';

import 'package:desktop_flutter/backend/handshake_profile.dart';
import 'package:test/test.dart';

void main() {
  const service = HandshakeProfileReader();

  group('HandshakeServiceTest', () {
    test('parseJasonToken_returnsTokenWhenPresent', () {
      const json = '''
{
  "js": {
    "token": "abc123token"
  }
}
''';
      expect(service.parseJasonToken(json), 'abc123token');
    });

    test('profileAndAccountInfoHelpers_mapPortalFieldsAndPasswords', () {
      final info = HandshakeAccountInfo();
      final profile = jsonEncode({
        'js': {
          'blocked': 'yes',
          'tariff_plan_id': 'plan-1',
          'tariff_name': 'Premium',
          'default_timezone': 'Europe/London',
          'expire_billing_date': '2026-05-13 10:15:00',
          'allowed_stb_types': ['MAG540'],
          'allowed_stb_types_for_local_recording': ['MAG540'],
          'pass': 'secret',
        },
      });

      expect(service.applyProfileDetails(info, profile), isTrue);
      expect(info.accountStatus, HandshakeAccountStatus.suspended);
      expect(info.tariffName, 'Premium');
      expect(info.tariffPlan, 'plan-1');
      expect(info.defaultTimezone, 'Europe/London');
      expect(info.expireDate, '2026-05-13 10:15:00');
      expect(info.allowedStbTypesJson, '["MAG540"]');
      expect(info.preferredStbType, 'MAG540');
      expect(info.passHash, startsWith(r'pbkdf2_sha256$'));

      const accountInfo = '''
{
  "account_info": {
    "balance": "12.50",
    "tariff_name": "Basic",
    "tariff_plan": "plan-2",
    "timezone": "UTC",
    "end_date": "May 13, 2026, 4:30 PM",
    "password": "account-secret"
  }
}
''';
      expect(service.applyAccountInfoDetails(info, accountInfo), isTrue);
      expect(info.accountBalance, '12.50');
      expect(info.tariffName, 'Basic');
      expect(info.tariffPlan, 'plan-2');
      expect(info.defaultTimezone, 'UTC');
      expect(info.expireDate, '2026-05-13 16:30:00');
      expect(info.passwordHash, startsWith(r'pbkdf2_sha256$'));
    });

    test('parsingAndSelectionHelpers_coverFallbacks', () {
      expect(service.parseJasonToken('{"js":{"token":""}}'), '');
      expect(
        service.normalizeAccountInfoExpiry('2026/05/13'),
        '2026-05-13 00:00:00',
      );
      expect(
        service.normalizeAccountInfoExpiry('05/13/2026'),
        '2026-05-13 00:00:00',
      );
      expect(service.normalizeAccountInfoExpiry('not a date'), '');
      expect(service.resolveExtendAt('1778688000'), '2026-05-13 16:00:00');
      expect(service.resolveExtendAt('0'), '');
      expect(service.resolveExtendAt('bad'), '');

      expect(service.deriveAccountStatus({}), HandshakeAccountStatus.active);
      expect(service.isTruthy('true'), isTrue);
      expect(service.isTruthy('no'), isFalse);
      expect(service.selectPreferredStbType('["MAG250","MAG540"]'), '');
      expect(service.selectPreferredStbType('["MAG540"]'), 'MAG540');
      expect(service.selectPreferredStbType('bad'), '');
      expect(service.allowedContainsMag250('["MAG250"]'), isTrue);
      expect(service.allowedContainsMag250('["MAG540"]'), isFalse);
      expect(service.firstAllowedStbType('["MAG540"]', 'MAG250'), 'MAG540');
      expect(service.firstAllowedStbType('bad', 'MAG250'), 'MAG250');
      expect(service.normalizeArray(const []), '');
      expect(service.normalizeArray(const ['A']), '["A"]');
      expect(service.firstNonBlank(['', 'first']), 'first');
      expect(service.firstNonBlank(null), '');
    });

    test('passwordHelpers_verifyAndRejectMalformedHashes', () {
      final hash = service.hashPassword('secret');
      expect(service.verifyPassword('secret', hash), isTrue);
      expect(service.verifyPassword('wrong', hash), isFalse);
      expect(service.verifyPassword('secret', 'bad'), isFalse);
      expect(service.verifyPassword('', hash), isFalse);
      expect(service.slowEquals(const [1, 2], const [1, 2]), isTrue);
      expect(service.slowEquals(const [1, 2], const [1, 3]), isFalse);
      expect(service.slowEquals(null, const [1]), isFalse);
    });
  });
}
