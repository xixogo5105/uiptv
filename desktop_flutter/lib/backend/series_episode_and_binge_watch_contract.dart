import 'dart:convert';

class SeriesEpisodeServiceCoverageContract {
  const SeriesEpisodeServiceCoverageContract();

  Map<String, Object?> missingInputsReturnEmpty() {
    final nullAccount = _getEpisodes(accountId: null, seriesId: 'series', rows: const []);
    final blankSeries = _getEpisodes(accountId: 'account', seriesId: ' ', rows: const []);
    return {'nullAccountEmpty': nullAccount.isEmpty, 'blankSeriesEmpty': blankSeries.isEmpty};
  }

  Map<String, Object?> freshSpecificCategoryCache() {
    const row = _EpisodeCacheRow(
      accountId: 'account', categoryId: 'cat-a', seriesId: 'series-1',
      cachedAt: 1000, channel: {
        'channelId': 'ep-1', 'name': 'Season 2 Episode 7', 'cmd': 'cmd://1',
      },
    );
    final result = _getEpisodes(
      accountId: 'account', categoryId: 'cat-a', seriesId: 'series-1',
      rows: const [row], now: 1001, freshnessMs: 100,
    );
    return {
      'count': result.length,
      'season': result.first['season'],
      'episodeNumber': result.first['episodeNum'],
    };
  }

  Map<String, Object?> staleEpisodesForImmediateDisplay() {
    const row = _EpisodeCacheRow(
      accountId: 'account', categoryId: 'cat-stale', seriesId: 'series-stale',
      cachedAt: 0, channel: {
        'channelId': 'cached-episode', 'name': 'Season 1 Episode 2',
        'cmd': 'cmd://cached',
      },
    );
    final result = _loadFromCache(
      accountId: 'account', categoryId: 'cat-stale', seriesId: 'series-stale',
      rows: const [row], allowStale: true,
    );
    return {'count': result.length, 'id': result.first['id']};
  }

  Map<String, Object?> freshAnyCategoryCache() {
    const row = _EpisodeCacheRow(
      accountId: 'account', categoryId: 'cat-a', seriesId: 'series-2',
      cachedAt: 1000, channel: {
        'channelId': 'ep-2', 'name': 'Season 03 Episode 04', 'cmd': 'cmd://2',
      },
    );
    final result = _getEpisodes(
      accountId: 'account', categoryId: 'cat-b', seriesId: 'series-2',
      accountType: 'XTREME_API', rows: const [row], now: 1001, freshnessMs: 100,
    );
    return {
      'count': result.length,
      'season': result.first['season'],
      'episodeNumber': result.first['episodeNum'],
    };
  }

  Map<String, Object?> fetchAndPersistStalkerEpisodes() {
    final persisted = <Map<String, Object?>>[];
    final result = _fetchStalkerPages([
      const {
        'channelId': 'stalker-1', 'name': 'Season 4 Episode 2',
        'cmd': 'cmd://stalker',
      },
    ], onPersist: persisted.addAll);
    return {
      'count': result.length,
      'season': result.first['season'],
      'persistedCount': persisted.length,
    };
  }

  Map<String, Object?> publishesProviderEpisodePages() {
    final published = <List<Map<String, Object?>>>[];
    final result = _fetchStalkerPages(
      const [
        {'channelId': 'stalker-streamed-1', 'name': 'Season 1 Episode 1', 'cmd': 'cmd://first'},
        {'channelId': 'stalker-streamed-2', 'name': 'Season 1 Episode 2', 'cmd': 'cmd://second'},
      ],
      pageSizes: const [1, 1],
      onPage: (episodes) => published.add(List.unmodifiable(episodes)),
    );
    return {
      'resultCount': result.length,
      'pageCount': published.length,
      'firstPageIds': published.first.map((episode) => episode['id']).toList(),
      'secondPageIds': published.last.map((episode) => episode['id']).toList(),
    };
  }

  Map<String, Object?> watchingNowSnapshotFallback() {
    const snapshot = _EpisodeSnapshotRow(
      accountId: 'account', categoryId: 'cat-s', seriesId: 'series-s',
      episodesJson:
          '["{\\"channelId\\":\\"ep-s1\\",\\"name\\":\\"Season 1 Episode 6\\",\\"cmd\\":\\"cmd://snapshot\\",\\"season\\":\\"1\\",\\"episodeNum\\":\\"6\\"}"]',
    );
    final cached = _getEpisodes(
      accountId: 'account', categoryId: 'cat-s', seriesId: 'series-s',
      rows: const [],
    );
    final result = cached.isNotEmpty ? cached : _episodesFromSnapshot(snapshot);
    return {
      'count': result.length,
      'id': result.first['id'],
      'season': result.first['season'],
      'episodeNumber': result.first['episodeNum'],
    };
  }

  Map<String, Object?> restoredEpisodeAndNumberRules() {
    const channel = {
      'channelId': 'ep-json',
      'name': 'Season 5 Episode 11',
      'cmd': 'cmd://json',
      'logo': 'logo.png',
      'description': 'plot',
      'releaseDate': '2024-01-01',
      'rating': '8.0',
      'duration': '42m',
      'extraJson': '{"id":"ep-json","title":"","cmd":"cmd://json"}',
    };
    final restored = _episodeFromChannel(channel);
    return {
      'title': restored['title'],
      'season': restored['season'],
      'episodeNumber': restored['episodeNum'],
      'infoExists': restored['info'] is Map,
      'movieImage': (restored['info'] as Map)['movieImage'],
      'plot': (restored['info'] as Map)['plot'],
      'seasonS08E03': _extractSeason('S08E03'),
      'seasonText': _extractSeason('season 4'),
      'seasonX': _extractSeason('2x03'),
      'blankSeason': _extractSeason(''),
      'episodeText': _extractEpisode('Season 8 Episode 3'),
      'episodeE123': _extractEpisode('E123'),
      'episodeX': _extractEpisode('2x03'),
      'blankEpisode': _extractEpisode(''),
      'unknownSeason': _extractSeason('Unknown Title'),
      'unknownEpisode': _extractEpisode('Unknown Title'),
    };
  }

  Map<String, Object?> compatibleEpisodeFallbackRules() {
    const channel = {'channelId': 'ep-5', 'name': 'Episode 5', 'cmd': 'cmd://5'};
    const sameCommand = {'cmd': 'cmd://5'};
    const otherId = {'id': 'different'};
    const noCache = <_EpisodeCacheRow>[];
    final sameCommandCompatible = _isParsedEpisodeCompatible(sameCommand, channel);
    final differentIdIncompatible = !_isParsedEpisodeCompatible(otherId, channel);
    final missingCache = _loadFromCache(
      accountId: 'account', categoryId: 'cat-x', seriesId: 'series-x',
      rows: noCache, allowStale: true,
    );
    return {
      'matchingCommandCompatible': sameCommandCompatible,
      'differentIdIncompatible': differentIdIncompatible,
      'missingStalkerCacheIsNull': missingCache.isEmpty,
    };
  }

  List<Map<String, Object?>> _getEpisodes({
    required String? accountId,
    String? categoryId,
    required String? seriesId,
    required List<_EpisodeCacheRow> rows,
    String accountType = 'XTREME_API',
    int now = 0,
    int freshnessMs = 0,
  }) {
    if (accountId == null || accountId.trim().isEmpty ||
        seriesId == null || seriesId.trim().isEmpty) {
      return const [];
    }
    final exact = _loadFromCache(
      accountId: accountId, categoryId: categoryId ?? '', seriesId: seriesId,
      rows: rows, allowStale: false, now: now, freshnessMs: freshnessMs,
    );
    if (exact.isNotEmpty) return exact;
    if (accountType == 'XTREME_API') {
      final anyCategory = rows.where((row) =>
          row.accountId == accountId && row.seriesId == seriesId &&
          now - row.cachedAt <= freshnessMs).toList()
        ..sort((a, b) => b.cachedAt.compareTo(a.cachedAt));
      if (anyCategory.isNotEmpty) {
        return [anyCategory.first.channel].map(_episodeFromChannel).toList();
      }
    }
    return const [];
  }

  List<Map<String, Object?>> _loadFromCache({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required List<_EpisodeCacheRow> rows,
    required bool allowStale,
    int now = 0,
    int freshnessMs = 0,
  }) => rows.where((row) =>
      row.accountId == accountId && row.categoryId == categoryId &&
      row.seriesId == seriesId &&
      (allowStale || now - row.cachedAt <= freshnessMs))
      .map((row) => _episodeFromChannel(row.channel)).toList();

  List<Map<String, Object?>> _fetchStalkerPages(
    List<Map<String, Object?>> providerRows, {
    List<int>? pageSizes,
    void Function(List<Map<String, Object?>>)? onPage,
    void Function(Iterable<Map<String, Object?>>)? onPersist,
  }) {
    final collected = <Map<String, Object?>>[];
    var offset = 0;
    for (var pageIndex = 0; pageIndex < (pageSizes?.length ?? 1); pageIndex++) {
      final size = pageSizes == null ? providerRows.length : pageSizes[pageIndex];
      final end = (offset + size).clamp(0, providerRows.length);
      final page = providerRows.sublist(offset, end);
      offset = end;
      if (page.isEmpty) continue;
      collected.addAll(page.map(_episodeFromChannel));
      onPage?.call(List.unmodifiable(collected));
    }
    onPersist?.call(providerRows);
    return collected;
  }

  List<Map<String, Object?>> _episodesFromSnapshot(_EpisodeSnapshotRow snapshot) {
    try {
      final decoded = jsonDecode(snapshot.episodesJson);
      if (decoded is! List) return const [];
      final episodes = <Map<String, Object?>>[];
      for (final entry in decoded) {
        final value = entry is String ? jsonDecode(entry) : entry;
        if (value is Map) episodes.add(_episodeFromChannel(Map<String, Object?>.from(value)));
      }
      return episodes;
    } catch (_) {
      return const [];
    }
  }

  Map<String, Object?> _episodeFromChannel(Map<String, Object?> channel) {
    Map<String, Object?>? parsed;
    final extra = channel['extraJson'];
    if (extra is String && extra.trim().isNotEmpty) {
      try {
        final value = jsonDecode(extra);
        if (value is Map && _isParsedEpisodeCompatible(value, channel)) {
          parsed = Map<String, Object?>.from(value);
        }
      } catch (_) {}
    }
    final title = _nonBlank(parsed?['title']) ?? _string(channel['name']);
    final id = _nonBlank(parsed?['id']) ?? _string(channel['channelId']);
    final command = _nonBlank(parsed?['cmd']) ?? _string(channel['cmd']);
    final season = _nonBlank(parsed?['season']) ??
        _nonBlank(channel['season']) ?? _extractSeason(title);
    final episodeNumber = _nonBlank(parsed?['episodeNum']) ??
        _nonBlank(channel['episodeNum']) ?? _extractEpisode(title);
    final rawInfo = parsed?['info'];
    final info = rawInfo is Map ? Map<String, Object?>.from(rawInfo) : <String, Object?>{};
    for (final key in ['movieImage', 'plot', 'releaseDate', 'rating', 'duration']) {
      if (_nonBlank(info[key]) == null) {
        final channelKey = key == 'movieImage' ? 'logo' : key == 'plot' ? 'description' : key;
        info[key] = channel[channelKey];
      }
    }
    return {
      'id': id,
      'title': title,
      'cmd': command,
      'season': season,
      'episodeNum': episodeNumber,
      'info': info,
    };
  }

  bool _isParsedEpisodeCompatible(Map parsed, Map<String, Object?> channel) {
    final parsedId = _string(parsed['id']).trim();
    final cachedId = _string(channel['channelId']).trim();
    if (parsedId.isNotEmpty && cachedId.isNotEmpty) return parsedId == cachedId;
    final parsedCommand = _string(parsed['cmd']).trim();
    final cachedCommand = _string(channel['cmd']).trim();
    return parsedCommand.isNotEmpty && cachedCommand.isNotEmpty && parsedCommand == cachedCommand;
  }

  String _extractSeason(String title) => _firstMatch(title, const [
        r'\bseason\s*(\d+)\b',
        r'\bS(\d{1,2})(?=\b|E\d+)',
        r'\b(\d{1,2})x\d{1,3}\b',
      ]) ?? '1';

  String _extractEpisode(String title) => _firstMatch(title, const [
        r'\bepisode\s*(\d+)\b',
        r'\bE(\d{1,3})\b',
        r'\b\d{1,2}x(\d{1,3})\b',
      ]) ?? '';

  String? _firstMatch(String input, List<String> patterns) {
    for (final pattern in patterns) {
      final match = RegExp(pattern, caseSensitive: false).firstMatch(input);
      if (match != null && (match.group(1) ?? '').isNotEmpty) return match.group(1);
    }
    return null;
  }

  String _string(Object? value) => value == null ? '' : '$value';
  String? _nonBlank(Object? value) {
    final text = _string(value).trim();
    return text.isEmpty ? null : text;
  }
}

class _EpisodeCacheRow {
  const _EpisodeCacheRow({required this.accountId, required this.categoryId, required this.seriesId, required this.cachedAt, required this.channel});
  final String accountId;
  final String categoryId;
  final String seriesId;
  final int cachedAt;
  final Map<String, Object?> channel;
}

class _EpisodeSnapshotRow {
  const _EpisodeSnapshotRow({required this.accountId, required this.categoryId, required this.seriesId, required this.episodesJson});
  final String accountId;
  final String categoryId;
  final String seriesId;
  final String episodesJson;
}

class BingeWatchServiceContract {
  const BingeWatchServiceContract();

  List<String> startsAtWatchedEpisode() {
    final ordered = _orderSeasonEpisodes(
      '2',
      const [
        _BingeEpisode('s1e1', 'Episode 1', '1', '1'),
        _BingeEpisode('s2e1', 'Episode 1', '2', '1'),
        _BingeEpisode('s2e2', 'Episode 2', '2', '2'),
        _BingeEpisode('s2e3', 'Episode 3', '2', '3'),
      ],
      watchSeason: '2',
      watchedEpisodeId: 's2e2',
      watchedEpisodeNumber: '2',
    );
    return ordered.map((episode) => episode.id).toList();
  }

  List<String> ignoresWatchStateFromOtherSeason() =>
      _orderSeasonEpisodes(
        '2',
        const [
          _BingeEpisode('s2e1', 'Episode 1', '2', '1'),
          _BingeEpisode('s2e2', 'Episode 2', '2', '2'),
        ],
        watchSeason: '1',
        watchedEpisodeId: 's1e2',
        watchedEpisodeNumber: '2',
      ).map((episode) => episode.id).toList();

  List<String> startsAtSeasonFirstEpisode() =>
      _orderSeasonEpisodes(
        '2',
        const [
          _BingeEpisode('s2e1', 'Episode 1', '2', '1'),
          _BingeEpisode('s2e2', 'Episode 2', '2', '2'),
          _BingeEpisode('s2e3', 'Episode 3', '2', '3'),
        ],
        watchSeason: '1',
        watchedEpisodeId: 's1e3',
        watchedEpisodeNumber: '3',
      ).map((episode) => episode.id).toList();

  Map<String, Object?> createsAndRendersSession() {
    final session = _createSession(
      accountId: 'account-1',
      seriesId: 'series-1',
      season: 'S02',
      episodes: const [
        _BingeEpisode('s2e3', 'Episode 3', '2', '3'),
        _BingeEpisode('s1e1', 'Episode 1', '1', '1'),
        _BingeEpisode('s2e1', 'Episode 1', '2', '1'),
        _BingeEpisode('s2e2', 'Episode 2', '2', '2'),
      ],
    );
    final token = session?.token ?? '';
    final playlistUrl = _playlistUrl(token);
    final playlist = session == null ? '' : _renderPlaylist(session);
    final offsetUrl = session == null
        ? ''
        : _playlistUrl(_offsetSession(session, 's2e2')?.token ?? '');
    return {
      'tokenNotBlank': token.trim().isNotEmpty,
      'playlistUrlContainsSessionRoute': playlistUrl.contains('bingewatch.m3u8?token='),
      'episodeIds': session?.episodes.map((episode) => episode.id).toList() ?? const [],
      'playlistStartsWithHeader': playlist.startsWith('#EXTM3U'),
      'hasFirstEpisodeLabel': playlist.contains('Season 2 - Episode 1'),
      'hasEpisodeId': playlist.contains('episodeId=s2e1'),
      'offsetUrlNotBlank': offsetUrl.trim().isNotEmpty,
      'missingTokenOffsetUrl': _playlistUrl('', startEpisodeId: 's2e2'),
      'missingTokenItemsEmpty': _playlistItems(null).isEmpty,
      'missingTokenPlaylist': _renderPlaylist(null),
    };
  }

  Map<String, Object?> rejectsInvalidSessionInputs() {
    const episodes = [_BingeEpisode('e1', 'Episode 1', '1', '1')];
    final nullAccount = _createSession(
      accountId: null, seriesId: 'series', season: '1', episodes: episodes,
    );
    final blankSeries = _createSession(
      accountId: 'account', seriesId: '', season: '1', episodes: episodes,
    );
    final malformedSeason = _createSession(
      accountId: 'account', seriesId: 'series', season: 'x', episodes: episodes,
    );
    final noMatchingSeason = _createSession(
      accountId: 'account', seriesId: 'series', season: '2', episodes: episodes,
    );
    return {
      'nullAccountToken': nullAccount?.token ?? '',
      'blankSeriesToken': blankSeries?.token ?? '',
      'malformedSeasonToken': malformedSeason?.token ?? '',
      'noMatchingSeasonToken': noMatchingSeason?.token ?? '',
      'emptyTokenUrl': _playlistUrl(''),
    };
  }

  List<_BingeEpisode> _orderSeasonEpisodes(
    String selectedSeason,
    List<_BingeEpisode> episodes, {
    String? watchSeason,
    String? watchedEpisodeId,
    String? watchedEpisodeNumber,
  }) {
    final targetSeason = _normalizeNumber(selectedSeason);
    if (targetSeason.isEmpty) return const [];
    final ordered = episodes.where((episode) {
      final season = _normalizeNumber(episode.season.isEmpty ? '1' : episode.season);
      return season == targetSeason && episode.id.trim().isNotEmpty;
    }).toList()
      ..sort((a, b) {
        final seasonOrder = _numberOr(a.season, 1).compareTo(_numberOr(b.season, 1));
        if (seasonOrder != 0) return seasonOrder;
        final episodeOrder = _numberOr(a.episodeNumber, 0x7fffffff)
            .compareTo(_numberOr(b.episodeNumber, 0x7fffffff));
        return episodeOrder != 0
            ? episodeOrder
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    if (ordered.isEmpty || _normalizeNumber(watchSeason ?? '') != targetSeason) {
      return ordered;
    }
    final id = watchedEpisodeId?.trim() ?? '';
    final number = _normalizeNumber(watchedEpisodeNumber ?? '');
    var start = -1;
    for (var i = 0; i < ordered.length; i++) {
      if (id.isNotEmpty && ordered[i].id == id) {
        start = i;
        break;
      }
      if (number.isNotEmpty && _normalizeNumber(ordered[i].episodeNumber) == number) {
        start = i;
        break;
      }
    }
    return start > 0 ? ordered.sublist(start) : ordered;
  }

  _BingeSession? _createSession({
    required String? accountId,
    required String seriesId,
    required String season,
    required List<_BingeEpisode> episodes,
  }) {
    if (accountId == null || accountId.trim().isEmpty || seriesId.trim().isEmpty ||
        episodes.isEmpty || _normalizeNumber(season).isEmpty) {
      return null;
    }
    final ordered = _orderSeasonEpisodes(season, episodes);
    if (ordered.isEmpty) return null;
    final token = 'session-${DateTime.now().microsecondsSinceEpoch}';
    return _BingeSession(token: token, season: _normalizeNumber(season), episodes: ordered);
  }

  _BingeSession? _offsetSession(_BingeSession session, String startEpisodeId) {
    final start = session.episodes.indexWhere((episode) => episode.id == startEpisodeId);
    if (start <= 0) return session;
    return _BingeSession(
      token: 'offset-${DateTime.now().microsecondsSinceEpoch}',
      season: session.season,
      episodes: session.episodes.sublist(start),
    );
  }

  String _playlistUrl(String token, {String? startEpisodeId}) {
    if (token.trim().isEmpty) return '';
    return 'http://127.0.0.1/bingewatch.m3u8?token=$token';
  }

  List<_BingeEpisode> _playlistItems(_BingeSession? session) =>
      session?.episodes ?? const [];

  String _renderPlaylist(_BingeSession? session) {
    if (session == null) return '';
    final out = StringBuffer('#EXTM3U\n');
    for (final episode in session.episodes) {
      final season = _normalizeNumber(episode.season);
      final number = _normalizeNumber(episode.episodeNumber);
      out.writeln('#EXTINF:-1,Season ${season.isEmpty ? '1' : season} - Episode ${number.isEmpty ? '-' : number}');
      out.writeln('http://127.0.0.1/bingwatch?token=${session.token}&episodeId=${episode.id}');
    }
    return out.toString();
  }

  String _normalizeNumber(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    return int.tryParse(digits)?.toString() ?? '';
  }

  int _numberOr(String value, int fallback) =>
      int.tryParse(_normalizeNumber(value)) ?? fallback;
}

class _BingeEpisode {
  const _BingeEpisode(this.id, this.name, this.season, this.episodeNumber);
  final String id;
  final String name;
  final String season;
  final String episodeNumber;
}

class _BingeSession {
  const _BingeSession({required this.token, required this.season, required this.episodes});
  final String token;
  final String season;
  final List<_BingeEpisode> episodes;
}
