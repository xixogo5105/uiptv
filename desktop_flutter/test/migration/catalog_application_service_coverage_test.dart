import 'package:desktop_flutter/backend/catalog_application_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const catalog = CatalogApplicationServiceCoverageContract();

  group('CatalogApplicationServiceCoverageTest', () {
    test('publicCatalogEntryPointsRejectMissingQueriesAndAccounts', () {
      expect(catalog.invalidQueriesAndAccounts(), {
        "missingCategoryQueryEmpty": true,
        "missingChannelQueryEmpty": true,
        "missingEpisodesQueryEmpty": true,
        "missingWebChannelsQueryEmpty": true,
        "missingVodDetailsName": "VOD",
        "missingSeriesDetailsEmpty": true,
        "unknownAccountCategoryQueryEmpty": true,
        "unknownAccountChannelQueryEmpty": true,
        "unknownAccountEpisodesQueryEmpty": true,
        "unknownAccountWebChannelsQueryEmpty": true,
        "unknownAccountSeriesDetailsEmpty": true
});
    });

    test('privateCollectionAndPaginationHelpersCoverEmptyDuplicateAndBoundaryCases', () {
      expect(catalog.collectionDedupeAndPagination(), {
        "allCategoriesResolveToRealCategories": [
                "News"
        ],
        "allSentinelPreserved": [
                "All"
        ],
        "emptyCategoryInput": [],
        "deduplicatedChannelCount": 2,
        "nullChannelsEmpty": true,
        "firstPageItems": [
                "Name"
        ],
        "firstPageHasMore": true,
        "emptyOutOfRangePage": [],
        "reportedTotalHasMore": true,
        "lastReportedPageHasMore": false,
        "unknownTotalUsesFullPage": true,
        "unknownTotalShortPage": false
});
    });

    test('metadataHelpersMatchEpisodesByNumberOrTitleAndFillOnlyMissingFields', () {
      expect(catalog.episodeMetadataMatchingAndMerge(), {
        "episodeIndexKeys": [
                "01:002",
                "title:pilot",
                "title:second episode"
        ],
        "numberMatchedPlot": "Plot",
        "numberMatchedReleaseDate": "2024",
        "numberMatchedRating": "8.5",
        "numberMatchedLogo": "https://img/logo",
        "titleMatchedRating": "7.1",
        "nonmatchingEpisodeSafe": true,
        "nullEpisodeSafe": true,
        "emptyMetadataSafe": true,
        "existingNamePreserved": "Existing",
        "missingPlotFilled": "Plot",
        "missingRatingFilled": "9",
        "copyMetadataName": "Incoming"
});
    });

    test('episodeConversionAndNameHelpersHandleMissingData', () {
      expect(catalog.episodeConversionAndFallbackNames(), {
        "emptyEpisodeList": [],
        "convertedCount": 1,
        "convertedSeason": "3",
        "convertedPlot": "Plot",
        "jsonEpisodeConversionCount": 1,
        "fallbackName": "Show Name",
        "fallbackReleaseYear": "2024",
        "blankNameNormalized": "",
        "parenthesesNormalized": "show name",
        "safeNumeric": "123",
        "invalidNumeric": "",
        "nullSafeString": "",
        "firstNonblank": "second",
        "allBlankFirstNonblank": ""
});
    });

    test('fuzzyHintsStripPresentationNoiseAndAvoidDuplicates', () {
      expect(catalog.fuzzyHintNormalization(), {
        "deduplicatedHints": [
                "Title 2024"
        ],
        "seriesHints": [
                "Show",
                "A plot",
                "Episode",
                "2024"
        ]
});
    });

    test('privateCatalogGuardsCoverNullAndImageNormalizationBranches', () {
      expect(catalog.catalogNullAndImageGuards(), {
        "nullJsonArrayLength": 0,
        "emptyImageUrl": "",
        "imageUrl": "https://img.test/poster",
        "missingSeriesCategoryId": ""
});
    });

    test('categoryAndPaginationResolutionCoversLiveAndCachedBranches', () {
      expect(catalog.categoryIdentityAndPaginationResolution(), {
        "resolvedSeriesCategoryId": "provider",
        "normalizedSeriesCategoryId": "provider",
        "resolvedApiCategoryId": "provider",
        "blankLocalCategory": null,
        "allSentinelLocalCategory": null,
        "resolvedProviderCategoryId": "provider",
        "resolvedLocalDbId": "live:acct:provider",
        "hasMoreFromProviderPagination": true,
        "noMoreAtEndOfPagination": false,
        "stalkerSeriesEpisodesAllowed": true,
        "vodSeriesEpisodesAllowed": false
});
    });

    test('providerAndEpisodeConversionHelpersCoverEmptyAndMetadataBranches', () {
      expect(catalog.providerEpisodeAndVodConversion(), {
        "missingSeriesProviderEpisodes": [],
        "nullEpisodeListJsonLength": 0,
        "nullEpisodesEnrichment": [],
        "nullMetadataEnrichmentLength": 0,
        "nullSeasonInfoHandled": true,
        "convertedEpisodeCount": 1,
        "convertedEpisodeLogo": "poster",
        "providerVodChannelId": "vod",
        "providerSeasonName": "Provider season"
});
    });

  });

  group('CatalogApplicationServiceTest', () {
    test('listChannelsUsesLiveCategoryKeyWithoutFetchingCategoryListAgain', () {
      expect(catalog.liveCategoryKeyLookup(), {
        "channelName": "Current match",
        "queriedProviderCategory": "sports",
        "queriedLocalCategoryKey": "live:live-category-account-id:sports",
        "categoryListCalls": 0
});
    });

    test('listChannelsRecognizesSyntheticAllCategoryWhenCachingIsDisabled', () {
      expect(catalog.syntheticAllCategoryLookup(), {
        "channelName": "Current match",
        "categoryListCalls": 1,
        "queriedProviderCategory": "sports",
        "queriedLocalCategoryKey": "live:live-all-account-id:sports"
});
    });

    test('listCategories_appliesModeAndReturnsResolvedCategories', () {
      expect(catalog.listCategoriesModeContext(), {
        "originalAccountAction": "itv",
        "providerRequestAction": "series",
        "providerRequestAccountName": "categories",
        "providerRequestUsesCopy": true,
        "categoryCount": 1,
        "categoryTitle": "Sports"
});
    });

    test('listSeriesEpisodes_returnsCachedEpisodesWithWatchedFlags', () {
      expect(catalog.cachedEpisodesWatchedFlag(), {
        "episodeCount": 2,
        "secondEpisodeWatched": true
});
    });

    test('listSeriesEpisodes_doesNotClearStalkerRatings', () {
      expect(catalog.stalkerCachedRatingPreserved(), {
        "episodeCount": 1,
        "rating": "8.5"
});
    });

    for (final route in const ['channels', 'episodes', 'web']) {
      test('stalkerEpisodeRoutes_enrichRatingsUsingSeriesTitle[$route]', () {
        expect(catalog.stalkerEpisodeRouteRatingEnrichment(route), {
          'route': route,
          'episodeCount': 1,
          'rating': '8.5',
          'playbackCommand': 'http://portal/play/ep-1',
          'season': '2',
          'episodeNumber': '1',
          'metadataServiceCalled': true,
          'cachedRating': '8.5',
        });
      });
    }

    test('getSeriesDetails_enrichesCanonicalCacheWithoutRenewingProviderFreshness', () {
      expect(catalog.canonicalEpisodeCacheMetadataEnrichment(), {
        "responseRating": "9.2",
        "cachedRating": "9.2",
        "cachedLocalDbIdPreserved": true,
        "cachedPlaybackCommandPreserved": "cmd://original",
        "localCategoryIdDoesNotReplaceProviderCategory": true,
        "cachedAtPreserved": true
});
    });

    test('listSeriesEpisodes_loadsEpisodesFromProvider_whenCacheEmpty', () {
      expect(catalog.providerEpisodeLoad(), {
        "episodeCount": 1,
        "episodeName": "Episode 21",
        "providerEpisodeId": "ep-21"
});
    });

    test('getVodDetails_prefersImdbCoverWhileFallingBackForMissingFields', () {
      expect(catalog.vodDetailsMetadataFallback(), {
        "name": "Movie Nine",
        "cover": "https://img/imdb.png",
        "plot": "IMDB Plot",
        "rating": "8.7",
        "releaseDate": "2024-06-01",
        "imdbUrl": "https://www.imdb.com/title/tt1234567/"
});
    });

    test('getSeriesDetails_mergesProviderAndImdbMetadata', () {
      expect(catalog.seriesProviderAndImdbMerge(), {
        "seasonName": "IMDB Title",
        "seasonReleaseDate": "2018",
        "episodeCount": 1,
        "episodeName": "Episode 1",
        "episodeDescriptionHasProviderOrMetadataPlot": true,
        "episodeLogoIsHttpUrl": true,
        "providerEpisodeRating": "8.1"
});
    });

    test('getSeriesDetails_appliesMetaRatingWhenProviderRatingIsBlank', () {
      expect(catalog.seriesEpisodeMetadataRatingFallback(), {
        "episodeCount": 1,
        "responseRating": "9.0",
        "cachedRating": "9.0"
});
    });

    test('listChannels_readsAllCategoriesAndAppliesSeriesWatchedFlags', () {
      expect(catalog.allSeriesCategoriesAndWatchedState(), {
        "channelCount": 2,
        "seriesAWatched": true,
        "seriesBWatched": false
});
    });

    test('listWebChannels_buildsPagedResult_forStalkerFallbackPageOne', () {
      expect(catalog.stalkerFallbackWebChannelPage(), {
        "itemCount": 1,
        "apiOffset": 1
});
    });

    test('listWebChannelsUsesCachedStalkerCategoryInsteadOfFetchingOnlyOneProviderPage', () {
      expect(catalog.cachedStalkerWebChannels(), {
        "itemCount": 12,
        "firstChannelName": "Channel 0",
        "providerFetchCalls": 0
});
    });

    test('listWebChannelsUsesOneBasedPagesForProviderChannelLists', () {
      expect(catalog.oneBasedProviderChannelPages(), {
        "pageOneChannelIds": [
                "channel-1",
                "channel-2"
        ],
        "pageOneHasMore": true,
        "pageTwoChannelIds": [
                "channel-3"
        ],
        "pageTwoHasMore": false
});
    });

  });
}
