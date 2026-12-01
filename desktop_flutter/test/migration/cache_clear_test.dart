import 'package:desktop_flutter/backend/cache_clear_contract.dart';
import 'package:desktop_flutter/backend/database_access_exception.dart';
import 'package:test/test.dart';

void main() {
  group('ConfigurationDbCacheClearTest', () {
    test('clearCache_clearsOnlyTargetAccount_forAllCacheTablesIncludingVodAndSeries', () {
      final database = CacheClearDatabaseFixture(
        rowsByAccount: {
          'first': {'Category': 1, 'Channel': 1, 'VodCategory': 1, 'VodChannel': 1, 'SeriesCategory': 1, 'SeriesChannel': 1},
          'second': {'Category': 1, 'Channel': 1, 'VodCategory': 1, 'VodChannel': 1, 'SeriesCategory': 1, 'SeriesChannel': 1},
        },
        portalUrls: {'first': 'http://portal/first', 'second': 'http://portal/second'},
      );
      final cache = CacheClearContract();
      cache.clearAccount(database, 'first');

      for (final table in cacheTableNames) {
        expect(cache.rowsForAccount(database, table, 'first'), 0);
        expect(cache.rowsForAccount(database, table, 'second'), 1);
      }
      expect(cache.portalUrl(database, 'first'), isNull);
      expect(cache.portalUrl(database, 'second'), isNotEmpty);
      expect(cache.freelistCount, 0);
    });

    test('clearAllCache_clearsAllCacheTablesIncludingVodAndSeries', () {
      final database = CacheClearDatabaseFixture(
        rowsByAccount: {
          'first': {'Category': 1, 'Channel': 1, 'VodCategory': 1, 'VodChannel': 1, 'SeriesCategory': 1, 'SeriesChannel': 1},
          'second': {'Category': 1, 'Channel': 1, 'VodCategory': 1, 'VodChannel': 1, 'SeriesCategory': 1, 'SeriesChannel': 1},
        },
        portalUrls: {'first': 'http://portal/first', 'second': 'http://portal/second'},
      );
      final cache = CacheClearContract();
      cache.clearAll(database);

      for (final table in cacheTableNames) {
        expect(cache.tableRows(database, table), 0);
      }
      expect(cache.portalUrl(database, 'first'), isNull);
      expect(cache.portalUrl(database, 'second'), isNull);
      expect(cache.freelistCount, 0);
    });

    test('clearCache_removesOldLiveChannelsBeforeReloadSavesNewOnes', () {
      final database = CacheClearDatabaseFixture(
        rowsByAccount: {'reload': {'Category': 1, 'Channel': 1}},
        portalUrls: {'reload': 'http://portal/reload'},
      );
      final cache = CacheClearContract();
      cache.clearAccount(database, 'reload');
      expect(cache.tableRows(database, 'Category'), 0);
      expect(cache.tableRows(database, 'Channel'), 0,
          reason: 'Live channel rows must be removed before categories are recreated');
      expect(cache.orphanedLiveChannelCount, 0);

      cache.saveLiveCategoryAndChannel(
        database: database, accountId: 'reload', categoryId: 'live-new', channelId: 'live-new-ch',
      );
      expect(cache.tableRows(database, 'Category'), 1);
      expect(cache.tableRows(database, 'Channel'), 1,
          reason: 'Reload should leave only the newly saved live channel row');
      expect(cache.orphanedLiveChannelCount, 0,
          reason: 'Reload should not leave detached live-channel rows behind');
      expect(cache.rowsForAccount(database, 'Channel', 'reload'), 1);
    });

    test('clearCache_isAtomic_doesNotLeavePartiallyClearedAccount_whenLaterStepFails', () {
      final database = CacheClearDatabaseFixture(
        rowsByAccount: {'atomic': {'Category': 1, 'Channel': 1, 'VodCategory': 1}},
        portalUrls: {'atomic': 'http://portal.example/server'},
        missingTables: {'SeriesEpisode'},
      );
      final cache = CacheClearContract();
      expect(cache.tableExists(database, 'SeriesEpisode'), isFalse,
          reason: 'Test precondition: the cacheable table must be missing so clearCache hits a failure mid-sequence');
      expect(
        () => cache.clearAccountTransactionally(database, 'atomic'),
        throwsA(isA<DatabaseAccessException>()),
      );

      expect(cache.rowsForAccount(database, 'Category', 'atomic'), 1,
          reason: 'A failed clear must roll back instead of leaving categories deleted');
      expect(cache.rowsForAccount(database, 'Channel', 'atomic'), 1,
          reason: 'A failed clear must roll back instead of leaving channels deleted');
      expect(cache.rowsForAccount(database, 'VodCategory', 'atomic'), 1);
      expect(cache.portalUrl(database, 'atomic'), 'http://portal.example/server',
          reason: 'A failed clear must not blank the persisted portal endpoint');
    });
  });
}

