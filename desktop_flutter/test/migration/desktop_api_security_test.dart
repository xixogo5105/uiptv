import 'package:desktop_flutter/backend/desktop_api_security.dart';
import 'package:test/test.dart';

void main() {
  group('DesktopApiSecurityFilterTest', () {
    const filter = DesktopApiSecurityFilter('per-run-test-token');

    test('rejectsNonLoopbackApiRequests', () {
      final result = filter.authorize(
        requestUri: '/api/v1/health',
        remoteAddress: '192.168.1.20',
        authorization: null,
      );
      expect(result.allowed, isFalse);
      expect(result.statusCode, 403);
    });

    test('rejectsMissingBearerToken', () {
      final result = filter.authorize(
        requestUri: '/api/v1/health',
        remoteAddress: '127.0.0.1',
        authorization: null,
      );
      expect(result.allowed, isFalse);
      expect(result.statusCode, 401);
    });

    test('permitsLoopbackRequestWithBearerToken', () {
      final result = filter.authorize(
        requestUri: '/api/v1/health',
        remoteAddress: '127.0.0.1',
        authorization: 'Bearer per-run-test-token',
      );
      expect(result.allowed, isTrue);
      expect(result.statusCode, isNull);
    });
  });

  group('LocalRequestOriginFilterTest', () {
    const filter = LocalRequestOriginFilter();

    test('rejectsCrossOriginBrowserRequests', () {
      final result = filter.authorize(
        scheme: 'http',
        host: '127.0.0.1:8080',
        serverPort: 8080,
        origin: 'http://attacker.example:8080',
      );
      expect(result.allowed, isFalse);
      expect(result.statusCode, 403);
    });

    test('rejectsDnsRebindingHostnamesEvenWhenOriginMatches', () {
      final result = filter.authorize(
        scheme: 'http',
        host: 'attacker.example:8080',
        serverPort: 8080,
        origin: 'http://attacker.example:8080',
      );
      expect(result.allowed, isFalse);
      expect(result.statusCode, 403);
    });

    test('rejectsLanHostWhenServerIsConfiguredForLoopbackOnly', () {
      final result = filter.authorize(
        scheme: 'http',
        host: '192.168.1.20:8080',
        serverPort: 8080,
        origin: 'http://192.168.1.20:8080',
      );
      expect(result.allowed, isFalse);
      expect(result.statusCode, 403);
    });

    test('permitsSameOriginRequestToLoopback', () {
      final result = filter.authorize(
        scheme: 'http',
        host: 'localhost:8080',
        serverPort: 8080,
        origin: 'http://localhost:8080',
      );
      expect(result.allowed, isTrue);
      expect(result.statusCode, isNull);
    });
  });
}
