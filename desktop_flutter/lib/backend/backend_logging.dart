/// Runtime logging controls migrated from Java's AppLog startup contract.
class BackendLogging {
  BackendLogging._();

  static const String levelProperty =
      'org.slf4j.simpleLogger.defaultLogLevel';
  static const String showLogsProperty = 'uiptv.showLogs';
  static const String quietLevel = 'warn';
  static const String verboseLevel = 'info';

  static bool _terminalLoggingEnabled = false;
  static String? _runtimeLevel;

  static String get defaultLevel => quietLevel;

  static String get currentLevel => _runtimeLevel ?? defaultLevel;

  static bool get terminalLoggingEnabled => _terminalLoggingEnabled;

  static void setTerminalLoggingEnabled(bool enabled) {
    _terminalLoggingEnabled = enabled;
    setDefaultLevel(enabled ? verboseLevel : quietLevel);
  }

  static void setDefaultLevel(String? level) {
    if (level == null || level.trim().isEmpty) return;
    _runtimeLevel = level;
  }

  static bool showLogsRequested(List<String?>? arguments) {
    if (arguments == null) return false;
    return arguments.any(_isShowLogsArgument);
  }

  static List<String?>? removeShowLogsArgument(List<String?>? arguments) {
    if (arguments == null || arguments.isEmpty) return arguments;
    return arguments.where((argument) => !_isShowLogsArgument(argument)).toList();
  }

  static String resolveLevel({
    String? runtimeOverride,
    String? configurationValue,
    String defaultValue = quietLevel,
  }) {
    if (runtimeOverride != null && runtimeOverride.trim().isNotEmpty) {
      return runtimeOverride;
    }
    if (configurationValue != null && configurationValue.trim().isNotEmpty) {
      return configurationValue;
    }
    return defaultValue;
  }

  static bool _isShowLogsArgument(String? argument) {
    if (argument == null) return false;
    var normalized = argument.trim().toLowerCase();
    while (normalized.startsWith('-')) {
      normalized = normalized.substring(1);
    }
    return normalized == 'show-logs';
  }
}
