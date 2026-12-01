import 'dart:collection';

/// Bounded expiring cache for metadata maps, returning defensive copies.
class ImdbMetadataCache {
  ImdbMetadataCache({
    DateTime Function()? clock,
    this.maxEntries = 1000,
    this.successTtl = const Duration(hours: 12),
    this.emptyTtl = const Duration(minutes: 1),
  }) : _clock = clock ?? DateTime.now;

  static const defaultMaxEntries = 1000;
  static const defaultSuccessTtl = Duration(hours: 12);
  static const defaultEmptyTtl = Duration(minutes: 1);

  final DateTime Function() _clock;
  final int maxEntries;
  final Duration successTtl;
  final Duration emptyTtl;
  final LinkedHashMap<String, _MetadataCacheEntry> _entries = LinkedHashMap();

  Map<String, Object?>? read(String key) {
    if (key.trim().isEmpty) return null;
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(_clock())) return null;
    _entries[key] = entry;
    return copyDetails(entry.details);
  }

  void write(
    String key,
    Map<String, Object?>? details, {
    required bool moviePreferred,
  }) {
    if (key.trim().isEmpty || details == null) return;
    final ttl = _isComplete(details, moviePreferred: moviePreferred)
        ? successTtl
        : emptyTtl;
    _entries.remove(key);
    _entries[key] = _MetadataCacheEntry(copyDetails(details), _clock().add(ttl));
    final limit = maxEntries < 1 ? 1 : maxEntries;
    while (_entries.length > limit) {
      _entries.remove(_entries.keys.first);
    }
  }

  Duration? remainingTtl(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    final remaining = entry.expiresAt.difference(_clock());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  void clear() => _entries.clear();

  static Map<String, Object?> copyDetails(Map<String, Object?> details) =>
      _copyMap(details);

  static Duration selectTtl(
    Map<String, Object?> details, {
    required bool moviePreferred,
  }) => _isComplete(details, moviePreferred: moviePreferred)
      ? defaultSuccessTtl
      : defaultEmptyTtl;

  static bool _isComplete(
    Map<String, Object?> details, {
    required bool moviePreferred,
  }) {
    final useful = details.entries.any((entry) {
      if (const {'tmdb', 'imdbUrl', 'episodesMeta'}.contains(entry.key)) {
        return false;
      }
      return _string(entry.value).trim().isNotEmpty;
    });
    final completeSeries =
        _string(details['cover']).trim().isNotEmpty &&
        (_string(details['name']).trim().isNotEmpty ||
            _string(details['plot']).trim().isNotEmpty);
    return moviePreferred ? useful : completeSeries;
  }

  static Map<String, Object?> _copyMap(Map<String, Object?> source) => {
    for (final entry in source.entries) entry.key: _deepCopy(entry.value),
  };

  static Object? _deepCopy(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          if (entry.key is String) entry.key as String: _deepCopy(entry.value),
      };
    }
    if (value is List) return value.map(_deepCopy).toList();
    return value;
  }

  static String _string(Object? value) => value == null ? '' : '$value';
}

class _MetadataCacheEntry {
  const _MetadataCacheEntry(this.details, this.expiresAt);

  final Map<String, Object?> details;
  final DateTime expiresAt;
}
