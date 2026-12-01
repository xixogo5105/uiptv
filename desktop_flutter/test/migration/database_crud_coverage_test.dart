import 'package:desktop_flutter/backend/database_crud_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  late DatabaseCrudCoverageContract database;
  setUp(() => database = DatabaseCrudCoverageContract());
  tearDown(() => database.close());

  group('CrudTest', () {
    test('testAccountCrud', () {
      expect(database.accountCrud(), {
        'saved': true,
        'url': 'http://test.com',
        'initialHttpMethod': 'POST',
        'initialTimezone': 'America/New_York',
        'updatedUsername': 'newUser',
        'updatedHttpMethod': 'GET',
        'updatedTimezone': 'Europe/London',
        'deleted': true,
      });
    });
    test('testAccountDefaultValues', () {
      expect(database.accountDefaultValues(), {
        'saved': true,
        'httpMethod': 'GET',
        'timezone': 'Europe/London',
      });
    });
    test('testCategoryCrud', () {
      expect(database.categoryCrud(), {
        'count': 1,
        'title': 'Category 1',
        'emptyAfterDelete': true,
      });
    });
    test('testChannelCrudAndPlayerService', () {
      expect(database.channelCrudAndPlayerService(), {
        'count': 1,
        'name': 'Player Test Channel',
        'resolvedUrl': 'http://someurl.com/playfile.ts',
      });
    });
    test('testGlobalCacheClear', () {
      expect(database.globalCacheClear(), {
        'accountSaved': true,
        'categoryCountBefore': 1,
        'channelCountBefore': 1,
        'channelCountAfter': 0,
        'categoriesEmptyAfter': true,
      });
    });
    test('testBookmarkCrud', () {
      expect(database.bookmarkCrud(), {
        'bookmarksNotEmpty': true,
        'bookmarkedBeforeToggle': true,
        'fetchedBookmarkExists': true,
        'fetchedChannelName': 'Test Channel',
        'bookmarkedAfterToggle': false,
        'favoriteCategoryExists': true,
      });
    });
    test('testConfigurationCrud', () {
      expect(database.configurationCrud(), {
        'configurationExists': true,
        'playerPath1': 'path1',
        'initialServerPort': '8080',
        'theme': 'LIGHT',
        'updatedServerPort': '9090',
      });
    });
  });

  group('DbWrapperCoverageTest', () {
    test('accountDb_saveServerPortalUrl_ignoresUnsavedAccounts_andPersistsSavedOnes', () {
      expect(database.accountPortalUrlUpdate(), {
        'accountAndCategoryDatabasesExist': true,
        'unsavedAccountMissing': true,
        'savedAccountExists': true,
        'portalUrl': 'http://portal.test/server/load.php',
      });
    });
    test('categoryDb_lookupHelpers_returnOnlyRowsForTheMatchingAccount', () {
      expect(database.categoryLookupScopedToAccount(), {
        'accountACategoryCount': 2,
        'foundForOwner': true,
        'hiddenFromOtherAccount': true,
      });
    });
    test('seriesWatchStateDb_clearHelpers_removeScopedRows', () {
      expect(database.seriesWatchStateScopedClears(), {
        'initialAccountRows': 2,
        'categoryRows': 1,
        'clearedCategorySeriesMissing': true,
        'otherCategorySeriesRows': 1,
        'emptyAfterClearAll': true,
        'emptyAfterAccountDelete': true,
      });
    });
    test('seriesWatchingNowSnapshotDb_clearHelpers_removeScopedRows', () {
      expect(database.watchingNowSnapshotScopedClears(), {
        'initialAccountRows': 2,
        'firstSeriesTitle': 'Alpha',
        'clearedSnapshotMissing': true,
        'otherSeriesRows': 1,
        'emptyAfterClearAll': true,
        'emptyAfterAccountDelete': true,
      });
    });
    test('databasePatchesUtils_resourceProbesAndBaselineWork', () {
      expect(database.databaseResourcesAndBaseline(), {
        'migrationsListExists': true,
        'baselineExists': true,
        'accountTableCreated': true,
      });
    });
    test('baseDb_helpersHandleBlankNumbersAndSqlExceptions', () {
      expect(database.baseDbSafeColumnReads(), {
        'text': 'text',
        'missingString': null,
        'blankInt': 0,
        'intValue': 7,
        'missingInt': 0,
        'blankBoolean': false,
        'oneBoolean': true,
        'missingBoolean': false,
      });
    });
    test('sqlConnection_applySchemaPrefersMigrationsThenBaselineAndFailsWhenMissing', () {
      expect(database.schemaSelectionFallbacks(), {
        'migrationsApplied': true,
        'baselineApplied': true,
        'missingSchemaThrowsIllegalState': true,
      });
    });
    test('sqlConnection_helpers_detectBusyState_andInterruptedSleep', () {
      expect(database.busyRetryAndInterruptedSleep(), {
        'directBusyDetected': true,
        'wrappedBusyDetected': true,
        'otherErrorNotBusy': true,
        'interruptedSleepRaisesDatabaseAccess': true,
      });
    });
    test(
      'databasePatchesUtils_privateHelpers_coverDirectiveParsingAndFallbacks',
      () {
        expect(database.migrationPrivateHelperCoverage(), {
          'directive': '--@add_column Account testColumn TEXT',
          'noDirective': null,
          'illegalArgumentFallback': 'IllegalArgumentException',
          'truncatedErrorLength': 1000,
          'missingResourceAbsent': true,
          'addAndDropDoNotThrow': true,
          'unsupportedDirectiveIsSqlError': true,
        });
      },
    );
    test('vodAndSeriesCaches_reportFreshnessAndSupportDeleteLookups', () {
      expect(database.vodAndSeriesCategoryWrappers(), {
        'vodFresh': true,
        'vodStaleAtZeroAge': false,
        'seriesFresh': true,
        'seriesStaleAtZeroAge': false,
        'vodExtraJson': '{"kind":"vod"}',
        'seriesExtraJson': '{"kind":"series"}',
        'vodRowsDeleted': true,
        'seriesRowsDeleted': true,
      });
    });
    test('vodAndSeriesChannelWrappers_coverFreshnessLookupsAndDeletes', () {
      expect(database.vodAndSeriesChannelWrappers(), {
        'vodChannelExists': true,
        'vodFresh': true,
        'vodStaleAtZeroAge': false,
        'seriesBatchRows': 3,
        'emptySeriesBatch': true,
        'seriesFresh': true,
        'seriesStaleAtZeroAge': false,
        'vodRowsDeleted': true,
        'seriesRowsDeleted': true,
      });
    });
    test('seriesEpisodeDb_usesFreshestCategoryAndSupportsAccountDelete', () {
      expect(database.freshestSeriesEpisodesAndAccountDelete(), {
        'freshestCategoryFresh': true,
        'freshestCategoryStaleAtZeroAge': false,
        'freshInAnyCategory': true,
        'freshestEpisodeId': 'ep-2',
        'missingSeriesEmpty': true,
        'emptyAfterAccountDelete': true,
      });
    });
  });
}
