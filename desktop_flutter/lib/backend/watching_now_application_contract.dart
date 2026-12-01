class WatchingNowEpisode {
  const WatchingNowEpisode({
    required this.id,
    required this.name,
    required this.command,
    required this.season,
    required this.episodeNumber,
    this.watched = false,
  });

  final String id;
  final String name;
  final String command;
  final String season;
  final String episodeNumber;
  final bool watched;
}

class WatchingNowSeriesRow {
  const WatchingNowSeriesRow({
    required this.accountId,
    required this.seriesTitle,
    required this.seriesPoster,
    required this.episodeName,
    required this.categoryDbId,
    this.updatedAt = 0,
  });

  final String accountId;
  final String seriesTitle;
  final String seriesPoster;
  final String episodeName;
  final String categoryDbId;
  final int updatedAt;
}

class WatchingNowSeriesState {
  const WatchingNowSeriesState({required this.episodeId});

  final String episodeId;
}

class WatchingNowVodRow {
  const WatchingNowVodRow({
    required this.accountId,
    required this.vodName,
    required this.plot,
    required this.rating,
    required this.hasPlayItem,
  });

  final String accountId;
  final String vodName;
  final String plot;
  final String rating;
  final bool hasPlayItem;
}

class WatchingNowApplicationFixture {
  const WatchingNowApplicationFixture({
    this.seriesRows = const [],
    this.episodes = const [],
    this.watchedEpisodeIds = const {},
    this.cachedEpisodes = const [],
    this.seriesState,
    this.snapshotExists = false,
    this.vodRows = const [],
    this.vodStateCount = 0,
    this.accountId = '',
  });

  final List<WatchingNowSeriesRow> seriesRows;
  final List<WatchingNowEpisode> episodes;
  final Set<String> watchedEpisodeIds;
  final List<WatchingNowEpisode> cachedEpisodes;
  final WatchingNowSeriesState? seriesState;
  final bool snapshotExists;
  final List<WatchingNowVodRow> vodRows;
  final int vodStateCount;
  final String accountId;
}

class WatchingNowApplicationContract {
  WatchingNowApplicationContract(this.fixture);

  final WatchingNowApplicationFixture fixture;
  final Map<_EpisodeKey, List<WatchingNowEpisode>> _seriesSnapshots = {};
  final Map<_EpisodeKey, WatchingNowSeriesState> _seriesStates = {};
  final Map<_VodKey, WatchingNowVodRow> _savedVodRows = {};
  final Set<String> _removedVodAccounts = {};
  String? _currentAccountId;
  bool _vodMutated = false;

  List<WatchingNowSeriesRow> listSeriesRows() {
    final rows = List<WatchingNowSeriesRow>.of(fixture.seriesRows);
    rows.sort((a, b) {
      final recentFirst = b.updatedAt.compareTo(a.updatedAt);
      if (recentFirst != 0) return recentFirst;
      return a.seriesTitle.toLowerCase().compareTo(b.seriesTitle.toLowerCase());
    });
    return rows;
  }

  Future<List<WatchingNowEpisode>> listSeriesEpisodes({
    required String accountId,
    required String categoryId,
    required String seriesId,
    bool cachingEnabled = true,
    Future<List<WatchingNowEpisode>> Function()? fetchLiveEpisodes,
  }) async {
    if (accountId.trim().isEmpty ||
        seriesId.trim().isEmpty ||
        !_accountMatchesFixture(accountId)) {
      return const [];
    }

    final key = (
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
    );
    List<WatchingNowEpisode> episodes;
    if (cachingEnabled) {
      episodes = _seriesSnapshots[key] ?? _cachedEpisodesFor(key);
      if (episodes.isEmpty && fetchLiveEpisodes != null) {
        episodes = await fetchLiveEpisodes();
      }
    } else {
      episodes = fetchLiveEpisodes == null
          ? fixture.episodes
          : await fetchLiveEpisodes();
    }

    final watchedEpisodes = [
      for (final episode in episodes)
        WatchingNowEpisode(
          id: episode.id,
          name: episode.name,
          command: episode.command,
          season: episode.season,
          episodeNumber: episode.episodeNumber,
          watched: fixture.watchedEpisodeIds.contains(episode.id),
        ),
    ];
    if (cachingEnabled) {
      _seriesSnapshots[key] = watchedEpisodes;
    }
    _currentAccountId = accountId;
    return watchedEpisodes;
  }

  List<WatchingNowEpisode> getCachedEpisodes({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) {
    if (!_accountMatchesFixture(accountId) || seriesId.trim().isEmpty) {
      return const [];
    }
    final key = (
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
    );
    return List.unmodifiable(_seriesSnapshots[key] ?? _cachedEpisodesFor(key));
  }

  bool hasSeriesSnapshot({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) {
    if (!_accountMatchesFixture(accountId) || seriesId.trim().isEmpty) {
      return false;
    }
    final key = (
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
    );
    return _seriesSnapshots.containsKey(key) &&
            _seriesSnapshots[key]!.isNotEmpty ||
        fixture.snapshotExists;
  }

  void saveSeriesEpisode({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required WatchingNowEpisode episode,
    required String categoryDbId,
    required String seriesTitle,
    required String poster,
    required List<WatchingNowEpisode> snapshotEpisodes,
  }) {
    final key = (
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
    );
    _seriesStates[key] = WatchingNowSeriesState(episodeId: episode.id);
    _seriesSnapshots[key] = List.unmodifiable(snapshotEpisodes);
    _currentAccountId = accountId;
  }

  void markSeriesEpisode({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required String episodeId,
  }) {
    _seriesStates[(
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
    )] = WatchingNowSeriesState(episodeId: episodeId);
    _currentAccountId = accountId;
  }

  WatchingNowSeriesState? seriesLastWatched({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) =>
      _seriesStates[(
        accountId: accountId,
        categoryId: categoryId,
        seriesId: seriesId,
      )] ??
      fixture.seriesState;

  void removeSeries({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) {
    _seriesStates.removeWhere(
      (key, _) => key.accountId == accountId && key.seriesId == seriesId,
    );
    _currentAccountId = accountId;
  }

  void saveVod({
    required String accountId,
    required String categoryId,
    required String vodId,
    required String name,
    required String command,
    required String poster,
  }) {
    final previous = fixture.vodRows.where((row) => row.accountId == accountId);
    final metadata = previous.isEmpty ? null : previous.first;
    _savedVodRows[(accountId: accountId, categoryId: categoryId, vodId: vodId)] =
        WatchingNowVodRow(
          accountId: accountId,
          vodName: name,
          plot: metadata?.plot ?? '',
          rating: metadata?.rating ?? '',
          hasPlayItem: command.trim().isNotEmpty,
        );
    _removedVodAccounts.remove(accountId);
    _vodMutated = true;
    _currentAccountId = accountId;
  }

  List<WatchingNowVodRow> listVodRows() {
    final rows = <WatchingNowVodRow>[];
    final savedByAccount = {
      for (final row in _savedVodRows.values) row.accountId: row,
    };
    for (final row in fixture.vodRows) {
      if (_removedVodAccounts.contains(row.accountId)) continue;
      rows.add(savedByAccount.remove(row.accountId) ?? row);
    }
    rows.addAll(savedByAccount.values);
    return rows;
  }

  void removeVod({
    required String accountId,
    required String categoryId,
    required String vodId,
  }) {
    _savedVodRows.removeWhere(
      (key, _) =>
          key.accountId == accountId &&
          key.categoryId == categoryId &&
          key.vodId == vodId,
    );
    _removedVodAccounts.add(accountId);
    _vodMutated = true;
    _currentAccountId = accountId;
  }

  int get vodStateCount =>
      _vodMutated ? _savedVodRows.length : fixture.vodStateCount;

  String get accountId => _currentAccountId ?? fixture.accountId;

  bool _accountMatchesFixture(String accountId) =>
      fixture.accountId.isEmpty || fixture.accountId == accountId;

  List<WatchingNowEpisode> _cachedEpisodesFor(_EpisodeKey key) {
    if (fixture.cachedEpisodes.isNotEmpty) return fixture.cachedEpisodes;
    return fixture.episodes;
  }
}

typedef _EpisodeKey = ({
  String accountId,
  String categoryId,
  String seriesId,
});

typedef _VodKey = ({String accountId, String categoryId, String vodId});
