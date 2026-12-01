class LocalServerIoException implements Exception {
  const LocalServerIoException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class LocalServerUncheckedIoException implements Exception {
  const LocalServerUncheckedIoException(this.message, this.cause);

  final String message;
  final LocalServerIoException cause;
}

class LocalServerIllegalStateException implements Exception {
  const LocalServerIllegalStateException(this.message, [this.cause]);

  final String message;
  final Object? cause;
}

class LocalServerLifecycle {
  const LocalServerLifecycle({
    required this.installShutdownHook,
    required this.start,
    required this.ensureStarted,
    required this.isRunning,
    required this.stop,
  });

  final void Function() installShutdownHook;
  final void Function() start;
  final bool Function() ensureStarted;
  final bool Function() isRunning;
  final void Function() stop;

  void startServer() {
    try {
      startServerChecked();
    } on LocalServerIoException catch (error) {
      throw LocalServerUncheckedIoException(
        'Unable to start local web server',
        error,
      );
    }
  }

  void startServerChecked() {
    try {
      start();
    } on LocalServerIoException {
      rethrow;
    } on LocalServerIllegalStateException {
      rethrow;
    } catch (error) {
      throw LocalServerIoException(
        "Unable to invoke local web server method 'start'",
        error,
      );
    }
  }

  bool ensureServerStarted() {
    try {
      return ensureStarted();
    } on LocalServerIoException {
      rethrow;
    } on LocalServerIllegalStateException {
      rethrow;
    } catch (error) {
      throw LocalServerIoException(
        "Unable to invoke local web server method 'ensureStarted'",
        error,
      );
    }
  }

  bool isServerRunning() {
    try {
      return _isRunningUnchecked();
    } on LocalServerIllegalStateException {
      return false;
    }
  }

  void stopServer() {
    try {
      stop();
    } on LocalServerIllegalStateException {
      // Core-only contexts can be built without the server module.
    } catch (_) {
      // Shutdown is best-effort, like the Java reflection facade.
    }
  }

  bool ensureServerForWebPlayback() {
    try {
      ensureServerStarted();
      return true;
    } on LocalServerIoException {
      return false;
    }
  }

  bool isRunningUncheckedForTest() {
    return _isRunningUnchecked();
  }

  bool _isRunningUnchecked() {
    try {
      return isRunning();
    } on LocalServerIllegalStateException {
      rethrow;
    } catch (error) {
      throw LocalServerIllegalStateException(
        "Unable to invoke local web server method 'isRunning'",
        error,
      );
    }
  }
}
