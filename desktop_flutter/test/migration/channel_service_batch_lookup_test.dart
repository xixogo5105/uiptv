import 'package:desktop_flutter/backend/channel_service_batch_lookup_contract.dart';
import 'package:test/test.dart';

void main() {
  const channels = ChannelServiceBatchLookupContract();
  const categories = CategoryServiceCoverageContract();

  group('ChannelServiceBatchLookupTest', () {
    test('cachedVodLookupStreamsDatabasePagesWithoutReplayingFullList', () {
      expect(channels.cachedVodPages(), {
        'resultCount': 101, 'emittedBatchSizes': [100, 1],
        'progressFetchedItems': [100, 101], 'lastTotalItems': 101,
      });
    });
    test('getChannelsByChannelIdsAndAccount_returnsOnlyRequestedChannelsForAccount', () {
      expect(channels.requestedChannelIds(), {'count': 2, 'ids': ['one', 'three']});
    });
    test('getChannelsByChannelIdsAndAccount_deduplicatesRequestedIds', () {
      expect(channels.deduplicatedChannelIds(), {'count': 2, 'dupCount': 1, 'otherCount': 1});
    });
    test('getChannelsByChannelIdsAndAccount_returnsEmptyForNullBlankOrMissingInput', () {
      expect(channels.emptyChannelIdInputs(), {
        'nullResultNotNull': true, 'nullIdsEmpty': true, 'emptyIdsEmpty': true,
        'blankIdsEmpty': true, 'blankAccountEmpty': true, 'nullAccountEmpty': true,
      });
    });
    test('cachedLiveLookup_fallsBackFromIdToNameAcrossCategories', () {
      expect(channels.cachedLiveIdOrNameFallback(), {
        'byId': 'live-1', 'byNormalizedName': 'live-2',
        'emptyLookupMissing': true, 'nullAccountMissing': true,
      });
    });
    test('cachedVodAndSeriesLookup_resolvesCategoryByDbIdTitleOrProviderId', () {
      expect(channels.cachedVodAndSeriesCategoryResolution(), {
        'vodByDatabaseId': 'vod-1', 'vodByTitle': 'vod-1',
        'vodByProviderId': 'vod-1', 'unknownCategoryMissing': true,
        'seriesByTitle': 'series-1', 'seriesByProviderId': 'series-1',
      });
    });
    test('privateHelpers_coverLogoFallbackDedupeThrottleAndCategoryResolution', () {
      expect(channels.privateLogoDedupeThrottleAndCategoryRules(), {
        'categoryByDatabaseId': 'category-db-id', 'categoryByTitle': 'category-db-id',
        'categoryByProviderId': 'category-db-id', 'blankCategory': '',
        'streamIcon': 'http://logo.test/img.png', 'cover': 'http://logo.test/cover.png',
        'movieImage': 'http://logo.test/movie.png', 'invalidExtraJson': '',
        'absoluteLogo': 'http://cdn.test/logo.png', 'blankLogo': '',
        'relativeLogo': 'http://portal.test/logo.png', 'protocolRelativeLogo': 'http://cdn.test/logo.png',
        'invalidPortalLogo': '/logo.png', 'singleQuotedLogo': 'logo.png',
        'doubleQuotedLogo': 'logo.png', 'dedupedCount': 2, 'nullDedupeEmpty': true,
        'successThrottleDelay': 0, 'failureThrottleDelay': 0,
      });
    });
    test('parsesPaginationItvVodAndSeriesJsonVariants', () {
      expect(channels.paginationAndProviderJsonVariants(), {
        'paginationTotal': 42, 'paginationPages': 5, 'jsPaginationTotal': 12,
        'jsPaginationPages': 2, 'emptyPaginationNull': true, 'invalidPaginationNull': true,
        'liveCount': 1, 'liveCategoryId': 'news', 'invalidLiveEmpty': true,
        'vodCount': 1, 'vodName': 'Movie Name', 'vodLogo': 'http://portal.test/covers/movie.jpg',
        'seriesCount': 2, 'firstSeriesEpisodeName': 'Series Name - Episode 1',
        'invalidSeriesEmpty': true,
      });
    });
    test('channelParamsAndProgressRecordsExposeExpectedValues', () {
      expect(channels.channelParamsAndProgress(), {
        'seriesType': 'series', 'movieId': '0', 'seasonId': 'season-1', 'seriesPage': '3',
        'fetchedItems': 1, 'totalItems': 2, 'pageNumber': 3, 'pageCount': 4,
      });
    });
    test('privateHelpersCoverPaginationFilteringAndPortalAddressBranches', () {
      expect(channels.privatePaginationFilterAndPortalRules(), {
        'vodPage': '2', 'itvGenre': 'cat', 'preferredMovieImage': 'movie',
        'preferredCover': 'cover', 'nullPreferredLogo': '', 'parentalFilterPreservesChannels': true,
        'nullCancellationMeansNotCancelled': true, 'trueCancellationMeansCancelled': true,
        'falseLogoCancellation': false, 'trueLogoCancellation': true,
        'emptyPage': true, 'populatedPage': false, 'emptyPageLimit': 200,
        'populatedPageLimit': 6, 'clampedProgress': [0, 0, 1, 0],
        'nullProgressCallbackAccepted': true, 'nullAccountOrigin': 'https://',
        'portalOrigin': 'http://portal.test:8080', 'invalidPortalOrigin': 'https://',
      });
    });
  });

  group('CategoryServiceCoverageTest', () {
    test('getCached_readsAppropriateBackingStore', () {
      expect(categories.cachedBackingStores(), {
        'nullAccountEmpty': true, 'liveCount': 1, 'vodCount': 1, 'seriesCount': 1,
      });
    });
    test('get_usesFreshVodSeriesCacheWithoutProviderCall', () {
      expect(categories.freshVodSeriesCache(), {'count': 1, 'title': 'Movies'});
    });
    test('get_fetchesAndStoresVodSeriesCategoriesWhenCacheMissing', () {
      expect(categories.fetchAndStoreMissingCategories(), {
        'count': 1, 'title': 'Cinema', 'storedCount': 1,
      });
    });
    test('get_nonLiveXtremeUsesCategoryDbCacheAndReadToJsonSerializesResults', () {
      expect(categories.nonLiveCacheAndJson(), {'count': 1, 'jsonContainsTitle': true});
    });
    test('get_m3u8LocalReloadsCategoriesFromPlaylist', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="one" group-title="News",News One
http://example.test/news.m3u8
#EXTINF:-1 tvg-id="two" group-title="Sports",Sports One
http://example.test/sports.m3u8
''';
      expect(categories.localM3uReload(playlist), {
        'atLeastTwoCategories': true, 'categoryCacheNotEmpty': true,
      });
    });
  });
}
