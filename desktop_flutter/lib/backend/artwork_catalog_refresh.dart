/// Throttles remote artwork catalogue loads, including failed attempts.
class ArtworkCatalogRefreshGate {
  ArtworkCatalogRefreshGate({this.retryDelayMs = 5 * 60 * 1000});

  final int retryDelayMs;
  int _nextAttemptAtMs = 0;
  int _loadedAtMs = 0;
  bool _inProgress = false;
  bool _hasCatalog = false;

  /// Calls [fetch] at most once per retry window. A successful non-empty load
  /// is treated as fresh for 24 hours; a failure is still throttled.
  bool ensureLoaded({required int nowMs, required int Function() fetch}) {
    if (_inProgress || (_hasCatalog && nowMs - _loadedAtMs < 24 * 60 * 60 * 1000) ||
        nowMs < _nextAttemptAtMs) {
      return false;
    }
    _inProgress = true;
    _nextAttemptAtMs = nowMs + retryDelayMs;
    try {
      final status = fetch();
      if (status >= 200 && status < 300) {
        _hasCatalog = true;
        _loadedAtMs = nowMs;
      }
    } catch (_) {
      // Keep local/provider artwork fallbacks available after a failed fetch.
    } finally {
      _inProgress = false;
    }
    return true;
  }

  String resolve({
    required String providerLogo,
    required bool catalogueReloadActive,
    required String Function() resolveFromCatalogue,
  }) {
    // Catalogue reloads use only provider fields and must not initiate artwork
    // discovery requests for every channel being imported.
    if (catalogueReloadActive || providerLogo.trim().isNotEmpty) {
      return providerLogo;
    }
    return resolveFromCatalogue();
  }
}
