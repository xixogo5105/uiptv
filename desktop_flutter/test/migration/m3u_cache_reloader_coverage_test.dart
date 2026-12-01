import 'package:desktop_flutter/backend/m3u_cache_reloader_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const reloader = M3uCacheReloaderCoverageContract();

  group('M3uCacheReloaderTest', () {
    test('m3uReloader_skipsPersistenceWhenCategoryFetchIsEmpty', () {
      expect(reloader.skipsPersistenceForEmptyCategories(), {'cachedCategoriesEmpty': true, 'logsNoCategories': true});
    });
    test('m3uReloader_persistsChannelsForSuccessfulCategories_andIgnoresFailures', () {
      expect(reloader.persistsSuccessfulCategoriesAndIgnoresFailures(), {
        'savedCategoryCount': 1, 'savedChannelCount': 1,
        'logsSuccessfulSave': true, 'logsFilteredSports': true,
      });
    });
    test('m3uReloader_buildsChannelMapOncePerReload', () {
      expect(reloader.buildsChannelMapOnce(), {'channelMapBuildCount': 1, 'savedCategoryCount': 3});
    });
    test('m3uReloader_singleNonAllCategoryTreatedAsAll', () {
      expect(reloader.treatsOneNonAllCategoryAsAll(), {
        'savedCategoryCount': 1, 'savedCategoryTitle': 'All', 'savedChannelCount': 2,
        'logsSingleCategoryNormalization': true,
      });
    });
    test('m3uReloader_uncategorizedOnlyCreatedWhenItHasChannels', () {
      expect(reloader.createsUncategorizedOnlyWhenPopulated(), {
        'savedCategoryCount': 2, 'hasAll': true, 'hasSports': true, 'hasUncategorized': false,
      });
    });
    test('m3uReloader_uncategorizedCreatedWhenItHasChannelsAndOtherCategoriesExist', () {
      expect(reloader.retainsPopulatedUncategorizedAlongsideOtherCategories(), {
        'savedCategoryCount': 3, 'hasUncategorized': true,
      });
    });
    test('m3uReloader_noUncategorizedWhenOnlyAllExists', () {
      expect(reloader.avoidsUncategorizedForAllOnly(), {
        'savedCategoryCount': 1, 'savedCategoryTitle': 'All', 'hasUncategorized': false,
      });
    });
    test('m3uReloader_multipleCategoriesPreservedWhenNotSingleCategory', () {
      expect(reloader.preservesMultipleCategories(), {
        'savedCategoryCount': 3, 'hasAll': true, 'hasNews': true, 'hasSports': true,
      });
    });
    test('m3uReloader_appliesActiveFiltersBeforeSavingCache', () {
      expect(reloader.appliesFiltersBeforePersisting(), {
        'savedCategoryTitles': ['All', 'Sports', 'News'],
        'blockedChannelIdsMissing': true, 'channelCount': 4,
        'censoredCategoryLog': 'Censored Categories 1', 'censoredChannelLog': 'Censored Channels 2',
      });
    });
    test('m3uReloader_emptyEntriesFilteredOut', () {
      expect(reloader.removesEmptyCategories(), {
        'savedCategoryCount': 2, 'hasAll': true, 'hasSports': true,
        'hasNews': false, 'logsFilteredNews': true,
      });
    });
    test('m3uReloader_singleUndefinedCategoryMergedToAll', () {
      expect(reloader.mergesUndefinedGroupIntoAll(), {
        'savedCategoryCount': 1, 'savedCategoryTitle': 'All', 'savedChannelCount': 3,
        'logsSingleCategoryNormalization': true,
      });
    });
    test('m3uReloader_allEmptyCategoriesMergedToAll', () {
      expect(reloader.emptyCategoriesWithNoChannelsSaveNothing(), {'savedCategoryCount': 0});
    });
  });
}
