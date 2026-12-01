import 'dart:async';
import 'dart:io';

import 'package:desktop_flutter/backend/reload_request_scope.dart';
import 'package:test/test.dart';

void main() {
  const client = ReloadHttpClientContract();

  test('deadlineAbortsTricklingBodyInsteadOfResettingOnEachByte', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(seconds: 3),
      requestDeadline: const Duration(milliseconds: 250),
      maxRequests: 4,
    );
    final started = DateTime.now();
    await expectLater(
      scope.run(
        () => client.sendRequest(
          Uri.parse('http://provider.test/'),
          transport: (_, _) async => ReloadHttpResponse(
            statusCode: 200,
            headers: const {},
            body: _trickle(),
          ),
        ),
      ),
      throwsA(isA<ReloadRequestLimitExceeded>()),
    );
    expect(
      DateTime.now().difference(started),
      lessThan(const Duration(seconds: 2)),
    );
    expect(scope.requests, 1);
  });

  test('accountDeadlineAlsoBoundsAnInFlightRequest', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(milliseconds: 250),
      requestDeadline: const Duration(seconds: 3),
      maxRequests: 4,
    );
    final started = DateTime.now();
    await expectLater(
      scope.run(
        () => client.sendRequest(
          Uri.parse('http://provider.test/'),
          transport: (_, _) async => ReloadHttpResponse(
            statusCode: 200,
            headers: const {},
            body: _trickle(),
          ),
        ),
      ),
      throwsA(isA<ReloadRequestLimitExceeded>()),
    );
    expect(
      DateTime.now().difference(started),
      lessThan(const Duration(seconds: 2)),
    );
  });

  test('redirectsCannotMultiplyTheRequestBudgetWithoutBound', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(seconds: 3),
      requestDeadline: const Duration(seconds: 1),
      maxRequests: 4,
    );
    var calls = 0;
    await expectLater(
      scope.run(
        () => client.sendRequest(
          Uri.parse('http://provider.test/'),
          transport: (uri, _) async {
            calls++;
            return ReloadHttpResponse(
              statusCode: 302,
              headers: {'location': '/redirect-$calls'},
              body: const Stream.empty(),
            );
          },
        ),
      ),
      throwsA(isA<IOException>()),
    );
    expect(calls, 6, reason: 'Initial request plus the normal five redirects');
  });

  test('streamDeadlineRemainsActiveAfterHeadersHaveArrived', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(seconds: 3),
      requestDeadline: const Duration(milliseconds: 250),
      maxRequests: 4,
    );
    await scope.run(() async {
      final response = await client.openStream(
        Uri.parse('http://provider.test/'),
        transport: (_, _) async => ReloadHttpResponse(
          statusCode: 200,
          headers: const {},
          body: _trickle(),
        ),
      );
      await expectLater(response.readAllBytes(), throwsA(isA<IOException>()));
      expect(() => scope.check(), throwsA(isA<ReloadRequestLimitExceeded>()));
    });
  });

  test('requestCapStopsBeforeAnotherNetworkCallAndIsRemovedOnClose', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(seconds: 3),
      requestDeadline: const Duration(seconds: 1),
      maxRequests: 2,
    );
    var calls = 0;
    Future<ReloadHttpResponse> transport(_, _) async {
      calls++;
      return ReloadHttpResponse(
        statusCode: 200,
        headers: const {},
        body: Stream.value([0x7b, 0x7d]),
      );
    }
    await scope.run(() async {
      await client.sendRequest(
        Uri.parse('http://provider.test/'),
        transport: transport,
      );
      await client.sendRequest(
        Uri.parse('http://provider.test/'),
        transport: transport,
      );
      await expectLater(
        client.sendRequest(
          Uri.parse('http://provider.test/'),
          transport: transport,
        ),
        throwsA(isA<ReloadRequestLimitExceeded>()),
      );
      expect(calls, 2);
      expect(scope.requests, 2);
    });
    final outsideScope = await client.sendRequest(
      Uri.parse('http://provider.test/'),
      transport: transport,
    );
    expect(outsideScope.statusCode, 200);
    expect(calls, 3);
  });

  test('cancellationStopsAnActiveBodyReadPromptly', () async {
    final scope = ReloadRequestScope(
      totalDeadline: const Duration(seconds: 10),
      requestDeadline: const Duration(seconds: 5),
      maxRequests: 4,
    );
    final cancellation = ReloadCancellationSignal();
    final entered = Completer<void>();
    final operation = scope.run(
      () => client.sendRequest(
        Uri.parse('http://provider.test/'),
        cancellation: cancellation,
        transport: (_, signal) async {
          if (!entered.isCompleted) entered.complete();
          await signal.whenCancelled;
          throw const ReloadRequestCancelled();
        },
      ),
    );
    await Future.any<Object?>([entered.future, operation]);
    cancellation.cancel();
    await expectLater(
      operation.timeout(const Duration(seconds: 2)),
      throwsA(isA<ReloadRequestCancelled>()),
    );
  });
}

Stream<List<int>> _trickle() async* {
  for (var index = 0; index < 300; index++) {
    yield [0x78];
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
