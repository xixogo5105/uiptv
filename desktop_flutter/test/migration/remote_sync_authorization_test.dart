import 'package:desktop_flutter/backend/remote_sync_authorization.dart';
import 'package:test/test.dart';

void main() {
  group('RemoteSyncSessionAuthenticationFilterTest', () {
    test('rejectsMissingOrInvalidSessionSecret', () {
      final authorization = RemoteSyncSessionAuthorization(
        isSessionSecretValid: (id, secret) =>
            id == 'session-id' && secret == 'transfer-secret',
      );
      for (final path in [
        '/remote-sync/status',
        '/remote-sync/upload',
        '/remote-sync/download',
        '/remote-sync/complete',
        '/remote-sync/keepalive',
      ]) {
        final result = authorization.authorize(
          path: path,
          sessionId: 'session-id',
          transferSecret: null,
        );
        expect(result.allowed, isFalse, reason: path);
        expect(result.statusCode, 401, reason: path);
        expect(result.cacheControlNoStore, isTrue, reason: path);
      }
    });

    test('acceptsSessionSecretInHeaderAndDoesNotRequireItForHealth', () {
      final authorizations = <(String?, String?)>[];
      final authorization = RemoteSyncSessionAuthorization(
        isSessionSecretValid: (id, secret) {
          authorizations.add((id, secret));
          return id == 'session-id' && secret == 'transfer-secret';
        },
      );
      final protected = authorization.authorize(
        path: '/remote-sync/status',
        sessionId: 'session-id',
        transferSecret: 'transfer-secret',
      );
      final health = authorization.authorize(
        path: '/remote-sync/health',
        sessionId: null,
        transferSecret: null,
      );

      expect(protected.allowed, isTrue);
      expect(protected.cacheControlNoStore, isTrue);
      expect(health.allowed, isTrue);
      expect(health.cacheControlNoStore, isTrue);
      expect(authorizations, [('session-id', 'transfer-secret')]);
    });
  });
}
