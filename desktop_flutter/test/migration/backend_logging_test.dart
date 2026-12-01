import 'package:desktop_flutter/backend/backend_logging_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const logging = BackendLoggingCoverageContract();

  group('Slf4jBackendLevelTest Dart logging contract', () {
    test('simpleloggerConfigurationIsQuietByDefault', () {
      expect(logging.defaultBackendLogLevel(), {
        "level": "warn"
});
    });

    test('disablingTerminalLoggingQuietsTheSlf4jBackend', () {
      expect(logging.quietLogLevelWhenTerminalLoggingDisabled(), {
        "terminalLoggingEnabled": false,
        "backendLevel": "warn"
});
    });

    test('enablingTerminalLoggingRaisesTheSlf4jBackend', () {
      expect(logging.visibleLogLevelWhenTerminalLoggingEnabled(), {
        "terminalLoggingEnabled": true,
        "backendLevel": "info"
});
    });

    test('setSlf4jDefaultLevelIgnoresBlankValues', () {
      expect(logging.ignoreBlankLogLevelUpdates(), {
        "initialLevel": "debug",
        "blankUpdatePreservesLevel": "debug",
        "nullUpdatePreservesLevel": "debug"
});
    });

    test('systemPropertyOverridesTheConfigurationFile', () {
      expect(logging.loggerSettingSourcePrecedence(), {
        "environmentOrRuntimeOverrideWins": true,
        "configurationFileOverridesDefault": true
});
    });

    test('showLogsArgumentIsRecognisedInEveryAcceptedSpelling', () {
      expect(logging.showLogsArgumentAliases(), {
        "recognizedSpellings": [
                "--show-logs",
                "show-logs",
                "--SHOW-LOGS",
                "-show-logs",
                "  --show-logs  "
        ],
        "recognizedAlongsideOtherArgs": true
});
    });

    test('showLogsArgumentIsStrippedFromTheRemainingArguments', () {
      expect(logging.stripShowLogsArgument(), {
        "flagAtStartLeaves": [
                "sync"
        ],
        "flagInMiddleLeaves": [
                "sync",
                "other"
        ],
        "onlyFlagLeaves": []
});
    });

    test('absentOrUnrelatedArgumentsDoNotEnableLogging', () {
      expect(logging.unrelatedArgsDoNotEnableLogs(), {
        "nullArgumentsEnable": false,
        "emptyArgumentsEnable": false,
        "syncEnables": false,
        "headlessEnables": false,
        "otherFlagEnables": false,
        "nullArgumentEnables": false
});
    });

  });
}
