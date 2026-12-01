import 'package:desktop_flutter/backend/database_access_exception.dart';
import 'package:desktop_flutter/backend/database_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  late BackendDatabaseCoverageContract backend;
  setUp(() => backend = BackendDatabaseCoverageContract());
  tearDown(() => backend.close());

  group('ConfigurationApplicationServiceTest', () {
    test('configurationDatabaseAndServerFacadeMethods_delegateSafely', () {
      backend.saveConfiguration(
        const BackendConfigurationFixture(serverPort: '9999'),
      );
      expect(backend.readConfiguration().serverPort, '9999');
      expect(backend.databasePath, isNotEmpty);
      expect(backend.serverRunning, isFalse);
      backend.stopServer();
    });

    test('clearWatchingNowState_removesSeriesAndVodState', () {
      backend.clearWatchingNowState();
      expect(backend.seriesWatchStateCount, 0);
      expect(backend.sqliteFreelistCount, 0);
    });
  });

  group('AccountCategoryDbCoverageTest', () {
    test('accountDb_saveUpdateAndDefaultPopulatePaths', () {
      const saved = DatabaseCoverageAccount(
        id: 'acc-main-id',
        name: 'acc-main',
        username: 'user',
        type: 'm3u8_url',
        httpMethod: 'POST',
        timezone: 'America/New_York',
        pinToTop: true,
        serverPortalUrl: 'http://portal.test/server',
      );
      backend.saveAccount(saved);
      final loaded = backend.accountByName('acc-main')!;
      expect(loaded.httpMethod, 'POST');
      expect(loaded.timezone, 'America/New_York');
      expect(loaded.pinToTop, isTrue);
      expect(loaded.serverPortalUrl, 'http://portal.test/server');

      backend.saveAccount(
        const DatabaseCoverageAccount(
          id: 'acc-main-id',
          name: 'acc-main',
          username: 'new-user',
          type: 'm3u8_url',
          httpMethod: 'PUT',
          timezone: 'Asia/Tokyo',
          pinToTop: false,
        ),
      );
      final updated = backend.accountById('acc-main-id')!;
      expect(updated.username, 'new-user');
      expect(updated.httpMethod, 'PUT');
      expect(updated.timezone, 'Asia/Tokyo');
      expect(updated.pinToTop, isFalse);
      expect(backend.accounts, isNotEmpty);

      backend.insertAccountDefaultsFixture();

      backend.saveServerPortalUrl(
        const DatabaseCoverageAccount(
          id: '',
          name: 'unsaved',
          username: 'user',
          type: 'stalker_portal',
          httpMethod: 'GET',
          timezone: 'Europe/London',
          pinToTop: false,
          serverPortalUrl: 'http://portal.test/ignored',
        ),
      );
      expect(backend.accountByName('unsaved'), isNull);
      final defaults = backend.accountByName('acc-defaults');
      expect(defaults, isNotNull);
      expect(defaults!.type, 'stalker_portal');
      expect(defaults.httpMethod, 'GET');
      expect(defaults.timezone, 'Europe/London');
    });

    test('categoryDb_crudAndErrorPathCoverage', () {
      backend.saveAccount(
        const DatabaseCoverageAccount(
          id: 'cat-a-id',
          name: 'cat-a',
          username: 'user',
          type: 'm3u8_url',
          httpMethod: 'GET',
          timezone: 'Europe/London',
          pinToTop: false,
        ),
      );
      backend.saveAccount(
        const DatabaseCoverageAccount(
          id: 'cat-b-id',
          name: 'cat-b',
          username: 'user',
          type: 'm3u8_url',
          httpMethod: 'GET',
          timezone: 'Europe/London',
          pinToTop: false,
        ),
      );
      backend.saveCategories('cat-a-id', const [
        DatabaseCoverageCategory(
          id: 'news',
          databaseId: 'news-db',
          accountId: 'cat-a-id',
          title: 'News',
        ),
        DatabaseCoverageCategory(
          id: 'sports',
          databaseId: 'sports-db',
          accountId: 'cat-a-id',
          title: 'Sports',
        ),
      ]);
      final categories = backend.categoriesForAccount('cat-a-id');
      expect(categories, hasLength(2));
      final sports = categories.firstWhere((c) => c.title == 'Sports');
      expect(
        backend.categoryByDatabaseId(sports.databaseId, 'cat-a-id'),
        isNotNull,
      );
      expect(
        backend.categoryByDatabaseId(sports.databaseId, 'cat-b-id'),
        isNull,
      );
      expect(backend.categoriesForAccount('cat-a-id'), hasLength(2));
      backend.deleteCategoriesForAccount('cat-a-id');
      expect(backend.categoriesForAccount('cat-a-id'), isEmpty);
      expect(
        () => backend.deleteCategoriesForAccountWithFailure('999'),
        throwsA(isA<DatabaseAccessException>()),
      );
    });
  });

  group('ChannelDbCoverageTest', () {
    test('insertCountLookupAndDeleteByAccount_coverDirectDbPaths', () {
      backend.saveAccount(
        const DatabaseCoverageAccount(
          id: 'channel-account',
          name: 'channel-db-coverage',
          username: 'user',
          type: 'm3u8_url',
          httpMethod: 'GET',
          timezone: 'Europe/London',
          pinToTop: false,
        ),
      );
      backend.saveCategories('channel-account', const [
        DatabaseCoverageCategory(
          id: 'cat-1',
          databaseId: 'cat-db',
          accountId: 'channel-account',
          title: 'Sports',
        ),
      ]);
      const one = DatabaseCoverageChannel(
        id: 'ch-1',
        name: 'One',
        manifestType: '',
      );
      const two = DatabaseCoverageChannel(
        id: 'ch-2',
        name: 'Two',
        manifestType: 'dash',
        drmLicenseUrl: 'http://license',
      );
      backend.insertChannel('cat-db', one);
      backend.insertChannel('cat-db', two);
      expect(backend.channelCountForAccount('channel-account'), 2);
      backend.saveChannels('missing-category', 'channel-account', [one]);
      expect(
        backend.channelCountForAccount('channel-account'),
        2,
        reason: 'A stale category must not delete unrelated cached channels',
      );
      final channels = backend.channelsForCategory('cat-db');
      expect(channels, hasLength(2));
      expect(channels.any((c) => c.name == 'One'), isTrue);
      expect(
        channels.any((c) => c.name == 'Two' && c.manifestType == 'dash'),
        isTrue,
      );
      expect(
        backend.channelByIdAndAccount('ch-2', 'channel-account')!.drmLicenseUrl,
        'http://license',
      );
      expect(
        backend.channelByIdAndAccount('missing', 'channel-account'),
        isNull,
      );
      backend.deleteChannelsForAccount('channel-account');
      expect(backend.channelCountForAccount('channel-account'), 0);
      expect(backend.channelsForCategory('cat-db'), isEmpty);
    });

    test('saveAllDedupesCaseInsensitiveWithoutExtraCopies', () {
      backend.saveAccount(
        const DatabaseCoverageAccount(
          id: 'channel-db-dedupe-id',
          name: 'channel-db-dedupe',
          username: 'user',
          type: 'm3u8_url',
          httpMethod: 'GET',
          timezone: 'Europe/London',
          pinToTop: false,
        ),
      );
      backend.saveCategories('channel-db-dedupe-id', const [
        DatabaseCoverageCategory(
          id: 'cat-1',
          databaseId: 'category-db',
          accountId: 'channel-db-dedupe-id',
          title: 'Sports',
        ),
      ]);
      const rows = [
        DatabaseCoverageChannel(id: 'ESPN', name: 'ESPN', manifestType: ''),
        DatabaseCoverageChannel(
          id: 'espn',
          name: 'Duplicate ESPN',
          manifestType: '',
        ),
        DatabaseCoverageChannel(id: '', name: 'Sky Sports', manifestType: ''),
        DatabaseCoverageChannel(id: '', name: ' sky sports ', manifestType: ''),
      ];
      backend.saveChannels('category-db', 'channel-db-dedupe-id', rows);
      final channels = backend.channelsForCategory('category-db');
      expect(channels, hasLength(2));
      expect(channels.any((c) => c.name == 'ESPN'), isTrue);
      expect(channels.any((c) => c.name == 'Sky Sports'), isTrue);
    });
  });
}
