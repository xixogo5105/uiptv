import 'dart:convert';

import 'package:desktop_flutter/backend/lan_access_policy.dart';
import 'package:test/test.dart';

void main() {
  const pairingKey = 'correct-key';
  const client = '192.168.1.51';
  var now = 1000000;

  LanAccessPolicy policy({bool enabled = true}) => LanAccessPolicy(
    isEnabled: () => enabled,
    isPairingKeyAuthorized: (key) => key == pairingKey,
    nowMilliseconds: () => now,
  );

  LanAccessRequest request({
    String remoteAddress = client,
    bool secure = true,
    String path = '/accounts',
    String? authorization,
  }) => (
    remoteAddress: remoteAddress,
    secure: secure,
    path: path,
    authorization: authorization,
  );

  String basic(String credentials) =>
      'Basic ${base64Encode(utf8.encode(credentials))}';

  setUp(() {
    now = 1000000;
  });

  group('LanAccessAuthenticationFilterTest', () {
    test('allowsLoopbackRequestsWithoutLanCredentials', () {
      final result = policy(enabled: false)
          .authorize(request(remoteAddress: '127.0.0.1', authorization: null));
      expect(result.allowed, isTrue);
      expect(result.statusCode, isNull);
    });

    test('rejectsCleartextLanRequestsEvenWhenLanAccessIsEnabled', () {
      final result = policy().authorize(request(secure: false));
      expect(result.allowed, isFalse);
      expect(result.statusCode, 403);
    });

    test('requiresThePairingKeyForSecureLanRequests', () {
      final result = policy().authorize(
        request(authorization: basic('uiptv:correct-key')),
      );
      expect(result.allowed, isTrue);
      expect(result.statusCode, isNull);
    });

    test('challengesForMissingOrInvalidLanKey', () {
      final result = policy().authorize(request(authorization: null));
      expect(result.allowed, isFalse);
      expect(
        result.authenticateChallenge,
        'Basic realm="UIPTV LAN", charset="UTF-8"',
      );
      expect(result.statusCode, 401);
    });

    test('rateLimitsRepeatedInvalidPairingKeys', () {
      final filter = policy();
      for (var attempt = 0; attempt < 5; attempt++) {
        expect(filter.authorize(request()).statusCode, 401);
      }
      final blocked = filter.authorize(request());
      expect(blocked.retryAfter, '300');
      expect(blocked.statusCode, 429);
      expect(blocked.allowed, isFalse);
    });

    test('leavesRemoteSyncAuthenticationToItsSessionFilter', () {
      final result = policy().authorize(
        request(path: '/remote-sync/request', authorization: null),
      );
      expect(result.allowed, isTrue);
      expect(result.statusCode, isNull);
    });
  });
}
