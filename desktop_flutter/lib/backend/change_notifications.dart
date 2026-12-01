import 'dart:collection';

typedef BookmarkChangeListener = void Function(int revision, int updatedAtMs);

/// Mirrors bookmark change revisions used by UI and remote sync observers.
class BookmarkChangeNotifier {
  BookmarkChangeNotifier({int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final int Function() _clock;
  final Set<BookmarkChangeListener> _listeners = HashSet.identity();
  int _revision = 1;
  int _lastUpdatedAtMs = 0;

  int get revision => _revision;
  int get lastUpdatedAtMs => _lastUpdatedAtMs;

  void addListener(BookmarkChangeListener? listener) {
    if (listener != null) _listeners.add(listener);
  }

  void removeListener(BookmarkChangeListener? listener) {
    if (listener != null) _listeners.remove(listener);
  }

  void notifyChanged() {
    _lastUpdatedAtMs = _clock();
    final revision = ++_revision;
    for (final listener in List<BookmarkChangeListener>.of(_listeners)) {
      try {
        listener(revision, _lastUpdatedAtMs);
      } catch (_) {
        // Observer failures must not break persistence or refresh flows.
      }
    }
  }
}

/// Refreshes live application observers after an external database update.
class AppDataRefreshService {
  const AppDataRefreshService();

  void refreshAfterDatabaseChange({
    required void Function() refreshAccounts,
    required BookmarkChangeNotifier bookmarks,
    required void Function() notifyConfiguration,
  }) {
    refreshAccounts();
    bookmarks.notifyChanged();
    notifyConfiguration();
  }
}
