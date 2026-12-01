import 'dart:io';

import 'package:desktop_flutter/backend/fetch_diagnostics.dart';
import 'package:test/test.dart';

void main() {
  group('FetchAPIDiagnosticsTest', () {
    const account = FetchAccount(
      serverPortalUrl: 'http://127.0.0.1:8080/portal.php',
    );

    test(
      'fetchWithDiagnostics_returnsBody_whenServerRespondsWith200',
      () async {
        final result = await FetchDiagnostics.fetchWithDiagnostics(
          const {'type': 'itv'},
          account,
          transport: (_, _) async =>
              const FetchHttpResponse(statusCode: 200, body: '{"js":[]}'),
        );

        expect(result.transportFailure, isFalse);
        expect(result.body, '{"js":[]}');
        expect(result.statusCode, 200);
        expect(result.failureReason, '');
      },
    );

    test('fetchWithDiagnostics_reportsTransportFailure_whenServerReturnsErrorStatus', () async {
      final result = await FetchDiagnostics.fetchWithDiagnostics(
        const {'type': 'itv'},
        account,
        transport: (_, _) async => const FetchHttpResponse(
          statusCode: 503,
          body: 'service unavailable',
        ),
      );

      expect(result.transportFailure, isTrue);
      expect(result.statusCode, 503);
      expect(result.failureReason, contains('503'));
      expect(result.endpoint, contains('127.0.0.1'));
      expect(result.body, isEmpty);
    });

    test('fetchWithDiagnostics_reportsTransportFailure_whenBodyIsEmptyDespiteStatus200', () async {
      final result = await FetchDiagnostics.fetchWithDiagnostics(
        const {'type': 'itv'},
        account,
        transport: (_, _) async =>
            const FetchHttpResponse(statusCode: 200, body: ''),
      );

      expect(result.transportFailure, isTrue);
      expect(result.statusCode, 200);
      expect(result.failureReason, contains('Empty response body'));
    });

    test(
      'fetchWithDiagnostics_reportsTransportFailure_whenHostIsUnreachable',
      () async {
        final result = await FetchDiagnostics.fetchWithDiagnostics(
          const {'type': 'itv'},
          account,
          transport: (_, _) async =>
              throw const SocketException('Connection refused'),
        );

        expect(result.transportFailure, isTrue);
        expect(result.body, isEmpty);
        expect(result.statusCode, -1);
        expect(result.endpoint, contains('127.0.0.1'));
        expect(result.failureReason, isNotEmpty);
      },
    );

    test('fetchWithDiagnostics_reportsTransportFailure_whenTargetHostIsNotSpecified', () async {
      var transportCalled = false;
      final result = await FetchDiagnostics.fetchWithDiagnostics(
        const {'type': 'itv'},
        const FetchAccount(serverPortalUrl: ''),
        transport: (_, _) async {
          transportCalled = true;
          return const FetchHttpResponse(statusCode: 200, body: 'unexpected');
        },
      );

      expect(result.transportFailure, isTrue);
      expect(result.failureReason, contains('Target host is not specified'));
      expect(transportCalled, isFalse);
    });

    test(
      'fetch_preservesLegacyContract_ofReturningEmptyStringOnFailure',
      () async {
        final body = await FetchDiagnostics.fetchLegacy(
          const {'type': 'itv'},
          account,
          transport: (_, _) async =>
              const FetchHttpResponse(statusCode: 500, body: 'boom'),
        );

        expect(body, '');
      },
    );
  });
}
