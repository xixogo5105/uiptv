class WatchingNowSeriesState {
  const WatchingNowSeriesState({
    required this.categoryId,
    required this.seriesId,
    required this.updatedAt,
    this.snapshotTitle,
    this.snapshotPoster,
  });

  final String categoryId;
  final String seriesId;
  final int updatedAt;
  final String? snapshotTitle;
  final String? snapshotPoster;
}

class WatchingNowSeriesCacheItem {
  const WatchingNowSeriesCacheItem({
    required this.categoryId,
    required this.seriesId,
    required this.title,
    required this.poster,
  });

  final String categoryId;
  final String seriesId;
  final String title;
  final String poster;
}

class WatchingNowSeriesSnapshot {
  const WatchingNowSeriesSnapshot({
    required this.categoryId,
    required this.seriesId,
    required this.categoryDatabaseId,
    required this.title,
    required this.poster,
  });

  final String categoryId;
  final String seriesId;
  final String categoryDatabaseId;
  final String title;
  final String poster;
}

class WatchingNowSeriesRow {
  const WatchingNowSeriesRow({
    required this.stateSeriesId,
    required this.title,
    required this.poster,
    required this.categoryDatabaseId,
  });

  final String stateSeriesId;
  final String title;
  final String poster;
  final String categoryDatabaseId;
}

class WatchingNowSeriesResolver {
  const WatchingNowSeriesResolver();

  List<WatchingNowSeriesRow> resolveForAccount({
    required String accountId,
    required List<WatchingNowSeriesState> states,
    required List<WatchingNowSeriesCacheItem> cachedSeries,
    required List<WatchingNowSeriesSnapshot> snapshots,
  }) {
    final latestByIdentity = <String, WatchingNowSeriesState>{};
    for (final state in states) {
      final seriesId = state.seriesId.trim();
      if (seriesId.isEmpty) continue;
      final identity = _normalizeIdentity(seriesId);
      final existing = latestByIdentity[identity];
      if (existing == null || state.updatedAt > existing.updatedAt) {
        latestByIdentity[identity] = state;
      }
    }

    final rows = <WatchingNowSeriesRow>[];
    for (final state in latestByIdentity.values) {
      final identity = _normalizeIdentity(state.seriesId);
      final candidates = _idCandidates(state.seriesId);
      final cache = _findCache(cachedSeries, state.categoryId, candidates);
      final snapshot = _findSnapshot(
        snapshots,
        state.categoryId,
        candidates,
      );

      final stateTitle = _firstNonBlank([state.snapshotTitle ?? '']);
      final statePoster = _firstNonBlank([state.snapshotPoster ?? '']);
      final cacheTitle = _firstNonBlank([cache?.title ?? '']);
      final cachePoster = _firstNonBlank([cache?.poster ?? '']);
      final snapshotTitle = _firstNonBlank([snapshot?.title ?? '']);
      final snapshotPoster = _firstNonBlank([snapshot?.poster ?? '']);
      final resolved = stateTitle.isNotEmpty ||
          cache != null ||
          snapshot != null;

      if (!resolved && _isDigits(identity)) continue;

      final title = _firstNonBlank([
        stateTitle,
        cacheTitle,
        snapshotTitle,
        identity,
        state.seriesId,
      ]);
      final poster = _firstNonBlank([
        statePoster,
        cachePoster,
        snapshotPoster,
      ]);
      final categoryDatabaseId = _firstNonBlank([
        cache?.categoryId ?? '',
        snapshot?.categoryDatabaseId ?? '',
        state.categoryId,
      ]);
      rows.add(
        WatchingNowSeriesRow(
          stateSeriesId: state.seriesId,
          title: title,
          poster: poster,
          categoryDatabaseId: categoryDatabaseId,
        ),
      );
    }
    return rows;
  }

  WatchingNowSeriesCacheItem? _findCache(
    List<WatchingNowSeriesCacheItem> items,
    String categoryId,
    List<String> candidates,
  ) {
    for (final item in items) {
      if (item.categoryId == categoryId &&
          _matches(item.seriesId, candidates)) {
        return item;
      }
    }
    for (final item in items) {
      if (_matches(item.seriesId, candidates)) return item;
    }
    return null;
  }

  WatchingNowSeriesSnapshot? _findSnapshot(
    List<WatchingNowSeriesSnapshot> items,
    String categoryId,
    List<String> candidates,
  ) {
    for (final item in items) {
      if (item.categoryId == categoryId &&
          _matches(item.seriesId, candidates)) {
        return item;
      }
    }
    return null;
  }

  bool _matches(String seriesId, List<String> candidates) {
    final value = seriesId.trim();
    if (value.isEmpty) return false;
    return candidates.contains(value) ||
        candidates.contains(_normalizeIdentity(value));
  }

  List<String> _idCandidates(String seriesId) {
    final raw = seriesId.trim();
    if (raw.isEmpty) return const [];
    final candidates = <String>{_normalizeIdentity(raw)};
    if (raw.contains(':')) {
      candidates.addAll(
        raw.split(':').map((part) => part.trim()).where((part) => part.isNotEmpty),
      );
    } else if (_isDigits(raw)) {
      candidates.add('$raw:$raw');
    }
    candidates.add(raw);
    return candidates.toList(growable: false);
  }

  String _normalizeIdentity(String seriesId) {
    final raw = seriesId.trim();
    if (!raw.contains(':')) return raw;
    final parts = raw.split(':').map((part) => part.trim()).toList();
    final nonBlank = parts.where((part) => part.isNotEmpty).toList();
    if (nonBlank.isEmpty) return raw;
    if (nonBlank.every(_isDigits)) return nonBlank.last;
    return nonBlank.first;
  }

  String _firstNonBlank(List<String> values) {
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }

  bool _isDigits(String value) => RegExp(r'^\d+$').hasMatch(value.trim());
}
