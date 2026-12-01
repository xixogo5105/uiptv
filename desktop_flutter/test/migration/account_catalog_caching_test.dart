import 'package:desktop_flutter/backend/account_catalog_caching_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const catalog = AccountCatalogCachingCoverageContract();

  group('AccountCatalogCachingTest', () {
    test('accountCachingDefaultsOnAndPersistsTheDisabledSetting', () {
      expect(catalog.defaultAndPersistedCacheSetting(), {
        'newAccountDefaultEnabled': true,
        'savedDisabledAccountEnabled': false,
      });
    });

    test('cacheReloadSkipsDisabledAccountAndReportsFriendlySummary', () {
      expect(catalog.disabledReloadSummary(), {
        'messages': ['Caching is disabled for this account. Skipping.'],
        'categoryRows': 0,
      });
    });

    test('disablingCachingClearsAllAccountCatalogTablesAsynchronously', () async {
      expect(await catalog.asynchronousCacheClear(), {
        'cacheDisabledAfterSave': true,
        'allCatalogTablesInitiallyPopulated': true,
        'allCatalogTablesEventuallyEmpty': true,
        'serverPortalUrlPreserved': 'http://portal.example/server_portal',
      });
    });

    test('disabledM3uCatalogReadsCurrentCategoriesAndStreamsChannelsWithoutWritingCache', () async {
      expect(await catalog.uncachedM3uCatalog(), {
        'allCategoryKey': 'All',
        'sportsCategoryKeySuffix': ':Sports',
        'staleCategoryVisible': false,
        'allChannels': ['Eng vs SL live', 'World News'],
        'sportsChannels': ['Eng vs SL live'],
        'streamedFirstBatch': ['Eng vs SL live', 'World News'],
        'playbackChannel': 'Eng vs SL live',
        'storedCategories': ['Old category'],
        'storedChannelRows': 1,
        'categoryServiceCacheEmpty': true,
      });
    });

    test('disabledXtremeCatalogAndEpisodesUseProviderDataWithoutPersistingIt', () async {
      expect(await catalog.uncachedXtremeCatalogAndEpisodes(), {
        'providerVodCategory': 'Movies',
        'providerMovie': 'Current movie',
        'streamedMovie': 'Current movie',
        'vodParserCalls': 1,
        'persistedVodCategory': "Yesterday's movies",
        'persistedVodChannel': "Yesterday's title",
        'providerSeriesCategory': 'Shows',
        'providerEpisode': 'Current episode',
        'episodeParserCalls': 1,
        'persistedSeriesCategory': 'Old shows',
        'persistedEpisode': 'Old episode',
      });
    });
  });
}
