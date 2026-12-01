import 'backend_logging.dart';

class BackendLoggingCoverageContract {
  const BackendLoggingCoverageContract();

  Map<String, Object?> defaultBackendLogLevel() => {
    'level': BackendLogging.defaultLevel,
  };

  Map<String, Object?> quietLogLevelWhenTerminalLoggingDisabled() {
    BackendLogging.setTerminalLoggingEnabled(false);
    return {
      'terminalLoggingEnabled': BackendLogging.terminalLoggingEnabled,
      'backendLevel': BackendLogging.currentLevel,
    };
  }

  Map<String, Object?> visibleLogLevelWhenTerminalLoggingEnabled() {
    BackendLogging.setTerminalLoggingEnabled(true);
    return {
      'terminalLoggingEnabled': BackendLogging.terminalLoggingEnabled,
      'backendLevel': BackendLogging.currentLevel,
    };
  }

  Map<String, Object?> ignoreBlankLogLevelUpdates() {
    BackendLogging.setDefaultLevel('debug');
    final initialLevel = BackendLogging.currentLevel;
    BackendLogging.setDefaultLevel('   ');
    final blankPreservesLevel = BackendLogging.currentLevel;
    BackendLogging.setDefaultLevel(null);
    return {
      'initialLevel': initialLevel,
      'blankUpdatePreservesLevel': blankPreservesLevel,
      'nullUpdatePreservesLevel': BackendLogging.currentLevel,
    };
  }

  Map<String, Object?> loggerSettingSourcePrecedence() => {
    'environmentOrRuntimeOverrideWins':
        BackendLogging.resolveLevel(
          runtimeOverride: 'error',
          configurationValue: 'debug',
        ) ==
        'error',
    'configurationFileOverridesDefault':
        BackendLogging.resolveLevel(configurationValue: 'debug') == 'debug',
  };

  Map<String, Object?> showLogsArgumentAliases() {
    const spellings = [
      '--show-logs',
      'show-logs',
      '--SHOW-LOGS',
      '-show-logs',
      '  --show-logs  ',
    ];
    return {
      'recognizedSpellings': spellings,
      'recognizedAlongsideOtherArgs': BackendLogging.showLogsRequested([
        'sync',
        '--show-logs',
      ]),
    };
  }

  Map<String, Object?> stripShowLogsArgument() => {
    'flagAtStartLeaves': BackendLogging.removeShowLogsArgument([
      '--show-logs',
      'sync',
    ]),
    'flagInMiddleLeaves': BackendLogging.removeShowLogsArgument([
      'sync',
      'show-logs',
      'other',
    ]),
    'onlyFlagLeaves': BackendLogging.removeShowLogsArgument(['--show-logs']),
  };

  Map<String, Object?> unrelatedArgsDoNotEnableLogs() => {
    'nullArgumentsEnable': BackendLogging.showLogsRequested(null),
    'emptyArgumentsEnable': BackendLogging.showLogsRequested([]),
    'syncEnables': BackendLogging.showLogsRequested(['sync']),
    'headlessEnables': BackendLogging.showLogsRequested(['headless']),
    'otherFlagEnables': BackendLogging.showLogsRequested(['--other']),
    'nullArgumentEnables': BackendLogging.showLogsRequested([null]),
  };
}
