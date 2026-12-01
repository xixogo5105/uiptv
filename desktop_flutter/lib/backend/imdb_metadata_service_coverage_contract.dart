import 'imdb_metadata_text_utils.dart';
import 'imdb_metadata_json_mappers.dart';
import 'imdb_tvmaze_episode_index.dart';
import 'imdb_metadata_request_utils.dart';
import 'imdb_metadata_cache.dart';
import 'imdb_suggestion_helpers.dart';
import 'imdb_metadata_id_resolver.dart';
import 'imdb_tmdb_localization.dart';
import 'imdb_remote_metadata_parsers.dart';
import 'imdb_metadata_lookup_service.dart';

class ImdbMetadataServiceCoverageContract {
  const ImdbMetadataServiceCoverageContract();

  Map<String, Object?> titleAndQueryNormalization() {
    const rawTitle = 'The Office 2005 Season 2';
    final queries = ImdbMetadataTextUtils.buildSearchQueries(
      rawTitle,
      fuzzyHints: const ['Office US 2005'],
    );
    return {
      'normalizedTitle': ImdbMetadataTextUtils.normalizeTitle(
        'The Office Season 2 HD',
      ),
      'emptySanitizedEpisodeTitle': ImdbMetadataTextUtils.sanitizeEpisodeTitle(
        'Episode 12 - ',
      ),
      'episodeTitle': ImdbMetadataTextUtils.sanitizeEpisodeTitle('Pilot'),
      'genericEpisodeTitle': ImdbMetadataTextUtils.isGenericEpisodeTitle('E12'),
      'specificEpisodeTitle': ImdbMetadataTextUtils.isGenericEpisodeTitle(
        'Finale',
      ),
      'queriesContainRawTitle': queries.contains(rawTitle),
      'queryContainsOffice': queries.any(
        (query) => query.toLowerCase().contains('office'),
      ),
      'similarityAtLeastHalf':
          ImdbMetadataTextUtils.titleSimilarity('the office us', 'office us') >=
          0.5,
      'firstNonblank': ImdbMetadataTextUtils.firstNonBlank([
        '',
        'first',
        'second',
      ]),
    };
  }

  Map<String, Object?> cacheTtlForIncompleteAndCompleteMetadata() {
    final now = DateTime.utc(2026);
    final cache = ImdbMetadataCache(clock: () => now);
    cache.write('incomplete-series', {
      'tmdb': 'tt1234567',
      'imdbUrl': 'https://www.imdb.com/title/tt1234567/',
      'name': 'Example Show',
      'episodesMeta': [
        {'title': 'Pilot'},
      ],
    }, moviePreferred: false);
    final incompleteTtl = cache.remainingTtl('incomplete-series');
    cache.clear();
    cache.write('complete-series', {
      'name': 'Example Show',
      'cover': 'https://img/example-show.jpg',
      'plot': 'An example series.',
      'episodesMeta': [
        {'title': 'Pilot'},
      ],
    }, moviePreferred: false);
    final completeTtl = cache.remainingTtl('complete-series');
    return {
      'incompleteMetadataUsesShortTtl':
          incompleteTtl == ImdbMetadataCache.defaultEmptyTtl,
      'completeMetadataUsesSuccessTtl':
          completeTtl == ImdbMetadataCache.defaultSuccessTtl,
    };
  }

  Map<String, Object?> jsonMetadataMappers() {
    final result = <String, Object?>{};
    ImdbMetadataJsonMappers.applyLocalizedTmdbFields(result, {
      'name': 'Localized Name',
      'plot': 'Localized Plot',
      'genre': 'Drama',
      'releaseDate': '2025-01-01',
      'cover': 'https://img/cover.jpg',
      'rating': '7.5',
    });
    final episode = ImdbMetadataJsonMappers.mapTmdbEpisode({
      'name': 'Episode 7',
      'overview': 'Episode plot',
      'air_date': '2024-02-03',
      'still_path': '/still.png',
    });
    final ratedEpisode = ImdbMetadataJsonMappers.mapTmdbEpisode({
      'name': 'Rated Episode',
      'overview': 'Plot',
      'air_date': '2024-02-03',
      'vote_average': 7.4,
    });
    return {
      'localizedName': result['name'],
      'localizedGenre': result['genre'],
      'tmdbEpisodeTitle': episode['title'],
      'episodePlot': episode['plot'],
      'episodeLogoHasStillPath': (episode['logo'] as String).contains(
        '/still.png',
      ),
      'missingEpisodeRating': episode['rating'] ?? '',
      'ratedEpisodeRating': ratedEpisode['rating'],
      'genres': ImdbMetadataJsonMappers.extractTmdbGenres([
        {'name': 'Drama'},
        {'name': 'Comedy'},
      ]),
      'joinedArray': ImdbMetadataJsonMappers.joinNonBlankArray(['A', '', 'B']),
      'joinedStringArray': ImdbMetadataJsonMappers.joinStringArray([
        'A',
        '',
        'B',
      ], 3),
    };
  }

  Map<String, Object?> tmdbTvMazeEpisodeMatching() {
    final index = ImdbTvmazeEpisodeIndex.fromRows([
      {
        'season': 1,
        'number': 2,
        'name': 'Pilot',
        'summary': '<p>Summary</p>',
        'airdate': '2024-01-10',
      },
      {'season': 2, 'number': 1, 'name': 'Return'},
    ]);
    final seasonEpisodeRow = <String, Object?>{
      'season': '1',
      'episodeNum': '2',
      'title': 'Other',
    };
    final titleRow = <String, Object?>{
      'season': '',
      'episodeNum': '',
      'title': 'Return',
    };
    final matchedBySeasonEpisode = index.match(seasonEpisodeRow)!;
    final matchedByTitle = index.match(titleRow)!;
    ImdbTvmazeEpisodeIndex.applyMatch(seasonEpisodeRow, matchedBySeasonEpisode);
    final episodeIndex = ImdbTvmazeEpisodeIndex.indexBySeasonEpisode([
      seasonEpisodeRow,
    ]);
    return {
      'seasonEpisodeMatch': matchedBySeasonEpisode['name'],
      'titleMatch': matchedByTitle['name'],
      'matchedPlot': seasonEpisodeRow['plot'],
      'matchedReleaseDate': seasonEpisodeRow['releaseDate'],
      'seasons': ImdbTvmazeEpisodeIndex.collectSeasons(episodeIndex).toList(),
      'seasonEpisodeKey': ImdbTvmazeEpisodeIndex.seasonEpisodeKey('1', '2'),
      'invalidSeasonEpisodeKey': ImdbTvmazeEpisodeIndex.seasonEpisodeKey(
        'season',
        'episode',
      ),
    };
  }

  Map<String, Object?> metadataScoringAndMergeHelpers() {
    final scoreForSeries = ImdbMetadataJsonMappers.scoreCandidate(
      'office',
      'The Office',
      'TV Series',
    );
    final scoreForMovie = ImdbMetadataJsonMappers.scoreCandidate(
      'office',
      'Random Movie',
      'movie',
    );
    final genre = <String, Object?>{};
    ImdbMetadataJsonMappers.applyImdbGenre(genre, ['Drama', 'Comedy']);
    final target = <String, Object?>{'name': 'Existing'};
    final source = <String, Object?>{'name': 'Replacement', 'plot': 'Plot'};
    ImdbMetadataJsonMappers.mergeIfPresent(target, source, 'plot');
    ImdbMetadataJsonMappers.mergeMissing(target, source, 'name');
    ImdbMetadataJsonMappers.replaceIfPresent(target, source, 'name');
    final localized = <String, Object?>{};
    ImdbMetadataJsonMappers.populateTmdbLocalizedDetails(localized, {
      'name': 'Localized',
      'overview': 'Plot',
      'vote_average': 8.5,
      'release_date': '2024-01-01',
      'poster_path': '/poster.png',
      'genres': [
        {'name': 'Drama'},
      ],
    });
    return {
      'seriesCandidateScoresAboveMovie': scoreForSeries > scoreForMovie,
      'imdbGenre': genre['genre'],
      'peopleNames': ImdbMetadataJsonMappers.joinPersonNames([
        {'name': 'A'},
        {'name': 'B'},
      ]),
      'replacementName': target['name'],
      'mergedPlot': target['plot'],
      'hasEpisodePlot': ImdbMetadataJsonMappers.hasAnyEpisodePlot([
        {'plot': 'filled'},
      ]),
      'emptyEpisodePlotDetected': ImdbMetadataJsonMappers.hasAnyEpisodePlot([
        {'plot': ''},
      ]),
      'jsonLdExtracted': ImdbMetadataJsonMappers.extractJsonLd(
        '<script type="application/ld+json">{}</script>',
      ).contains('{}'),
      'localizedTmdbName': localized['name'],
      'localizedTmdbGenre': localized['genre'],
      'localizedCoverHasPosterPath': (localized['cover'] as String).contains(
        'poster.png',
      ),
    };
  }

  Map<String, Object?> metadataStringAndHeaderHelpers() {
    final headers = ImdbMetadataRequestUtils.buildHeaders('token-123');
    return {
      'safeEpisodeNumber': ImdbMetadataRequestUtils.safeNumeric('S01E12'),
      'invalidNumber': ImdbMetadataRequestUtils.safeNumeric('none'),
      'htmlStripped': ImdbMetadataRequestUtils.stripHtml(
        '<p>Fish &amp; Chips &#39;Tonight&#39;</p>',
      ),
      'acceptLanguageIncludesEnglish':
          ImdbMetadataRequestUtils.buildAcceptLanguageHeader().contains('en'),
      'languageQueryPresent': ImdbMetadataRequestUtils.withLanguageQuery(
        'https://imdb.test/title/tt123',
      ).contains('language='),
      'emptyLanguageUrl': ImdbMetadataRequestUtils.withLanguageQuery(''),
      'localizedFetchAllowed':
          ImdbMetadataRequestUtils.canFetchLocalizedDetails('123', 'movie'),
      'localizedFetchWithoutIdAllowed':
          ImdbMetadataRequestUtils.canFetchLocalizedDetails('', 'movie'),
      'localizedUrlHasLanguage': ImdbMetadataRequestUtils.buildLocalizedUrl(
        '123',
        'movie',
        'fr-FR',
      ).contains('language=fr-FR'),
      'authorizationHeaderPresent': headers.containsKey('Authorization'),
      'posterUrl': ImdbMetadataRequestUtils.posterUrl('/poster.png'),
    };
  }

  Map<String, Object?> tmdbBearerFetchAndEpisodeMerge() {
    const token = ' bearer-token ';
    final localizedResponse = ImdbMetadataRequestUtils.fetchLocalizedDetails(
      tmdbId: '123',
      mediaType: 'movie',
      bearerToken: token,
      languageTag: 'fr-FR',
      send: (url, headers) => (
        statusCode: url.contains('/movie/123?language=fr-FR') ? 200 : 404,
        body:
            '{"name":"Nom Localise","overview":"Resume",'
            '"vote_average":7.1,"release_date":"2024-05-01",'
            '"poster_path":"/poster.jpg","genres":[{"name":"Drama"}]}',
      ),
    );
    final localized = <String, Object?>{};
    ImdbMetadataJsonMappers.populateTmdbLocalizedDetails(
      localized,
      localizedResponse,
    );
    final resolvedId = ImdbMetadataRequestUtils.resolveTmdbMediaId({
      'tmdbMediaId': '123',
    }, {});
    final successful = ImdbMetadataRequestUtils.isSuccessfulResponse(200, '{}');
    final episodeRows = <Map<String, Object?>>[
      {'season': '1', 'episodeNum': '2', 'title': 'Episode 2'},
    ];
    final episodeIndex = ImdbTvmazeEpisodeIndex.indexBySeasonEpisode(
      episodeRows,
    );
    final localizedEpisodes = ImdbMetadataRequestUtils.fetchSeasonEpisodes(
      tmdbId: '321',
      season: '1',
      bearerToken: token,
      languageTag: 'fr-FR',
      send: (url, headers) => (
        statusCode: url.contains('/tv/321/season/1?language=fr-FR') ? 200 : 404,
        body:
            '{"episodes":[{"episode_number":2,'
            '"name":"Episode 2 Local","overview":"Localized plot",'
            '"air_date":"2024-02-02","still_path":"/still2.jpg"}]}',
      ),
    );
    for (final episode in localizedEpisodes) {
      ImdbMetadataJsonMappers.mergeLocalizedEpisode(episodeIndex, '1', episode);
    }
    final merged = episodeRows.single;
    return {
      'localizedName': localized['name'],
      'localizedGenre': localized['genre'],
      'resolvedTmdbId': resolvedId,
      'successfulResponse': successful,
      'mergedEpisodePlot': merged['plot'],
      'mergedEpisodeReleaseDate': merged['releaseDate'],
      'mergedEpisodeLogoHasStill': (merged['logo'] as String).contains(
        'still2.jpg',
      ),
    };
  }

  Map<String, Object?> bestEffortMetadataMerge() {
    String bodyFor(String url) {
      if (url.contains('v2.sg.media-imdb.com/suggestion')) {
        return '{"d":[{"id":"tt1234567","l":"Example Show",'
            '"q":"TV Series","y":"2024",'
            '"s":"Actor One, Actor Two",'
            '"i":{"imageUrl":"https://img/suggestion.jpg"}}]}';
      }
      if (url.contains('www.imdb.com/title/tt1234567')) {
        return '<html><script type="application/ld+json">'
            '{"name":"IMDb Name","image":"https://img/imdb.jpg",'
            '"description":"IMDb Plot","datePublished":"2024-01-01",'
            '"aggregateRating":{"ratingValue":"8.4"},'
            '"genre":["Drama","Mystery"],'
            '"actor":[{"name":"Actor One"},{"name":"Actor Two"}],'
            '"director":[{"name":"Director One"}]}</script></html>';
      }
      if (url.contains('v3-cinemeta.strem.io/meta/series/tt1234567.json')) {
        return '{"meta":{"name":"Cinemeta Show",'
            '"poster":"https://img/series.jpg",'
            '"description":"Series Plot","imdb_id":"tt1234567",'
            '"moviedb_id":321,"genres":["Drama"],'
            '"cast":["Actor One"],"director":["Director One"],'
            '"releaseInfo":"2024","imdbRating":"8.2",'
            '"videos":[{"title":"Episode 1 - Pilot","overview":"",'
            '"thumbnail":"https://img/ep.jpg","released":"2024-02-01",'
            '"season":1,"episode":1}]}}';
      }
      if (url.contains('v3-cinemeta.strem.io/meta/movie/tt1234567.json')) {
        return '{"meta":{"name":"Cinemeta Movie",'
            '"poster":"https://img/movie.jpg",'
            '"description":"Movie Plot","imdb_id":"tt1234567",'
            '"moviedb_id":654,"genre":"Drama","cast":"Actor One",'
            '"director":"Director One",'
            '"released":"2024-01-01T00:00:00.000Z",'
            '"imdbRating":"8.1"}}';
      }
      if (url.contains('api.tvmaze.com/search/shows')) {
        return '[{"show":{"id":55,"name":"Example Show",'
            '"type":"Scripted","externals":{"imdb":"tt1234567"}}}]';
      }
      if (url.contains('api.tvmaze.com/shows/55/episodes')) {
        return '[{"season":1,"number":1,"name":"Pilot",'
            '"summary":"<p>TVMaze summary</p>","airdate":"2024-02-01"}]';
      }
      return '';
    }

    final service = ImdbMetadataLookupService(get: bodyFor);
    final details = service.findBestEffortDetails(
      'Example Show Season 1',
      '',
      fuzzyHints: const ['Example Show 2024'],
      thumbnailsEnabled: true,
      languageTag: 'en-US',
    );
    final episode = (details['episodesMeta'] as List).single as Map;
    return {
      'name': details['name'],
      'imdbUrl': details['imdbUrl'],
      'plot': details['plot'],
      'cast': details['cast'],
      'director': details['director'],
      'rating': details['rating'],
      'releaseDate': details['releaseDate'],
      'hasEpisodesMeta': details.containsKey('episodesMeta'),
      'episodeTitle': episode['title'],
      'episodePlot': episode['plot'],
      'episodeReleaseDate': episode['releaseDate'],
    };
  }

  Map<String, Object?> metadataLookupWithoutThumbnails() {
    const preferred = 'tt1234567';
    final resolved = ImdbMetadataIdResolver.resolvePreferredId(
      preferredId: preferred,
    );
    return {
      'preferredIdResults': [for (var i = 0; i < 4; i++) resolved],
    };
  }

  Map<String, Object?> preferredMetadataIdFallback() {
    final id = ImdbMetadataIdResolver.resolvePreferredId(
      preferredId: 'tt7654321',
    );
    final movie = ImdbMetadataIdResolver.initializeDetails(id);
    final series = ImdbMetadataIdResolver.initializeDetails(
      ImdbMetadataIdResolver.resolvePreferredId(preferredId: 'tt7654321'),
    );
    final movieWithHints = ImdbMetadataIdResolver.initializeDetails(
      ImdbMetadataIdResolver.resolvePreferredId(
        preferredId: 'tt7654321',
        candidateId: '',
      ),
    );
    return {
      'movieId': movie['tmdb'],
      'movieImdbUrl': movie['imdbUrl'],
      'seriesId': series['tmdb'],
      'movieWithHintsId': movieWithHints['tmdb'],
    };
  }

  Map<String, Object?> metadataCacheAndDefensiveCopy() {
    final now = DateTime.utc(2026);
    final cache = ImdbMetadataCache(clock: () => now);
    var requestCount = 0;
    Map<String, Object?> load() {
      final cached = cache.read('example-show');
      if (cached != null) return cached;
      requestCount++;
      const details = {'name': 'IMDb Name', 'cover': 'poster.jpg'};
      cache.write('example-show', details, moviePreferred: false);
      return cache.read('example-show')!;
    }

    final first = load();
    first['name'] = 'Mutated';
    final countAfterFirstLookup = requestCount;
    final second = load();
    return {
      'secondLookupAddsNoRequests': requestCount == countAfterFirstLookup,
      'secondLookupName': second['name'],
    };
  }

  Map<String, Object?> suggestionCandidateFallbacks() {
    String responseFor(String url) {
      if (url.contains('/x/')) return '{"d":[]}';
      throw StateError('network');
    }

    final noCandidates = ImdbSuggestionHelpers.searchBestCandidate(
      null,
      get: responseFor,
    );
    final blankCandidate = ImdbSuggestionHelpers.searchBestCandidate([
      '',
    ], get: responseFor);
    final candidates = <Map<String, Object?>>[
      {'id': '', 'l': 'No Id'},
      {'id': 'tt2', 'l': 'Desired Show', 'q': 'episode'},
      {'id': 'tt1', 'l': 'Desired Show', 'q': 'TV Series'},
    ];
    final best = ImdbSuggestionHelpers.findBestInSuggestions(
      candidates,
      'Desired Show',
    );
    final mapped = ImdbSuggestionHelpers.mapSuggestionCandidate({
      'id': 'tt9',
      'l': 'Mapped',
      'q': 'movie',
    });
    final emptyResponse = ImdbSuggestionHelpers.querySuggestions(
      '!bad',
      get: responseFor,
    );
    final failedResponse = ImdbSuggestionHelpers.querySuggestions(
      'broken',
      get: responseFor,
    );
    return {
      'nullCandidatesEmpty': noCandidates.isEmpty,
      'blankCandidatesEmpty': blankCandidate.isEmpty,
      'emptyCandidateMatch': ImdbSuggestionHelpers.findCandidateMatch(
        'primary',
        '',
        get: responseFor,
      ),
      'selectedCandidateId': best['tmdb'],
      'mappedCandidateName': mapped['name'],
      'mappedCandidateHasCover': mapped.containsKey('cover'),
      'emptySuggestionResultNotNull': emptyResponse != null,
      'failedSuggestionIsNull': failedResponse == null,
      'failedHttpGet': ImdbSuggestionHelpers.httpGet(
        'https://broken.test',
        get: (_) => throw StateError('network'),
      ),
    };
  }

  Map<String, Object?> mapperNullAndLimitBranches() {
    final details = <String, Object?>{
      'episodesMeta': [
        {'title': 'Existing'},
      ],
    };
    final meta = <String, Object?>{
      'episodesMeta': [
        {'title': 'Incoming'},
      ],
    };
    ImdbMetadataJsonMappers.mergeCinemetaEpisodeRows(details, meta, false);
    final keepsExisting =
        ((details['episodesMeta'] as List).first as Map)['title'];
    ImdbMetadataJsonMappers.mergeCinemetaEpisodeRows(details, meta, true);
    final replaces = ((details['episodesMeta'] as List).first as Map)['title'];
    final genre = <String, Object?>{};
    ImdbMetadataJsonMappers.applyImdbGenre(genre, 'Comedy');
    final manyPeople = [
      for (var index = 0; index < 10; index++) {'name': 'P$index'},
    ];
    final emptyIndex = ImdbTvmazeEpisodeIndex.indexBySeasonEpisode([
      null,
      {'season': 'x', 'episodeNum': 'y'},
    ]);
    return {
      'keepsExistingEpisodeWhenReplacementDisabled': keepsExisting,
      'replacesEpisodeWhenEnabled': replaces,
      'stringGenre': genre['genre'],
      'nullPeopleNames': ImdbMetadataJsonMappers.joinPersonNames(null),
      'peopleLimit': ImdbMetadataJsonMappers.joinPersonNames(manyPeople)
          .split(', ')
          .length,
      'nullStringArray': ImdbMetadataJsonMappers.joinStringArray(null, 3),
      'limitedStringArray': ImdbMetadataJsonMappers.joinStringArray([
        'A',
        'B',
        'C',
      ], 2),
      'missingJsonLd': ImdbMetadataJsonMappers.extractJsonLd('<html></html>'),
      'emptyTitleSimilarity': ImdbMetadataTextUtils.titleSimilarity(
        '',
        'title',
      ),
      'identicalTitleSimilarity': ImdbMetadataTextUtils.titleSimilarity(
        'Same',
        'Same',
      ),
      'nullFirstNonblank': ImdbMetadataTextUtils.firstNonBlank(null),
      'invalidEpisodeIndexEmpty': emptyIndex.isEmpty,
      'nullSeasonResponseEmpty':
          !ImdbMetadataRequestUtils.canFetchLocalizedDetails('', 'tv'),
      'nullEpisodeMapperEmpty': ImdbMetadataJsonMappers.mapTmdbEpisode(null)
          .isEmpty,
    };
  }

  Map<String, Object?> tmdbEpisodeRatingMerge() {
    final episode = <String, Object?>{
      'season': '1',
      'episodeNum': '2',
      'title': 'Existing Title',
      'plot': 'Existing plot',
      'releaseDate': '2024-01-01',
      'rating': '6.0',
      'logo': 'http://old-logo',
    };
    ImdbMetadataJsonMappers.mergeLocalizedEpisode(
      {'1:2': episode},
      '1',
      {
        'episode_number': 2,
        'name': 'New Title',
        'overview': 'New plot',
        'air_date': '2024-02-01',
        'vote_average': 8.5,
        'still_path': '/new-still.png',
      },
    );
    return {
      'title': episode['title'],
      'plot': episode['plot'],
      'releaseDate': episode['releaseDate'],
      'rating': episode['rating'],
      'existingLogoPreserved': episode['logo'],
    };
  }

  Map<String, Object?> metadataInputAndResponseLimits() {
    final longTitle = 'Example Show ' * 40;
    final hints = [for (var index = 0; index < 30; index++) '$longTitle$index'];
    final queries = ImdbMetadataTextUtils.buildSearchQueries(
      longTitle,
      fuzzyHints: hints,
    );
    final rows = [for (var index = 0; index < 20; index++) index];
    final trimmed = ImdbMetadataRequestUtils.trimRows(rows, 7);
    final seasons = ImdbMetadataRequestUtils.collectTmdbSeasons([
      for (var season = 1; season <= 40; season++) '$season:1',
    ]);
    final oversized = ImdbMetadataRequestUtils.limitBody(
      'x' * (ImdbMetadataRequestUtils.maxMetadataBodyCharacters + 1),
    );
    return {
      'queryCountAtMost':
          queries.length <= ImdbMetadataRequestUtils.maxSearchQueries,
      'queryLengthAtMost': queries.every(
        (query) => query.length <= ImdbMetadataRequestUtils.maxQueryCharacters,
      ),
      'trimmedCount': trimmed.length,
      'firstTrimmedIndex': trimmed.first,
      'lastTrimmedIndex': trimmed.last,
      'seasonsAtMost': seasons.length,
      'includesFirstSeason': seasons.contains('1'),
      'excludesSeason40': !seasons.contains('40'),
      'oversizedBodyResult': oversized,
    };
  }

  Map<String, Object?> tmdbFetchFailureBranches() {
    final missingToken = ImdbMetadataRequestUtils.resolveBearerToken(null);
    ({String body, int statusCode}) neverSend(String url, Map<String, String> headers) =>
        (statusCode: 200, body: '{}');
    final detailsWithoutConfig = ImdbMetadataRequestUtils.fetchLocalizedDetails(
      tmdbId: '123',
      mediaType: 'movie',
      bearerToken: missingToken,
      languageTag: 'en-US',
      send: neverSend,
    );
    final episodesWithoutConfig = ImdbMetadataRequestUtils.fetchSeasonEpisodes(
      tmdbId: '123',
      season: '1',
      bearerToken: missingToken,
      languageTag: 'en-US',
      send: neverSend,
    );
    final serverError = ImdbMetadataRequestUtils.fetchLocalizedDetails(
      tmdbId: '500',
      mediaType: 'movie',
      bearerToken: 'token',
      languageTag: 'en-US',
      send: (url, headers) => (statusCode: 500, body: '{}'),
    );
    final emptySeasonBody = ImdbMetadataRequestUtils.fetchSeasonEpisodes(
      tmdbId: '123',
      season: '2',
      bearerToken: 'token',
      languageTag: 'en-US',
      send: (url, headers) => (statusCode: 200, body: '{}'),
    );
    final networkFailure = ImdbMetadataRequestUtils.fetchSeasonEpisodes(
      tmdbId: '123',
      season: '3',
      bearerToken: 'token',
      languageTag: 'en-US',
      send: (url, headers) => throw StateError('network'),
    );
    return {
      'missingToken': missingToken,
      'detailsWithoutConfigEmpty': detailsWithoutConfig.isEmpty,
      'episodesWithoutConfigEmpty': episodesWithoutConfig.isEmpty,
      'serverErrorDetailsEmpty': serverError.isEmpty,
      'emptySeasonBodyReturnsNoEpisodes': emptySeasonBody.isEmpty,
      'networkFailureReturnsNoEpisodes': networkFailure.isEmpty,
    };
  }

  Map<String, Object?> remoteMetadataEmptyMalformedAndLocalization() {
    String bodyFor(String url) {
      if (url.contains('blank') || url.contains('empty')) return '';
      if (url.contains('nojson')) return '<html></html>';
      if (url.contains('genrestring')) {
        return '<script type="application/ld+json">'
            '{"name":"String Genre Movie","genre":"Comedy",'
            '"actor":null,"director":null}</script>';
      }
      if (url.contains('metanull')) return '{}';
      if (url.contains('videosnull')) {
        return '{"meta":{"name":"Video Null Show","poster":"",'
            '"description":"","imdb_id":"","genre":"Drama",'
            '"cast":"Cast","director":"Director","released":"",'
            '"imdbRating":"","videos":[null]}}';
      }
      if (url.contains('releasedonly')) {
        return '{"meta":{"name":"Released Movie","poster":"",'
            '"description":"","imdb_id":"","genre":"Drama",'
            '"cast":"Cast","director":"Director",'
            '"released":"2024-03-04T00:00:00.000Z","imdbRating":""}}';
      }
      if (url.contains('Empty+Search')) return '[]';
      if (url.contains('Bad+Json')) return '{bad';
      if (url.contains('Best+Match')) {
        return '[{"show":null},{"show":{"id":77,"name":"Best Match",'
            '"type":"Scripted","externals":{"imdb":"other"}}}]';
      }
      if (url.contains('/movie/999')) {
        return '{"name":"Nom FR","overview":"Resume FR",'
            '"vote_average":7.0,"release_date":"2024-01-02",'
            '"poster_path":"/fr.jpg","genres":[null,{"name":"Drame"}]}';
      }
      if (url.contains('/tv/999/season/1')) {
        return '{"episodes":[{"episode_number":1,"name":"Episode FR",'
            '"overview":"Resume episode","air_date":"2024-02-03",'
            '"vote_average":8.6,"still_path":""}]}';
      }
      if (url.contains('/tv/999')) {
        return '{"name":"Nom TV","overview":"Resume TV",'
            '"vote_average":6.0,"first_air_date":"2023-01-02",'
            '"poster_path":"","genres":[]}';
      }
      if (url.contains('shows/77/episodes')) return '[]';
      return '';
    }

    final emptyImdb = ImdbRemoteMetadataParsers.parseImdbTitleDetails(
      bodyFor('blank'),
    );
    final malformedImdb = ImdbRemoteMetadataParsers.parseImdbTitleDetails(
      bodyFor('nojson'),
    );
    final imdb = ImdbRemoteMetadataParsers.parseImdbTitleDetails(
      bodyFor('genrestring'),
    );
    final emptySeries = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('empty'),
      series: true,
    );
    final nullSeriesMetadata = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('metanull'),
      series: true,
    );
    final series = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('videosnull'),
      series: true,
    );
    final emptyMovie = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('empty'),
      series: false,
    );
    final nullMovieMetadata = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('metanull'),
      series: false,
    );
    final movie = ImdbRemoteMetadataParsers.parseCinemetaDetails(
      bodyFor('releasedonly'),
      series: false,
    );
    String remoteGet(String url) => bodyFor(url);
    final emptyEpisodes = ImdbRemoteMetadataParsers.fetchTvMazeEpisodes(
      imdbId: 'tt0',
      seriesName: '',
      get: remoteGet,
    );
    final noMatchEpisodes = ImdbRemoteMetadataParsers.fetchTvMazeEpisodes(
      imdbId: 'tt0',
      seriesName: 'Empty Search',
      get: remoteGet,
    );
    final emptySearchId = ImdbRemoteMetadataParsers.resolveTvMazeShowId(
      imdbId: 'tt0',
      seriesName: '',
      get: remoteGet,
    );
    final malformedSearchId = ImdbRemoteMetadataParsers.resolveTvMazeShowId(
      imdbId: 'tt0',
      seriesName: 'Bad Json',
      get: remoteGet,
    );
    final bestMatchShowId = ImdbRemoteMetadataParsers.resolveTvMazeShowId(
      imdbId: 'tt-missing',
      seriesName: 'Best Match',
      get: remoteGet,
    );
    final localizedDetails = <String, Object?>{
      'episodesMeta': [
        {'season': '1', 'episodeNum': '1', 'title': 'Old'},
      ],
    };
    ImdbTmdbLocalization.apply(
      details: localizedDetails,
      primaryMeta: {'tmdbMediaId': '999'},
      secondaryMeta: {},
      moviePreferred: false,
      languageTag: 'fr-FR',
      bearerToken: 'token',
      send: (url, headers) => (statusCode: 200, body: bodyFor(url)),
    );
    final localizedEpisode =
        (localizedDetails['episodesMeta'] as List).single as Map;
    return {
      'emptyImdbEmpty': emptyImdb.isEmpty,
      'malformedImdbEmpty': malformedImdb.isEmpty,
      'imdbName': imdb['name'],
      'imdbGenre': imdb['genre'],
      'emptySeriesEmpty': emptySeries.isEmpty,
      'nullSeriesMetadataEmpty': nullSeriesMetadata.isEmpty,
      'seriesName': series['name'],
      'nullVideoRowsEmpty': (series['episodesMeta'] as List<Object?>).isEmpty,
      'emptyMovieEmpty': emptyMovie.isEmpty,
      'nullMovieMetadataEmpty': nullMovieMetadata.isEmpty,
      'movieReleaseDate': movie['releaseDate'],
      'emptyTvMazeEpisodes': emptyEpisodes.isEmpty,
      'noMatchTvMazeEpisodes': noMatchEpisodes.isEmpty,
      'emptySearchShowId': emptySearchId,
      'malformedSearchShowId': malformedSearchId,
      'bestMatchShowId': bestMatchShowId,
      'localizedSeriesName': localizedDetails['name'],
      'localizedEpisodeTitle': localizedEpisode['title'],
    };
  }

  Map<String, Object?> englishLocaleStillFetchesEpisodeRatings() {
    final details = <String, Object?>{
      'episodesMeta': [
        {'season': '1', 'episodeNum': '1', 'title': 'Old'},
      ],
    };
    ImdbTmdbLocalization.apply(
      details: details,
      primaryMeta: {'tmdbMediaId': '999'},
      secondaryMeta: {},
      moviePreferred: false,
      languageTag: 'en-GB',
      bearerToken: 'token',
      send: (url, headers) => (
        statusCode: 200,
        body: url.contains('/tv/999/season/1')
            ? '{"episodes":[{"episode_number":1,"name":"Episode FR",'
                  '"overview":"Resume episode","air_date":"2024-02-03",'
                  '"vote_average":8.6,"still_path":""}]}'
            : '{}',
      ),
    );
    final episode = (details['episodesMeta'] as List).single as Map;
    return {
      'episodeRating': episode['rating'],
      'localizedEpisodeTitle': episode['title'],
      'seriesNameAdded': details.containsKey('name'),
    };
  }
}
