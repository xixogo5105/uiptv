import 'dart:convert';

import 'package:http/http.dart' as http;

import 'imdb_metadata_cache.dart';
import 'imdb_metadata_id_resolver.dart';
import 'imdb_metadata_json_mappers.dart';
import 'imdb_metadata_request_utils.dart';
import 'imdb_metadata_text_utils.dart';
import 'imdb_remote_metadata_parsers.dart';
import 'imdb_suggestion_helpers.dart';
import 'imdb_tvmaze_episode_index.dart';

typedef AsyncMetadataGet = Future<http.Response> Function(
  Uri uri,
  Map<String, String> headers,
);

/// Async HTTP adapter for the Java IMDb metadata behavior.
///
/// The pure parsing and mapping rules are shared with the synchronous
/// thumbnail service; this adapter lets Shelf handlers use normal async HTTP
/// without blocking the Flutter event loop.
class AsyncImdbMetadataLookupService {
  AsyncImdbMetadataLookupService({
    required AsyncMetadataGet get,
    ImdbMetadataCache? cache,
  }) : _get = get,
       _cache = cache ?? ImdbMetadataCache();

  final AsyncMetadataGet _get;
  final ImdbMetadataCache _cache;

  Future<Map<String, Object?>> findBestEffortDetails(
    String rawTitle,
    String preferredImdbId, {
    List<String> fuzzyHints = const [],
    bool moviePreferred = false,
    required bool thumbnailsEnabled,
    String languageTag = 'en-US',
    String tmdbBearerToken = '',
  }) async {
    if (rawTitle.trim().isEmpty && preferredImdbId.trim().isEmpty) return {};
    if (!thumbnailsEnabled && preferredImdbId.trim().isEmpty) return {};
    final queries = ImdbMetadataTextUtils.buildSearchQueries(
      rawTitle,
      fuzzyHints: fuzzyHints,
    );
    final cacheKey = [
      moviePreferred ? 'movie' : 'series',
      languageTag,
      preferredImdbId.trim().toLowerCase(),
      ...queries.map(ImdbMetadataTextUtils.normalizeTitle),
    ].join('|');
    final cached = _cache.read(cacheKey);
    if (cached != null) return cached;

    final candidate = await _searchBestCandidate(queries);
    final preferredIsConsistent = await _isPreferredIdConsistent(
      preferredImdbId,
      queries,
      languageTag,
    );
    final imdbId = ImdbMetadataIdResolver.resolvePreferredId(
      preferredId: preferredImdbId,
      candidateId: _string(candidate['tmdb']),
      preferredIsConsistent: preferredIsConsistent,
    );
    final details = ImdbMetadataIdResolver.initializeDetails(imdbId);
    if (imdbId.isEmpty || !thumbnailsEnabled) {
      _cache.write(cacheKey, details, moviePreferred: moviePreferred);
      return details;
    }

    _mergePresent(details, candidate, const [
      'name', 'cover', 'cast', 'genre', 'releaseDate',
    ]);
    final page = await _fetch(
      ImdbMetadataRequestUtils.withLanguageQuery(
        'https://www.imdb.com/title/$imdbId/',
        languageTag,
      ),
      const {
        'User-Agent': 'Mozilla/5.0',
        'Accept-Language': 'en-US,en;q=0.8',
      },
    );
    _mergePresent(
      details,
      ImdbRemoteMetadataParsers.parseImdbTitleDetails(page.body),
      const ['name', 'cover', 'plot', 'cast', 'director', 'genre', 'releaseDate', 'rating'],
    );

    final primary = await _fetchCinemeta(
      imdbId,
      series: !moviePreferred,
      seriesName: rawTitle,
    );
    final secondary = await _fetchCinemeta(
      imdbId,
      series: moviePreferred,
      seriesName: rawTitle,
    );
    _mergeMissing(details, primary);
    _mergeMissing(details, secondary);
    await _applyTmdbLocalization(
      details: details,
      primaryMeta: primary,
      secondaryMeta: secondary,
      moviePreferred: moviePreferred,
      languageTag: languageTag,
      bearerToken: tmdbBearerToken,
    );
    _cache.write(cacheKey, details, moviePreferred: moviePreferred);
    return ImdbMetadataCache.copyDetails(details);
  }

  Future<Map<String, Object?>> findBestEffortMovieDetails(
    String rawTitle,
    String preferredImdbId, {
    List<String> fuzzyHints = const [],
    required bool thumbnailsEnabled,
    String languageTag = 'en-US',
    String tmdbBearerToken = '',
  }) => findBestEffortDetails(
    rawTitle,
    preferredImdbId,
    fuzzyHints: fuzzyHints,
    moviePreferred: true,
    thumbnailsEnabled: thumbnailsEnabled,
    languageTag: languageTag,
    tmdbBearerToken: tmdbBearerToken,
  );

  void clearCache() => _cache.clear();

  Future<Map<String, Object?>> _searchBestCandidate(List<String> queries) async {
    if (queries.isEmpty) return {};
    final primary = ImdbMetadataTextUtils.normalizeTitle(queries.first);
    if (primary.isEmpty) return {};
    Map<String, Object?> best = {};
    var bestScore = -0x7fffffff;
    for (final query in queries) {
      final normalized = ImdbMetadataTextUtils.normalizeTitle(query);
      if (normalized.isEmpty) continue;
      final first = normalized.substring(0, 1).toLowerCase();
      final bucket = RegExp(r'^[a-z0-9]$').hasMatch(first) ? first : 'x';
      final response = await _fetch(
        'https://v2.sg.media-imdb.com/suggestion/$bucket/${Uri.encodeComponent(query)}.json',
      );
      if (response.body.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is! Map || decoded['d'] is! List) continue;
        final candidates = (decoded['d'] as List)
            .whereType<Map>()
            .map((row) => Map<String, Object?>.from(row))
            .toList(growable: false);
        final candidate = ImdbSuggestionHelpers.findBestInSuggestions(
          candidates,
          normalized,
        );
        if (_string(candidate['tmdb']).trim().isEmpty) continue;
        var score = ImdbMetadataJsonMappers.scoreCandidate(
          primary,
          _string(candidate['name']),
          _string(candidate['genre']),
        );
        if (normalized == primary) score += 5;
        if (score > bestScore) {
          best = candidate;
          bestScore = score;
        }
      } on Object {
        continue;
      }
    }
    return best;
  }

  Future<bool> _isPreferredIdConsistent(
    String preferredId,
    List<String> queries,
    String languageTag,
  ) async {
    if (!ImdbMetadataIdResolver.isLikelyImdbId(preferredId)) return false;
    if (queries.isEmpty) return true;
    final series = await _fetchCinemeta(preferredId, series: true, seriesName: '');
    final movie = await _fetchCinemeta(preferredId, series: false, seriesName: '');
    final page = await _fetch(
      ImdbMetadataRequestUtils.withLanguageQuery(
        'https://www.imdb.com/title/$preferredId/',
        languageTag,
      ),
      const {'User-Agent': 'Mozilla/5.0'},
    );
    final pageDetails = ImdbRemoteMetadataParsers.parseImdbTitleDetails(page.body);
    final resolvedName = ImdbMetadataTextUtils.firstNonBlank([
      _string(series['name']),
      _string(movie['name']),
      _string(pageDetails['name']),
    ]);
    if (resolvedName.isEmpty) return true;
    return queries.any(
      (query) => ImdbMetadataTextUtils.titleSimilarity(query, resolvedName) >= 0.5,
    );
  }

  Future<Map<String, Object?>> _fetchCinemeta(
    String imdbId, {
    required bool series,
    required String seriesName,
  }) async {
    final mediaType = series ? 'series' : 'movie';
    final response = await _fetch(
      'https://v3-cinemeta.strem.io/meta/$mediaType/$imdbId.json',
    );
    final metadata = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      response.body,
      series: series,
    );
    if (!series) return metadata;
    final episodes = metadata['episodesMeta'];
    if (episodes is! List || episodes.isEmpty ||
        ImdbMetadataJsonMappers.hasAnyEpisodePlot(episodes)) {
      return metadata;
    }
    final showName = _firstNonBlank(_string(metadata['name']), seriesName);
    final search = await _fetch(
      'https://api.tvmaze.com/search/shows?q=${Uri.encodeQueryComponent(showName)}',
    );
    if (showName.trim().isEmpty || search.body.trim().isEmpty) return metadata;
    try {
      final decoded = jsonDecode(search.body);
      if (decoded is! List) return metadata;
      final rows = decoded.whereType<Map>().toList(growable: false);
      var showId = -1;
      for (final row in rows) {
        final show = row['show'];
        if (show is! Map) continue;
        final externals = show['externals'];
        if (externals is Map && _string(externals['imdb']).toLowerCase() == imdbId.toLowerCase()) {
          showId = int.tryParse(_string(show['id'])) ?? -1;
          break;
        }
      }
      if (showId <= 0) {
        var score = -0x7fffffff;
        for (final row in rows) {
          final show = row['show'];
          if (show is! Map) continue;
          final candidateScore = ImdbMetadataJsonMappers.scoreCandidate(
            ImdbMetadataTextUtils.normalizeTitle(showName),
            _string(show['name']),
            _string(show['type']),
          );
          if (candidateScore > score) {
            showId = int.tryParse(_string(show['id'])) ?? -1;
            score = candidateScore;
          }
        }
      }
      if (showId <= 0) return metadata;
      final episodeResponse = await _fetch('https://api.tvmaze.com/shows/$showId/episodes');
      final episodeDecoded = jsonDecode(episodeResponse.body);
      if (episodeDecoded is! List) return metadata;
      final tvmazeRows = episodeDecoded.whereType<Map>()
          .take(ImdbMetadataRequestUtils.maxEpisodeRows)
          .map((row) => Map<String, Object?>.from(row)).toList(growable: false);
      final index = ImdbTvmazeEpisodeIndex.fromRows(tvmazeRows);
      for (final value in episodes) {
        if (value is! Map<String, Object?>) continue;
        final match = index.match(value);
        if (match != null) ImdbTvmazeEpisodeIndex.applyMatch(value, match);
      }
    } on Object {
      return metadata;
    }
    return metadata;
  }

  Future<void> _applyTmdbLocalization({
    required Map<String, Object?> details,
    required Map<String, Object?> primaryMeta,
    required Map<String, Object?> secondaryMeta,
    required bool moviePreferred,
    required String languageTag,
    required String bearerToken,
  }) async {
    if (languageTag.trim().isEmpty) return;
    final tmdbId = ImdbMetadataRequestUtils.resolveTmdbMediaId(primaryMeta, secondaryMeta);
    if (tmdbId.isEmpty) return;
    final primaryType = moviePreferred ? 'movie' : 'tv';
    final secondaryType = moviePreferred ? 'tv' : 'movie';
    if (!languageTag.toLowerCase().startsWith('en')) {
      final primary = await _tmdbDetails(tmdbId, primaryType, languageTag, bearerToken);
      final secondary = await _tmdbDetails(tmdbId, secondaryType, languageTag, bearerToken);
      final selected = primary.isNotEmpty ? primary : secondary;
      if (selected.isNotEmpty) {
        final localized = <String, Object?>{};
        ImdbMetadataJsonMappers.populateTmdbLocalizedDetails(localized, selected);
        ImdbMetadataJsonMappers.applyLocalizedTmdbFields(details, localized);
      }
    }
    if (moviePreferred || bearerToken.trim().isEmpty) return;
    final rawEpisodes = details['episodesMeta'];
    if (rawEpisodes is! List) return;
    final episodeRows = rawEpisodes.whereType<Map>()
        .map((row) => Map<String, Object?>.from(row)).toList();
    final indexed = ImdbTvmazeEpisodeIndex.indexBySeasonEpisode(episodeRows);
    for (final season in ImdbMetadataRequestUtils.collectTmdbSeasons(indexed.keys)) {
      final episodes = await _tmdbSeasonEpisodes(tmdbId, season, languageTag, bearerToken);
      for (final episode in episodes) {
        ImdbMetadataJsonMappers.mergeLocalizedEpisode(indexed, season, episode);
      }
    }
    details['episodesMeta'] = episodeRows;
  }

  Future<Map<String, Object?>> _tmdbDetails(
    String tmdbId,
    String mediaType,
    String languageTag,
    String bearerToken,
  ) async {
    if (bearerToken.trim().isEmpty) return {};
    final response = await _fetch(
      ImdbMetadataRequestUtils.buildLocalizedUrl(tmdbId, mediaType, languageTag),
      ImdbMetadataRequestUtils.buildHeaders(bearerToken, languageTag),
    );
    if (response.statusCode != 200 || response.body.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(response.body);
      return decoded is Map ? Map<String, Object?>.from(decoded) : <String, Object?>{};
    } on Object {
      return {};
    }
  }

  Future<List<Map<String, Object?>>> _tmdbSeasonEpisodes(
    String tmdbId,
    String season,
    String languageTag,
    String bearerToken,
  ) async {
    final url = 'https://api.themoviedb.org/3/tv/${Uri.encodeComponent(tmdbId)}'
        '/season/${Uri.encodeComponent(season)}?language=${Uri.encodeQueryComponent(languageTag)}';
    final response = await _fetch(
      url,
      ImdbMetadataRequestUtils.buildHeaders(bearerToken, languageTag),
    );
    if (response.statusCode != 200 || response.body.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['episodes'] is! List) return const [];
      return (decoded['episodes'] as List).whereType<Map>()
          .take(ImdbMetadataRequestUtils.maxEpisodeRows)
          .map((row) => Map<String, Object?>.from(row)).toList(growable: false);
    } on Object {
      return const [];
    }
  }

  Future<({int statusCode, String body})> _fetch(
    String url, [
    Map<String, String> headers = const {'User-Agent': 'Mozilla/5.0'},
  ]) async {
    try {
      final response = await _get(Uri.parse(url), headers).timeout(const Duration(seconds: 8));
      if (response.bodyBytes.length > ImdbMetadataRequestUtils.maxMetadataBodyCharacters) {
        return (statusCode: response.statusCode, body: '');
      }
      return (
        statusCode: response.statusCode,
        body: ImdbMetadataRequestUtils.limitBody(utf8.decode(response.bodyBytes, allowMalformed: true)),
      );
    } on Object {
      return (statusCode: 0, body: '');
    }
  }

  void _mergePresent(Map<String, Object?> target, Map<String, Object?> source, List<String> keys) {
    for (final key in keys) {
      ImdbMetadataJsonMappers.mergeIfPresent(target, source, key);
    }
  }

  void _mergeMissing(Map<String, Object?> target, Map<String, Object?> source) {
    for (final key in const [
      'name', 'cover', 'plot', 'cast', 'director', 'genre', 'releaseDate', 'rating', 'imdbUrl',
    ]) {
      ImdbMetadataJsonMappers.mergeMissing(target, source, key);
    }
    ImdbMetadataJsonMappers.mergeCinemetaEpisodeRows(target, source, false);
  }

  static String _firstNonBlank(String first, String second) =>
      first.trim().isNotEmpty ? first : second;

  static String _string(Object? value) => value == null ? '' : '$value';
}
