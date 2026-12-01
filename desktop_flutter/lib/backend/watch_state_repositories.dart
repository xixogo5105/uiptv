class WatchedVod {
  const WatchedVod({
    required this.vodId,
    required this.name,
    required this.command,
    this.logo,
  });

  final String vodId;
  final String name;
  final String command;
  final String? logo;
}

class VodWatchState {
  const VodWatchState({
    required this.vodId,
    required this.vodName,
    this.categoryId = '',
    this.command,
    this.logo,
    this.updatedAt = 0,
  });

  final String vodId;
  final String vodName;
  final String categoryId;
  final String? command;
  final String? logo;
  final int updatedAt;
}

class VodWatchStateService {
  const VodWatchStateService();

  static final Map<(String, String, String), VodWatchState> _states = {};
  static int _revision = 0;

  void save(String accountId, String categoryId, WatchedVod vod) {
    final account = accountId.trim();
    final id = _canonicalVodId(vod.vodId);
    if (account.isEmpty || id.isEmpty) return;
    final category = categoryId.trim();
    final now = DateTime.now().microsecondsSinceEpoch;
    final updatedAt = now > _revision ? now : _revision + 1;
    _revision = updatedAt;
    _states[(account, category, id)] = VodWatchState(
      vodId: id,
      vodName: vod.name,
      categoryId: category,
      command: vod.command,
      logo: vod.logo,
      updatedAt: updatedAt,
    );
  }

  VodWatchState? getVod(String accountId, String categoryId, String vodId) {
    final account = accountId.trim();
    final id = _canonicalVodId(vodId);
    if (account.isEmpty || id.isEmpty) return null;
    final category = categoryId.trim();
    final exact = getByVod(account, category, id);
    if (exact != null) return exact;
    VodWatchState? latest;
    for (final entry in _states.entries) {
      if (entry.key.$1 != account || entry.key.$3 != id) continue;
      if (latest == null || entry.value.updatedAt > latest.updatedAt) {
        latest = entry.value;
      }
    }
    return latest;
  }

  void remove(String accountId, String categoryId, String vodId) {
    final account = accountId.trim();
    final id = _canonicalVodId(vodId);
    if (account.isEmpty || id.isEmpty) return;
    _states.remove((account, categoryId.trim(), id));
  }

  List<VodWatchState> getByAccount(String accountId) {
    final account = accountId.trim();
    if (account.isEmpty) return const [];
    return _states.entries
        .where((entry) => entry.key.$1 == account)
        .map((entry) => entry.value)
        .toList();
  }

  void removeAccount(String accountId) {
    final account = accountId.trim();
    if (account.isEmpty) return;
    _states.removeWhere((key, _) => key.$1 == account);
  }

  bool isSaved(String accountId, String categoryId, String vodId) =>
      getVod(accountId, categoryId, vodId) != null;

  VodWatchState? getByVod(String accountId, String categoryId, String vodId) =>
      _states[(accountId.trim(), categoryId.trim(), _canonicalVodId(vodId))];

  static String _canonicalVodId(String value) {
    final raw = value.trim();
    if (raw.isEmpty || !raw.contains(':')) return raw;
    final parts = raw.split(':');
    for (final part in parts.reversed) {
      final normalized = part.trim();
      if (normalized.isNotEmpty) return normalized;
    }
    return raw;
  }
}

class SeriesEpisode {
  const SeriesEpisode({
    required this.channelId,
    required this.name,
    required this.command,
    required this.season,
    required this.episodeNumber,
  });

  final String channelId;
  final String name;
  final String command;
  final String season;
  final String episodeNumber;
}

class SeriesEpisodeRepository {
  const SeriesEpisodeRepository();

  static final Map<(String, String, String), _CachedSeriesEpisodes> _cache = {};

  void saveAll({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required List<SeriesEpisode> episodes,
  }) {
    final key = _key(accountId, categoryId, seriesId);
    _cache.remove(key);
    if (episodes.isEmpty) return;
    _cache[key] = _CachedSeriesEpisodes(
      episodes: List<SeriesEpisode>.unmodifiable(episodes),
      cachedAtMilliseconds: DateTime.now().millisecondsSinceEpoch,
    );
  }

  List<SeriesEpisode> getEpisodes({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) => List<SeriesEpisode>.of(_cache[_key(accountId, categoryId, seriesId)]?.episodes ?? const []);

  bool isFresh({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required int maxAgeMilliseconds,
  }) {
    if (maxAgeMilliseconds <= 0) return false;
    final entry = _cache[_key(accountId, categoryId, seriesId)];
    if (entry == null || entry.cachedAtMilliseconds <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch - entry.cachedAtMilliseconds <= maxAgeMilliseconds;
  }

  (String, String, String) _key(String accountId, String categoryId, String seriesId) =>
      (accountId, categoryId.trim(), seriesId);
}

class _CachedSeriesEpisodes {
  const _CachedSeriesEpisodes({required this.episodes, required this.cachedAtMilliseconds});

  final List<SeriesEpisode> episodes;
  final int cachedAtMilliseconds;
}
