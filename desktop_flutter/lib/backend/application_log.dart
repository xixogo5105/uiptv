
typedef ApplicationLogListener = void Function(String message);

class ApplicationLog {
  const ApplicationLog();

  static final Set<ApplicationLogListener> _listeners = {};
  static const int _maxLogLength = 4000;

  static void registerListener(ApplicationLogListener? listener) {
    if (listener != null) _listeners.add(listener);
  }

  static void unregisterListener(ApplicationLogListener? listener) {
    if (listener != null) _listeners.remove(listener);
  }

  static void addInfoLog(Object source, String message) {
    final safeMessage = _sanitize(message);
    for (final listener in List<ApplicationLogListener>.of(_listeners)) {
      try {
        listener(safeMessage);
      } catch (_) {
        // A UI or monitoring listener must not stop other listeners from logging.
      }
    }
  }

  static String _sanitize(String? message) {
    final value = (message ?? '').replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    return value.length <= _maxLogLength
        ? value
        : '${value.substring(0, _maxLogLength)}...';
  }
}
