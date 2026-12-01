import 'package:desktop_flutter/backend/application_log.dart';
import 'package:desktop_flutter/backend/platform_utilities.dart';
import 'package:test/test.dart';

void main() {
  group('UtilityCoverageTest', () {
    test('appLog_notifiesHealthyListenersAndIgnoresFailingOnes', () {
      var calls = 0;
      void good(String message) => calls++;
      void bad(String message) => throw StateError('boom');

      ApplicationLog.registerListener(good);
      ApplicationLog.registerListener(bad);
      ApplicationLog.addInfoLog('UtilityCoverageTest', 'test-entry');
      ApplicationLog.unregisterListener(good);
      ApplicationLog.unregisterListener(bad);
      ApplicationLog.unregisterListener(null);

      expect(calls, 1);
    });

    test('platform_resolvesPathsAndToleratesCommandFailure', () {
      const platform = PlatformUtilities();
      final home = platform.userHomeDirectory(
        '/tmp/test-user',
        isWindowsOrMacOs: true,
      );
      expect(home.trim(), isNotEmpty);

      final root = platform.webServerRootDirectory(
        '/tmp/uiptv',
        directoryExists: (path) => path == '/tmp/uiptv/web',
      );
      expect(root.endsWith('/web') || root.endsWith('\\web'), isTrue);

      expect(
        () => platform.executeCommand(
          'definitely-missing-binary',
          '--version',
          run: (_) => throw StateError('command could not be started'),
        ),
        returnsNormally,
      );
    });
  });
}
