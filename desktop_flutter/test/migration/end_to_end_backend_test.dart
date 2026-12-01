import 'package:desktop_flutter/backend/end_to_end_backend_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const flows = EndToEndBackendCoverageContract();

  group('EndToEndIntegrationFlowTest backend slice', () {
    test(
      'endToEnd_allAccountTypes_configurationParseCachePlayAndClear',
      () async {
        expect(
          await flows.fullAccountTypeConfigurationCatalogPlaybackSyncAndClear(),
          {
            "configuration": {
              "serverPort": "10001",
              "themeMode": "dark",
              "thumbnailsEnabled": true,
              "embeddedPlayerEnabled": true,
              "wideViewEnabled": true,
              "cacheExpiryDays": 14,
              "cacheExpiryDaysPersisted": "14",
              "languageLocale": "ar-SA",
              "tmdbToken": "tmdb-token-e2e",
              "zoomPercent": "133",
              "autoRunServer": true,
              "cacheExpiryMs": 1209600000,
              "zoomPercentNumber": 133,
            },
            "accountTypeCountsAfterSeed": [1, 1, 1],
            "accountTypeCountsAfterBulkImport": [3, 3, 3],
            "updatedAccountFields": {
              "stalkerTimezone": "America/New_York",
              "xtremeUrlMatchesProviderBase": true,
              "m3uPathPresent": true,
              "xtremeAlternateCredentialIsDefault": true,
            },
            "cacheCoverage": {
              "liveCachePresentForEachAccountType": true,
              "stalkerFallbackKeepsExistingRows": true,
              "stalkerVodAcrossCategories": true,
              "stalkerSeriesAcrossCategories": true,
              "stalkerEpisodeExpansionContainsEpisode5": true,
              "xtremeVodAcrossCategories": true,
              "xtremeSeriesAcrossCategories": true,
              "xtremeEpisodeCount": 5,
              "m3uDrmRowsPresent": true,
              "uncategorizedAllCategoryIncludesAllThreeChannels": true,
              "cacheHitPathsCovered": true,
              "stalkerPageIndexFallbackCovered": true,
              "cancellationStopsChannelFetch": true,
            },
            "playbackAndBookmarkCoverage": {
              "drmType": "org.w3.clearkey",
              "drmKeysPresent": true,
              "drmPlaybackUrlNonblank": true,
              "drmLaunchUrlContainsLaunchPayload": true,
              "stalkerPlaybackHasStreamId": true,
              "stalkerPlaybackHasToken": true,
              "xtremePlaybackUsesXtremeUrl": true,
              "bookmarkExistsAfterSave": true,
              "bookmarkJsonContainsChannelName": true,
              "bookmarkLogoEnrichmentPresent": true,
              "bookmarkPlaybackHasToken": true,
              "seriesEpisodeBookmarkPlaybackWorks": true,
              "seriesWatchPointerProgressionWorks": true,
              "bookmarkPaginationOrderWorks": true,
              "bookmarkToggleRemovesRecord": true,
              "bookmarkPaginationOrderAndToggleWork": true,
            },
            "databaseSync": {
              "sourceAccountCloned": true,
              "targetOnlyAndStaleAccountRemoved": true,
              "tableRowCountsMatchSource": true,
              "accountInfoCloned": true,
              "allCatalogAndWatchRowsCloned": true,
              "defaultSyncPreservesTargetPlayerPaths": true,
              "defaultSyncCopiesSettingsAndPublicationSelection": true,
              "externalPathOptionCopiesSourcePlayerPaths": true,
              "reverseSyncCopiesSourceData": true,
              "reverseSyncPreservesTargetConfiguration": true,
            },
            "cleanup": {
              "oneAccountPerTypeCacheTablesCleared": true,
              "oneAccountPerTypeDeleted": true,
              "remainingAccountCounts": [2, 2, 2],
              "allCachesEmptyAfterGlobalClear": true,
              "allAccountsDeleted": true,
              "allCachesRemainEmpty": true,
            },
            "uiLocalizationFormattingChecksExcluded": true,
          },
        );
      },
    );
  });

  group('EndToEndWebServerIntegrationFlowTest backend API slice', () {
    test('endToEndWebPortal_backendApisAndAllJsonHandlers', () async {
      expect(await flows.webBackendApiAndJsonHandlerFlow(), {
        "configurationApi": {"status": 200, "thumbnailsEnabled": false},
        "accountsApi": {
          "status": 200,
          "minimumAccountCount": 5,
          "stalkerAccountListed": true,
          "xtremeAccountListed": true,
          "xtremeDefaultCredentialMatchesAccount": true,
        },
        "categoriesApi": {
          "stalkerCountsByMode": {"itv": 2, "vod": 2, "series": 2},
          "xtremeCountsByMode": {"itv": 2, "vod": 2, "series": 2},
          "m3uMinimumCount": 1,
          "uncategorizedOnlyCategoryTitles": ["All"],
        },
        "channelsApi": {
          "stalkerCategoryHasChannels": true,
          "stalkerAllHasAtLeastCategoryCount": true,
          "stalkerSeriesChildrenHaveChannels": true,
          "xtremeLiveHasChannels": true,
          "uncategorizedOnlyAllChannels": [
            "Uncat One",
            "Uncat Two",
            "Uncat Three",
          ],
        },
        "seriesApi": {
          "providerEpisodesAtLeast": 5,
          "repeatEpisodeCountStable": true,
          "detailFields": ["seasonInfo", "episodes", "episodesMeta"],
          "manualWatchProgressionUsesLatestEpisode": true,
          "watchedSeriesRowFlag": true,
        },
        "watchingNowApi": {
          "seriesRowCreatedOnPlayback": true,
          "seriesRowCanBeDeletedAndRestored": true,
          "vodRowCanBeCreatedAndDeleted": true,
        },
        "vodDetailsApi": {"detailsHaveVodInfo": true, "vodNameNonblank": true},
        "bookmarksApi": {
          "optionsStatus": 204,
          "categoryIdNonblank": true,
          "createStatus": "ok",
          "createdBookmarkFound": true,
          "categoryIdPersisted": true,
          "paginationPagesEachContainOneDifferentBookmark": true,
          "reorderStatus": "reordered",
          "deleteStatus": "removed",
        },
        "playerApi": {
          "directPlaybackUrlNonblank": true,
          "bookmarkPlaybackUrlNonblank": true,
          "drmPlaybackStatus": 200,
          "drmResponseHasUrl": true,
        },
        "playlistApi": {
          "singlePlaylistStatus": 200,
          "singlePlaylistHasM3uHeader": true,
          "bookmarkPlaylistStatus": 200,
          "bookmarkEntryReferencePresent": true,
          "bookmarkEntryStatus": 307,
          "bookmarkEntryLocationIsHttp": true,
          "publishedM3u8Status": 200,
          "publishedM3uStatus": 200,
          "bothPublishedPlaylistsHaveM3uHeader": true,
        },
        "proxyApi": {
          "missingSourceStatus": 400,
          "privateTargetStatus": 400,
          "chunkedPrivateTargetStatus": 400,
        },
        "webChannelJsonApi": {
          "stalkerResponseFields": [
            "items",
            "nextPage",
            "hasMore",
            "apiOffset",
          ],
          "xtremeLiveItemsNonempty": true,
          "xtremeSeriesItemsNonempty": true,
          "seriesWatchedFlagPresent": true,
          "watchedEpisodeIdNonblank": true,
          "uncategorizedOnlyItemCount": 3,
          "uncategorizedOnlyNames": ["Uncat One", "Uncat Two", "Uncat Three"],
          "uncategorizedOnlyHasMore": false,
        },
        "uiPageAndStaticAssetAssertionsExcluded": true,
      });
    });
  });
}
