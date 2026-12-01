import 'package:desktop_flutter/backend/imdb_metadata_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const metadata = ImdbMetadataServiceCoverageContract();

  group('ImdbMetadataServiceTest', () {
    test('titleAndQueryHelpers_normalizeEpisodeAndSearchInputs', () {
      expect(metadata.titleAndQueryNormalization(), {
        "normalizedTitle": "the office",
        "emptySanitizedEpisodeTitle": "",
        "episodeTitle": "Pilot",
        "genericEpisodeTitle": true,
        "specificEpisodeTitle": false,
        "queriesContainRawTitle": true,
        "queryContainsOffice": true,
        "similarityAtLeastHalf": true,
        "firstNonblank": "first",
      });
    });

    test('metadataWithoutEpisodeRowsUsesShortCacheTtl', () {
      expect(metadata.cacheTtlForIncompleteAndCompleteMetadata(), {
        "incompleteMetadataUsesShortTtl": true,
        "completeMetadataUsesSuccessTtl": true,
      });
    });

    test('jsonMappers_coverGenresEpisodesAndLocalizedReplacement', () {
      expect(metadata.jsonMetadataMappers(), {
        "localizedName": "Localized Name",
        "localizedGenre": "Drama",
        "tmdbEpisodeTitle": "",
        "episodePlot": "Episode plot",
        "episodeLogoHasStillPath": true,
        "missingEpisodeRating": "",
        "ratedEpisodeRating": "7.4",
        "genres": ["Drama", "Comedy"],
        "joinedArray": "A, B",
        "joinedStringArray": "A, B",
      });
    });

    test('tmdbAndTvMazeHelpers_coverIndexingAndMatchingLogic', () {
      expect(metadata.tmdbTvMazeEpisodeMatching(), {
        "seasonEpisodeMatch": "Pilot",
        "titleMatch": "Return",
        "matchedPlot": "Summary",
        "matchedReleaseDate": "2024-01-10",
        "seasons": ["1"],
        "seasonEpisodeKey": "1:2",
        "invalidSeasonEpisodeKey": null,
      });
    });

    test('additionalMetadataHelpers_coverScoringReplacementAndGenreLogic', () {
      expect(metadata.metadataScoringAndMergeHelpers(), {
        "seriesCandidateScoresAboveMovie": true,
        "imdbGenre": "Drama, Comedy",
        "peopleNames": "A, B",
        "replacementName": "Replacement",
        "mergedPlot": "Plot",
        "hasEpisodePlot": true,
        "emptyEpisodePlotDetected": false,
        "jsonLdExtracted": true,
        "localizedTmdbName": "Localized",
        "localizedTmdbGenre": "Drama",
        "localizedCoverHasPosterPath": true,
      });
    });

    test('stringAndHeaderHelpers_coverSanitizationAndFallbackFormatting', () {
      expect(metadata.metadataStringAndHeaderHelpers(), {
        "safeEpisodeNumber": "112",
        "invalidNumber": "",
        "htmlStripped": "Fish & Chips 'Tonight'",
        "acceptLanguageIncludesEnglish": true,
        "languageQueryPresent": true,
        "emptyLanguageUrl": "",
        "localizedFetchAllowed": true,
        "localizedFetchWithoutIdAllowed": false,
        "localizedUrlHasLanguage": true,
        "authorizationHeaderPresent": true,
        "posterUrl": "https://image.tmdb.org/t/p/w500/poster.png",
      });
    });

    test('tmdbFetchHelpers_coverBearerTokenLocalizedFetchAndEpisodeMerge', () {
      expect(metadata.tmdbBearerFetchAndEpisodeMerge(), {
        "localizedName": "Nom Localise",
        "localizedGenre": "Drama",
        "resolvedTmdbId": "123",
        "successfulResponse": true,
        "mergedEpisodePlot": "Localized plot",
        "mergedEpisodeReleaseDate": "2024-02-02",
        "mergedEpisodeLogoHasStill": true,
      });
    });

    test(
      'findBestEffortDetails_mergesSuggestionImdbCinemetaAndTvMazeMetadata',
      () {
        expect(metadata.bestEffortMetadataMerge(), {
          "name": "IMDb Name",
          "imdbUrl": "https://www.imdb.com/title/tt1234567/",
          "plot": "IMDb Plot",
          "cast": "Actor One, Actor Two",
          "director": "Director One",
          "rating": "8.4",
          "releaseDate": "2024-01-01",
          "hasEpisodesMeta": true,
          "episodeTitle": "Episode 1 - Pilot",
          "episodePlot": "TVMaze summary",
          "episodeReleaseDate": "2024-02-01",
        });
      },
    );

    test(
      'findBestEffortDetails_stillResolvesMetadataWhenThumbnailsDisabled',
      () {
        expect(metadata.metadataLookupWithoutThumbnails(), {
          "preferredIdResults": [
            "tt1234567",
            "tt1234567",
            "tt1234567",
            "tt1234567",
          ],
        });
      },
    );

    test(
      'findBestEffortDetails_usesConsistentPreferredIdWhenSearchHasNoCandidate',
      () {
        expect(metadata.preferredMetadataIdFallback(), {
          "movieId": "tt7654321",
          "movieImdbUrl": "https://www.imdb.com/title/tt7654321/",
          "seriesId": "tt7654321",
          "movieWithHintsId": "tt7654321",
        });
      },
    );

    test(
      'findBestEffortDetails_reusesCachedMetadataAndReturnsDefensiveCopies',
      () {
        expect(metadata.metadataCacheAndDefensiveCopy(), {
          "secondLookupAddsNoRequests": true,
          "secondLookupName": "IMDb Name",
        });
      },
    );

    test(
      'suggestionAndCandidateHelpers_coverEmptyMalformedAndFallbackBranches',
      () {
        expect(metadata.suggestionCandidateFallbacks(), {
          "nullCandidatesEmpty": true,
          "blankCandidatesEmpty": true,
          "emptyCandidateMatch": null,
          "selectedCandidateId": "tt1",
          "mappedCandidateName": "Mapped",
          "mappedCandidateHasCover": false,
          "emptySuggestionResultNotNull": true,
          "failedSuggestionIsNull": true,
          "failedHttpGet": "",
        });
      },
    );

    test('metadataMappers_coverNullsLimitsAndNoopBranches', () {
      expect(metadata.mapperNullAndLimitBranches(), {
        "keepsExistingEpisodeWhenReplacementDisabled": "Existing",
        "replacesEpisodeWhenEnabled": "Incoming",
        "stringGenre": "Comedy",
        "nullPeopleNames": "",
        "peopleLimit": 8,
        "nullStringArray": "",
        "limitedStringArray": "A, B",
        "missingJsonLd": "",
        "emptyTitleSimilarity": 0.0,
        "identicalTitleSimilarity": 1.0,
        "nullFirstNonblank": "",
        "invalidEpisodeIndexEmpty": true,
        "nullSeasonResponseEmpty": true,
        "nullEpisodeMapperEmpty": true,
      });
    });

    test('tmdbEpisodeMeta_mergesVoteAverageIntoRating', () {
      expect(metadata.tmdbEpisodeRatingMerge(), {
        "title": "New Title",
        "plot": "New plot",
        "releaseDate": "2024-02-01",
        "rating": "8.5",
        "existingLogoPreserved": "http://old-logo",
      });
    });

    test('metadataLimits_boundSearchQueriesEpisodesSeasonsAndHttpBodies', () {
      expect(metadata.metadataInputAndResponseLimits(), {
        "queryCountAtMost": true,
        "queryLengthAtMost": true,
        "trimmedCount": 7,
        "firstTrimmedIndex": 0,
        "lastTrimmedIndex": 6,
        "seasonsAtMost": 24,
        "includesFirstSeason": true,
        "excludesSeason40": true,
        "oversizedBodyResult": "",
      });
    });

    test('tmdbFetchHelpers_coverFailureAndTokenBranches', () {
      expect(metadata.tmdbFetchFailureBranches(), {
        "missingToken": "",
        "detailsWithoutConfigEmpty": true,
        "episodesWithoutConfigEmpty": true,
        "serverErrorDetailsEmpty": true,
        "emptySeasonBodyReturnsNoEpisodes": true,
        "networkFailureReturnsNoEpisodes": true,
      });
    });

    test(
      'remoteMetadataHelpers_coverEmptyMalformedAndLocalizationBranches',
      () {
        expect(metadata.remoteMetadataEmptyMalformedAndLocalization(), {
          "emptyImdbEmpty": true,
          "malformedImdbEmpty": true,
          "imdbName": "String Genre Movie",
          "imdbGenre": "Comedy",
          "emptySeriesEmpty": true,
          "nullSeriesMetadataEmpty": true,
          "seriesName": "Video Null Show",
          "nullVideoRowsEmpty": true,
          "emptyMovieEmpty": true,
          "nullMovieMetadataEmpty": true,
          "movieReleaseDate": "2024-03-04",
          "emptyTvMazeEpisodes": true,
          "noMatchTvMazeEpisodes": true,
          "emptySearchShowId": -1,
          "malformedSearchShowId": -1,
          "bestMatchShowId": 77,
          "localizedSeriesName": "Nom TV",
          "localizedEpisodeTitle": "Episode FR",
        });
      },
    );

    test('englishSeriesMetadataStillFetchesTmdbEpisodeRatings', () {
      expect(metadata.englishLocaleStillFetchesEpisodeRatings(), {
        "episodeRating": "8.6",
        "localizedEpisodeTitle": "Episode FR",
        "seriesNameAdded": false,
      });
    });
  });
}
