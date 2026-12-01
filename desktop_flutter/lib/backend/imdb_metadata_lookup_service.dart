import 'imdb_metadata_cache.dart';
import 'imdb_metadata_id_resolver.dart';
import 'imdb_metadata_json_mappers.dart';
import 'imdb_metadata_request_utils.dart';
import 'imdb_metadata_text_utils.dart';
import 'imdb_remote_metadata_parsers.dart';
import 'imdb_suggestion_helpers.dart';
import 'imdb_tmdb_localization.dart';
import 'imdb_tvmaze_episode_index.dart';

typedef ImdbMetadataGet = String Function(String url);

/// Best-effort IMDb, Cinemeta, TVMaze, and TMDB metadata lookup.
class ImdbMetadataLookupService {
  ImdbMetadataLookupService({
    required this._get,
    ImdbMetadataCache? cache,
  }) : _cache = cache ?? ImdbMetadataCache();

  final ImdbMetadataGet _get;
  final ImdbMetadataCache _cache;

  Map<String, Object?> findBestEffortDetails(
    String rawTitle,
    String preferredImdbId, {
    List<String> fuzzyHints = const [],
    bool moviePreferred = false,
    required bool thumbnailsEnabled,
    String languageTag = 'en-US',
    String tmdbBearerToken = '',
  }) {
    if (rawTitle.trim().isEmpty && preferredImdbId.trim().isEmpty) return {};
    if (!thumbnailsEnabled && preferredImdbId.trim().isEmpty) return {};

    final queries = ImdbMetadataTextUtils.buildSearchQueries(
      rawTitle,
      fuzzyHints: fuzzyHints,
    );
    final cacheKey = _cacheKey(
      moviePreferred,
      languageTag,
      preferredImdbId,
      queries,
    );
    final cached = _cache.read(cacheKey);
    if (cached != null) return cached;

    final candidate = ImdbSuggestionHelpers.searchBestCandidate(
      queries,
      get: _safeGet,
    );
    final preferredIsConsistent = _isPreferredIdConsistent(
      preferredImdbId,
      queries,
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
      'name',
      'cover',
      'cast',
      'genre',
      'releaseDate',
    ]);
    final pageUrl = ImdbMetadataRequestUtils.withLanguageQuery(
      'https://www.imdb.com/title/$imdbId/',
      languageTag,
    );
    final page = ImdbRemoteMetadataParsers.parseImdbTitleDetails(
      _safeGet(pageUrl),
    );
    _mergePresent(details, page, const [
      'name',
      'cover',
      'plot',
      'cast',
      'director',
      'genre',
      'releaseDate',
      'rating',
    ]);

    final primaryIsSeries = !moviePreferred;
    final primary = _fetchCinemeta(imdbId, series: primaryIsSeries);
    final secondary = _fetchCinemeta(imdbId, series: !primaryIsSeries);
    _mergeMissing(details, primary);
    _mergeMissing(details, secondary);

    ImdbTmdbLocalization.apply(
      details: details,
      primaryMeta: primary,
      secondaryMeta: secondary,
      moviePreferred: moviePreferred,
      languageTag: languageTag,
      bearerToken: tmdbBearerToken,
      send: (url, headers) {
        final responseBody = _safeGet(url);
        return (
          statusCode: responseBody.isEmpty ? 404 : 200,
          body: responseBody,
        );
      },
    );
    _cache.write(cacheKey, details, moviePreferred: moviePreferred);
    return _copy(details);
  }

  Map<String, Object?> findBestEffortMovieDetails(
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

  Map<String, Object?> _fetchCinemeta(String imdbId, {required bool series}) {
    final mediaType = series ? 'series' : 'movie';
    final body = _safeGet(
      'https://v3-cinemeta.strem.io/meta/$mediaType/$imdbId.json',
    );
    final metadata = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      body,
      series: series,
    );
    if (!series) return metadata;
    final episodes = metadata['episodesMeta'];
    if (episodes is! List || episodes.isEmpty) return metadata;
    final hasEpisodePlot = ImdbMetadataJsonMappers.hasAnyEpisodePlot(episodes);
    if (hasEpisodePlot) return metadata;
    final rows = ImdbRemoteMetadataParsers.fetchTvMazeEpisodes(
      imdbId: imdbId,
      seriesName: _string(metadata['name']),
      get: _safeGet,
    );
    final index = ImdbTvmazeEpisodeIndex.fromRows(rows);
    for (final value in episodes) {
      if (value is! Map<String, Object?>) continue;
      final match = index.match(value);
      if (match != null) ImdbTvmazeEpisodeIndex.applyMatch(value, match);
    }
    return metadata;
  }

  bool _isPreferredIdConsistent(String preferredId, List<String> queries) {
    if (!ImdbMetadataIdResolver.isLikelyImdbId(preferredId)) return false;
    if (queries.isEmpty) return true;
    final series = _fetchCinemeta(preferredId, series: true);
    final movie = _fetchCinemeta(preferredId, series: false);
    final page = ImdbRemoteMetadataParsers.parseImdbTitleDetails(
      _safeGet(
        ImdbMetadataRequestUtils.withLanguageQuery(
          'https://www.imdb.com/title/$preferredId/',
        ),
      ),
    );
    final resolvedName = ImdbMetadataTextUtils.firstNonBlank([
      _string(series['name']),
      _string(movie['name']),
      _string(page['name']),
    ]);
    if (resolvedName.isEmpty) return true;
    return queries.any(
      (query) =>
          ImdbMetadataTextUtils.titleSimilarity(query, resolvedName) >= 0.5,
    );
  }

  String _cacheKey(
    bool moviePreferred,
    String languageTag,
    String preferredId,
    List<String> queries,
  ) => [
    moviePreferred ? 'movie' : 'series',
    languageTag,
    preferredId.trim().toLowerCase(),
    ...queries.map(ImdbMetadataTextUtils.normalizeTitle),
  ].join('|');

  String _safeGet(String url) {
    try {
      return ImdbMetadataRequestUtils.limitBody(_get(url));
    } catch (_) {
      return '';
    }
  }

  void _mergePresent(
    Map<String, Object?> target,
    Map<String, Object?> source,
    List<String> keys,
  ) {
    for (final key in keys) {
      ImdbMetadataJsonMappers.mergeIfPresent(target, source, key);
    }
  }

  void _mergeMissing(Map<String, Object?> target, Map<String, Object?> source) {
    for (final key in const [
      'name',
      'cover',
      'plot',
      'cast',
      'director',
      'genre',
      'releaseDate',
      'rating',
      'imdbUrl',
    ]) {
      ImdbMetadataJsonMappers.mergeMissing(target, source, key);
    }
    ImdbMetadataJsonMappers.mergeCinemetaEpisodeRows(target, source, false);
  }

  static Map<String, Object?> _copy(Map<String, Object?> value) =>
      ImdbMetadataCache.copyDetails(value);

  static String _string(Object? value) => value == null ? '' : '$value';
}
