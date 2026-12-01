import 'package:desktop_flutter/backend/server_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  group('ServerUrlUtilTest', () {
    test('serverReflectionFacade_invokesRuntimeModule', () {
      final runtime = FakeServerRuntime();
      final lifecycle = runtime.lifecycle;

      expect(lifecycle.isServerRunning(), isFalse);
      lifecycle.installShutdownHook();
      lifecycle.startServer();
      lifecycle.startServerChecked();

      expect(runtime.running, isTrue);
      expect(lifecycle.isServerRunning(), isTrue);
      expect(lifecycle.ensureServerStarted(), isTrue);
      runtime.ensureStartedResult = false;
      expect(lifecycle.ensureServerStarted(), isFalse);
      runtime.ensureStartedResult = true;
      expect(lifecycle.ensureServerForWebPlayback(), isTrue);
      lifecycle.stopServer();

      expect(runtime.running, isFalse);
      expect(runtime.startCalls, 2);
      expect(runtime.ensureStartedCalls, 3);
      expect(runtime.stopCalls, 1);
    });

    test('serverReflectionFacade_wrapsCheckedStartFailures', () {
      final runtime = FakeServerRuntime()
        ..startFailure = const LocalServerIoException('bind failed');
      final lifecycle = runtime.lifecycle;

      final thrown = expectThrows<LocalServerUncheckedIoException>(
        lifecycle.startServer,
      );
      expect(thrown.message, 'Unable to start local web server');
      expect(thrown.cause.message, 'bind failed');
      expectThrows<LocalServerIoException>(lifecycle.startServerChecked);
    });

    test(
      'serverReflectionFacade_handlesEnsureFailureAndUncheckedRuntimeFailure',
      () {
        final runtime = FakeServerRuntime()
          ..ensureFailure = const LocalServerIoException('port busy');
        final lifecycle = runtime.lifecycle;

        expect(lifecycle.ensureServerForWebPlayback(), isFalse);
        expectThrows<LocalServerIoException>(lifecycle.ensureServerStarted);

        runtime.ensureFailure = null;
        runtime.ensureRuntimeFailure = const LocalServerIllegalStateException(
          'bad state',
        );
        expectThrows<LocalServerIllegalStateException>(
          lifecycle.ensureServerStarted,
        );
        expect(lifecycle.isServerRunning(), isFalse);
        lifecycle.stopServer();
      },
    );

    test('serverReflectionFacade_wrapsUnexpectedInvocationCauses', () {
      final runtime = FakeServerRuntime()
        ..startFailure = AssertionError('boom')
        ..isRunningFailure = AssertionError('status boom');
      final lifecycle = runtime.lifecycle;

      final checked = expectThrows<LocalServerIoException>(
        lifecycle.startServerChecked,
      );
      expect(
        checked.message,
        "Unable to invoke local web server method 'start'",
      );
      expect(checked.cause, isA<AssertionError>());

      final unchecked = expectThrows<LocalServerIllegalStateException>(
        lifecycle.isRunningUncheckedForTest,
      );
      expect(
        unchecked.message,
        "Unable to invoke local web server method 'isRunning'",
      );
      expect(unchecked.cause, isA<AssertionError>());
    });
  });
}

class FakeServerRuntime {
  bool running = false;
  bool ensureStartedResult = true;
  int startCalls = 0;
  int ensureStartedCalls = 0;
  int stopCalls = 0;
  Object? startFailure;
  Object? ensureFailure;
  Object? ensureRuntimeFailure;
  Object? isRunningFailure;

  LocalServerLifecycle get lifecycle => LocalServerLifecycle(
    installShutdownHook: () {},
    start: () {
      startCalls++;
      if (startFailure case final failure?) throw failure;
      running = true;
    },
    ensureStarted: () {
      ensureStartedCalls++;
      if (ensureFailure case final failure?) throw failure;
      if (ensureRuntimeFailure case final failure?) throw failure;
      return ensureStartedResult;
    },
    isRunning: () {
      if (isRunningFailure case final failure?) throw failure;
      return running;
    },
    stop: () {
      stopCalls++;
      running = false;
    },
  );
}

T expectThrows<T extends Object>(void Function() action) {
  try {
    action();
  } catch (error) {
    if (error is UnimplementedError) rethrow;
    expect(error, isA<T>());
    return error as T;
  }
  fail('Expected $T to be thrown');
}
