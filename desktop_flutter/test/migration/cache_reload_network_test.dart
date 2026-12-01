import 'package:desktop_flutter/backend/cache_reload_network_contract.dart';
import 'package:test/test.dart';

void main() {
  const stalker = CacheReloadNetworkContract();
  const xtreme = XtremeApiCacheReloadContract();

  group('CacheReloadNetworkTest', () {
    test('failedCategoryEndpointStopsImmediatelyAndRetainsExistingCache', () async {
      expect(await stalker.exercise(successfulBulk: false), {
        'throwsIllegalState': true, 'requestCount': 5, 'orderedListPageRequests': 1,
        'channelCount': 1, 'existingCategoryRetained': true, 'routineNetworkLogsAbsent': true,
      });
    });
    test('bulkRefreshOfTwoThousandChannelsUsesFourRequestsAndNoArtworkRequests', () async {
      expect(await stalker.exercise(successfulBulk: true), {
        'requestCount': 4, 'orderedListPageRequests': 0, 'channelCount': 2000,
        'routineNetworkLogsAbsent': true, 'compactMetadataOmittedCommands': true,
        'compactMetadataOmittedProviderFields': true, 'channelCommand': 'http://example.invalid/stream',
        'xmltvIdStartsWithGuide': true, 'sqliteFreelistCount': 0,
      });
    });
    test('bulkResponseWithOverstatedTotalStillRefreshesUsingFourRequests', () async {
      expect(await stalker.exercise(successfulBulk: true, overstatedTotal: true), {
        'requestCount': 4, 'channelCount': 2000, 'reportedTotalItems': 4000,
        'loadedRowsFollowResponseData': true, 'routineNetworkLogsAbsent': true,
      });
    });
    test('rejectedDefaultBulkShapeRetriesWithExplicitPagination', () async {
      expect(await stalker.exercise(successfulBulk: true, rejectDefaultShape: true), {
        'requestCount': 5, 'retriedWithExplicitPagination': true,
        'channelCount': 2000, 'routineNetworkLogsAbsent': true,
      });
    });
    test('catalogueLargerThanFormerResponseCapStillLoadsInFourRequests', () async {
      expect(await stalker.exercise(successfulBulk: true, largeMetadataPayload: true), {
        'requestCount': 4, 'channelCount': 2000, 'routineNetworkLogsAbsent': true,
        'compactMetadataOmittedCommands': true, 'compactMetadataOmittedProviderFields': true,
        'channelCommand': 'http://example.invalid/stream', 'sqliteFreelistCount': 0,
      });
    });
    // Java's embedded loopback server is represented as a scripted transport
    // fixture here; the production Dart HTTP transport remains unimplemented.
  });

  group('XtremeApiCacheReloaderTest', () {
    test('categoryOnlyProviderWithMoreThan24CategoriesRefreshesCompletely', () {
      expect(xtreme.categoryOnlyRefreshWithFallback(62), {
        'categoryCount': 62, 'cachedChannelCount': 62, 'bulkFetchFailedThenCategoryFetchUsed': true,
      });
    });
    test('failedCategoryDoesNotReplaceExistingCacheWithPartialResults', () {
      expect(xtreme.failedCategoryKeepsOldCache(), {
        'throwsIllegalState': true, 'categoryTitle': 'Existing', 'channelCount': 1,
      });
    });
    test('groupedCredentialsAreEachTriedDuringLiveRefresh', () {
      expect(xtreme.triesGroupedCredentials(), {'cachedChannelCount': 2});
    });
    test('reloadCache_forVodPersistsOnlyVodCategories', () {
      expect(xtreme.persistsVodCategoriesOnly(), {'vodCategoryCount': 1, 'liveCategoriesEmpty': true});
    });
    test('reloadCache_liveGlobalLookupSavesMatchedAndOrphanedChannelsAndCachesSecondaryModes', () {
      expect(xtreme.globalLookupCachesAllModes(), {
        'liveCategoryCountIncludingOrphan': 3, 'liveChannelCount': 3,
        'vodCategoryCount': 1, 'seriesCategoryCount': 1,
      });
    });
    test('reloadCache_keepsBulkUncategorizedRowsWithoutCategoryFetch', () {
      expect(xtreme.keepsBulkUncategorizedRows(), {
        'categoryCountIncludingOrphan': 3, 'channelCount': 1,
        'perCategoryFetchCount': 0,
      });
    });
  });
}
