import 'dart:io';

import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_catalog_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_settings_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_publication_store.dart';
import 'package:desktop_flutter/backend/sqlite_bookmark_category_store.dart';
import 'package:desktop_flutter/backend/sqlite_recent_bookmark_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_bookmark_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late UiptvApiClient api;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('direct-account-api-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    api = UiptvApiClient(
      baseUrl: '',
      bearerToken: '',
      accountStore: SqliteDesktopApiAccountStore(database: database),
      settingsStore: SqliteDesktopApiSettingsStore(database: database),
      catalogStore: SqliteDesktopApiCatalogStore(database: database),
      publicationStore: SqliteDesktopPublicationStore(database: database),
      bookmarkCategoryStore: SqliteBookmarkCategoryStore(database: database),
      recentBookmarkStore: SqliteRecentBookmarkStore(database: database),
      bookmarkStore: SqliteDesktopBookmarkStore(database: database),
    );
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('accountUiOperationsCallLocalServicesWithoutTheHttpGateway', () async {
    final created = await api.createAccount({
      'accountName': 'local-account',
      'type': 'M3U8_URL',
      'm3u8Path': 'https://playlist.test/list.m3u',
      'cacheEnabled': false,
    });
    final id = created['dbId'] as String;
    expect(created['accountName'], 'local-account');

    final summaries = await api.accounts();
    expect(summaries.single.dbId, id);
    expect(summaries.single.accountName, 'local-account');

    final details = await api.accountDetails(id);
    expect(details['m3u8Path'], 'https://playlist.test/list.m3u');

    final updated = await api.updateAccount(id, {
      'accountName': 'renamed-local-account',
      'type': 'M3U8_URL',
      'cacheEnabled': true,
    });
    expect(updated['accountName'], 'renamed-local-account');
    expect((await api.accounts()).single.cacheEnabled, isTrue);

    await api.deleteAccount(id);
    expect(await api.accounts(), isEmpty);
    await expectLater(
      api.accountDetails(id),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );
  });

  test('settingsUiOperationsUseDurableLocalConfiguration', () async {
    final before = await api.settings();
    expect(before['serverPort'], '8888');

    final updated = await api.updateSettings({
      'themeMode': 'dark',
      'serverPort': '9001',
      'cacheExpiryDays': '45',
      'tmdbReadAccessToken': '  private-token  ',
    });
    expect(updated['themeMode'], 'dark');
    expect(updated['serverPort'], '9001');
    expect(updated['cacheExpiryDays'], 45);
    expect(updated['restartRequired'], isTrue);
    expect(updated.containsKey('tmdbReadAccessToken'), isFalse);
    expect(updated['tmdbTokenConfigured'], isTrue);

    final reopened = UiptvApiClient(
      baseUrl: '',
      bearerToken: '',
      settingsStore: SqliteDesktopApiSettingsStore(database: database),
    );
    expect((await reopened.settings())['themeMode'], 'dark');
    expect((await reopened.settings())['serverPort'], '9001');
    expect((await reopened.settings())['tmdbTokenConfigured'], isTrue);
    reopened.close();

    await expectLater(
      api.updateSettings({'serverPort': '70000'}),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          400,
        ),
      ),
    );
    expect((await api.settings())['serverPort'], '9001');
  });

  test('publicationUiOperationsUseTheDurableLocalDatabase', () async {
    final account = await api.createAccount({
      'accountName': 'published-local',
      'type': 'M3U8_URL',
      'm3u8Path': 'https://playlist.test/local.m3u',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [71, 'provider-category', accountId, 'itv', 'News'],
    );
    database.execute(
      'INSERT INTO Channel(id, channelId, categoryId, name, cmd) '
      'VALUES (?, ?, ?, ?, ?)',
      [101, 'provider-channel', '71', 'Station', 'https://stream.test/live'],
    );

    await api.savePublication({
      'mode': 'multi-group',
      'accountIds': [accountId],
      'categories': [
        {'accountId': accountId, 'category': 'News', 'selected': true},
      ],
      'channels': [
        {
          'accountId': accountId,
          'category': 'News',
          'channelId': 'provider-channel',
          'selected': true,
        },
      ],
    });

    final selection = await api.publication();
    expect(selection['accountIds'], [accountId]);
    expect(selection['mode'], 'multi-group');
    final playlist = await api.publicationPlaylist(accountId);
    expect(playlist.single['name'], 'News');
    expect(playlist.single['channels'].single['id'], 'provider-channel');
    await expectLater(
      api.publicationPlaylist('404'),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );
  });

  test('cachedCategoriesUseLocalDatabaseIdsAndJavaAllCategoryRules', () async {
    final account = await api.createAccount({
      'accountName': 'cached-stalker',
      'type': 'STALKER_PORTAL',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO Category(id, categoryId, accountId, accountType, title, alias) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [71, 'provider-category-71', accountId, 'itv', 'Drama', 'dr'],
    );

    final categories = await api.categories(accountId: accountId);
    expect(categories.map((category) => category.dbId), ['all', '71']);
    expect(categories.last.title, 'Drama');
    expect(categories.last.alias, 'dr');

    final filtered = await api.categories(
      accountId: accountId,
      search: 'provider-category',
    );
    expect(filtered.map((category) => category.dbId), ['71']);
  });

  test(
    'cachedLiveChannelsUseLocalRowsAndJavaPagingWithoutTheHttpGateway',
    () async {
      final account = await api.createAccount({
        'accountName': 'cached-live',
        'type': 'M3U8_URL',
        'm3u8Path': 'https://playlist.test/list.m3u',
        'cacheEnabled': false,
      });
      final accountId = account['dbId'] as String;
      database.execute(
        'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
        'VALUES (?, ?, ?, ?, ?)',
        [71, 'provider-category', accountId, 'itv', 'News'],
      );
      database.execute(
        'INSERT INTO Channel(id, channelId, categoryId, name, number, cmd, '
        'logo, hd, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          101,
          'provider-one',
          '71',
          'One',
          '1',
          'https://stream.test/1',
          '',
          1,
          1,
        ],
      );
      database.execute(
        'INSERT INTO Channel(id, channelId, categoryId, name, number, cmd) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [102, 'provider-two', '71', 'Two', '2', 'https://stream.test/2'],
      );
      database.execute(
        'INSERT INTO Bookmark(accountName, channelId, channelName, accountAction) '
        'VALUES (?, ?, ?, ?)',
        ['cached-live', 'provider-two', 'Two', 'itv'],
      );

      final page = await api.channels(
        accountId: accountId,
        categoryDbId: '71',
        page: 2,
        pageSize: 1,
      );

      expect(page.items, hasLength(1));
      expect(page.items.single.dbId, '102');
      expect(page.items.single.name, 'Two');
      expect(page.items.single.playbackId, isEmpty);
      expect(page.items.single.isBookmarked, isTrue);
      expect(page.items.single.bookmarkId, isNotEmpty);
      expect(page.nextPage, 3);
      expect(page.hasMore, isFalse);
      expect(page.apiOffset, 0);
    },
  );

  test(
    'categoryRemovalUsesLocalCategoryIdsAndPersistsJavaCacheDeletion',
    () async {
      final account = await api.createAccount({
        'accountName': 'remove-cache',
        'type': 'XTREME_API',
        'cacheEnabled': true,
      });
      final accountId = account['dbId'] as String;
      database.execute(
        'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
        'VALUES (?, ?, ?, ?, ?)',
        [78, 'provider-category-78', accountId, 'itv', 'News'],
      );
      database.execute(
        'INSERT INTO Channel(id, channelId, categoryId, name, cmd) '
        'VALUES (?, ?, ?, ?, ?)',
        [108, 'provider-channel-108', '78', 'Station', 'https://stream.test/a'],
      );

      final removed = await api.removeCachedCategories(
        accountId: accountId,
        mode: 'itv',
        categoryIds: const ['78'],
      );

      expect(removed, {
        'mode': 'itv',
        'requestedCategoryCount': 1,
        'removedCategoryCount': 1,
        'removedItemCount': 1,
      });
      expect(
        database.query('SELECT id FROM Category WHERE id = ?', [78]),
        isEmpty,
      );
      expect(
        database.query('SELECT id FROM Channel WHERE id = ?', [108]),
        isEmpty,
      );
    },
  );

  test('categoryRemovalRejectsTheAllSentinelWithoutDeletingAnything', () async {
    final account = await api.createAccount({
      'accountName': 'retain-all-cache',
      'type': 'XTREME_API',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [79, 'provider-category-79', accountId, 'itv', 'News'],
    );

    await expectLater(
      api.removeCachedCategories(
        accountId: accountId,
        mode: 'itv',
        categoryIds: const ['all'],
      ),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          400,
        ),
      ),
    );
    expect(
      database.query('SELECT id FROM Category WHERE id = ?', [79]),
      isNotEmpty,
    );
  });

  test('vodCategoryRemovalUsesProviderIdsAndPreservesWatchState', () async {
    final account = await api.createAccount({
      'accountName': 'remove-vod-cache',
      'type': 'XTREME_API',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO VodCategory(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [80, 'provider-vod-category', accountId, 'vod', 'Movies'],
    );
    database.execute(
      'INSERT INTO VodChannel(id, channelId, categoryId, accountId, name) '
      'VALUES (?, ?, ?, ?, ?)',
      [180, 'provider-vod-channel', 'provider-vod-category', accountId, 'Film'],
    );
    database.execute(
      'INSERT INTO VodWatchState(accountId, categoryId, vodId, vodName) '
      'VALUES (?, ?, ?, ?)',
      [accountId, 'provider-vod-category', 'provider-vod-channel', 'Film'],
    );

    final result = await api.removeCachedCategories(
      accountId: accountId,
      mode: 'vod',
      categoryIds: const ['80'],
    );

    expect(result['removedCategoryCount'], 1);
    expect(result['removedItemCount'], 1);
    expect(
      database.query('SELECT id FROM VodChannel WHERE id = ?', [180]),
      isEmpty,
    );
    expect(
      database.query(
        'SELECT id FROM VodWatchState WHERE accountId = ? AND vodId = ?',
        [accountId, 'provider-vod-channel'],
      ),
      hasLength(1),
    );
  });

  test('seriesCategoryRemovalDeletesEpisodesAndPreservesWatchingReferences', () async {
    final account = await api.createAccount({
      'accountName': 'remove-series-cache',
      'type': 'XTREME_API',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO SeriesCategory(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [81, 'provider-series-category', accountId, 'series', 'Comedy'],
    );
    database.execute(
      'INSERT INTO SeriesChannel(id, channelId, categoryId, accountId, name) '
      'VALUES (?, ?, ?, ?, ?)',
      [181, 'provider-series', 'provider-series-category', accountId, 'Series'],
    );
    database.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, name) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        accountId,
        'provider-series-category',
        'provider-series',
        'ep-1',
        'Episode 1',
      ],
    );
    database.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, name) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        accountId,
        'provider-series-category',
        'provider-series',
        'ep-2',
        'Episode 2',
      ],
    );
    database.execute(
      'INSERT INTO SeriesWatchState(accountId, mode, categoryId, seriesId) '
      'VALUES (?, ?, ?, ?)',
      [accountId, 'series', 'provider-series-category', 'provider-series'],
    );
    database.execute(
      'INSERT INTO SeriesWatchingNowSnapshot(accountId, categoryId, seriesId, '
      'categoryDbId, seriesTitle, episodesJson, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        accountId,
        'provider-series-category',
        'provider-series',
        '81',
        'Series',
        '[]',
        1,
      ],
    );

    final result = await api.removeCachedCategories(
      accountId: accountId,
      mode: 'series',
      categoryIds: const ['81'],
    );

    expect(result['removedCategoryCount'], 1);
    expect(result['removedItemCount'], 3);
    expect(
      database.query('SELECT id FROM SeriesChannel WHERE id = ?', [181]),
      isEmpty,
    );
    expect(
      database.query('SELECT id FROM SeriesEpisode WHERE accountId = ?', [
        accountId,
      ]),
      isEmpty,
    );
    expect(
      database.query('SELECT id FROM SeriesWatchState WHERE accountId = ?', [
        accountId,
      ]),
      hasLength(1),
    );
    expect(
      database.query(
        'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ?',
        [accountId],
      ),
      hasLength(1),
    );
  });

  test('m3uUncategorizedCategoryWithoutCachedChannelsIsOmitted', () async {
    final account = await api.createAccount({
      'accountName': 'cached-m3u',
      'type': 'M3U8_URL',
      'm3u8Path': 'https://playlist.test/list.m3u',
      'cacheEnabled': true,
    });
    final accountId = account['dbId'] as String;
    database.execute(
      'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [72, 'uncat-provider-id', accountId, 'itv', 'Uncategorized'],
    );

    final categories = await api.categories(accountId: accountId);
    expect(categories.map((category) => category.dbId), ['all']);
  });

  test('bookmarkCategoryUiOperationsUseTheLocalDatabaseWithoutHttp', () async {
    await expectLater(
      api.addBookmarkCategory('  '),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          400,
        ),
      ),
    );
    await api.addBookmarkCategory(' Sports ');
    final categories = await api.bookmarkCategories();
    expect(categories, hasLength(1));
    expect(categories.single.name, 'Sports');
    final categoryId = categories.single.id;

    await api.deleteBookmarkCategory(categoryId);
    expect(await api.bookmarkCategories(), isEmpty);
    await expectLater(
      api.deleteBookmarkCategory('99999'),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );
  });

  test('translationsUseTheLocalAllowlistWithoutHttp', () async {
    expect(await api.translations(const ['bookmarkRecent', 'autoAll']), {
      'bookmarkRecent': 'Recent',
      'autoAll': 'All',
    });
    await expectLater(
      api.translations(const ['notARealTranslationKey']),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          400,
        ),
      ),
    );
  });

  test('recentBookmarkOperationsUseTheLocalDatabaseWithoutHttp', () async {
    database.execute(
      'INSERT INTO BookmarkPlayHistory(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'recent-account',
        'itv',
        'provider-channel',
        4,
        1700000000,
        '{"categoryTitle":"News","channelName":"Recent station","cmd":"secret-stream","logo":"logo.png","categoryId":"provider-category"}',
      ],
    );
    final recent = await api.recentBookmarks();
    expect(recent, hasLength(1));
    expect(recent.single.dbId, 'recent:1');
    expect(recent.single.channelName, 'Recent station');
    expect(recent.single.accountName, 'recent-account');
    expect(recent.single.mode, 'itv');
    expect(recent.single.isBookmarked, isFalse);

    await api.removeRecentBookmark('recent:1');
    expect(await api.recentBookmarks(), isEmpty);
    await expectLater(
      api.removeRecentBookmark('recent:1'),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );

    database.execute(
      'INSERT INTO BookmarkPlayHistory(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'recent-account',
        'itv',
        'provider-channel',
        1,
        1700000001,
        '{"channelName":"Recent station","cmd":"secret-stream"}',
      ],
    );
    await api.clearRecentBookmarks();
    expect(await api.recentBookmarks(), isEmpty);

    database.execute('INSERT INTO BookmarkCategory(name) VALUES (?)', [
      'Recent group',
    ]);
    final groupId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.execute(
      'INSERT INTO BookmarkPlayHistory(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'recent-account',
        'itv',
        'promoted-provider-channel',
        2,
        1700000002,
        '{"categoryTitle":"News","channelName":"Promoted station","cmd":"secret-stream","logo":"promoted.png","categoryId":"provider-category"}',
      ],
    );
    final historyId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    final recentId = 'recent:$historyId';
    await api.moveBookmarkToCategory(
      bookmarkDbId: recentId,
      categoryId: groupId,
    );
    final promoted = database.query(
      'SELECT id, categoryId FROM Bookmark WHERE accountName = ? AND channelId = ?',
      ['recent-account', 'promoted-provider-channel'],
    ).single;
    expect('${promoted['categoryId']}', groupId);
    expect((await api.recentBookmarks()).single.isBookmarked, isTrue);
    await api.deleteBookmark(recentId);
    expect(await api.recentBookmarks(), isEmpty);
    expect(
      database.query('SELECT id FROM Bookmark WHERE id = ?', [promoted['id']]),
      hasLength(1),
    );
  });

  test('savedBookmarkOperationsUseTheLocalDatabaseWithoutHttp', () async {
    database.execute('INSERT INTO BookmarkCategory(name) VALUES (?)', ['One']);
    final firstCategoryId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.execute('INSERT INTO BookmarkCategory(name) VALUES (?)', ['Two']);
    final secondCategoryId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, categoryId, accountAction) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'saved-account',
        'News',
        'provider-1',
        'Saved One',
        'one.png',
        'secret-1',
        firstCategoryId,
        'itv',
      ],
    );
    final firstId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, categoryId, accountAction) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'saved-account',
        'News',
        'provider-2',
        'Saved Two',
        'two.png',
        'secret-2',
        firstCategoryId,
        'itv',
      ],
    );
    final secondId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.execute(
      'INSERT INTO BookmarkOrder(bookmark_db_id, category_id, display_order) VALUES (?, ?, ?)',
      [secondId, firstCategoryId, 1],
    );

    final firstPage = await api.bookmarks(
      offset: 0,
      limit: 1,
      categoryId: firstCategoryId,
    );
    expect(firstPage.single.dbId, secondId);
    expect(firstPage.single.channelName, 'Saved Two');
    expect(firstPage.single.isBookmarked, isTrue);
    expect(firstPage.single.playable, isTrue);
    expect(await api.allBookmarks(categoryId: firstCategoryId), hasLength(2));
    await expectLater(
      api.bookmarks(offset: -1),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          400,
        ),
      ),
    );

    await api.moveBookmarkToCategory(
      bookmarkDbId: secondId,
      categoryId: secondCategoryId,
    );
    expect(
      database.query('SELECT categoryId FROM Bookmark WHERE id = ?', [
        int.parse(secondId),
      ]).single['categoryId'],
      secondCategoryId,
    );
    await expectLater(
      api.moveBookmarkToCategory(bookmarkDbId: secondId, categoryId: '999'),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );

    await api.deleteBookmark(secondId);
    expect(
      database.query('SELECT id FROM Bookmark WHERE id = ?', [
        int.parse(secondId),
      ]),
      isEmpty,
    );
    expect(
      database.query('SELECT id FROM BookmarkOrder WHERE bookmark_db_id = ?', [
        secondId,
      ]),
      isEmpty,
    );
    expect(
      database.query('SELECT id FROM Bookmark WHERE id = ?', [
        int.parse(firstId),
      ]),
      hasLength(1),
    );
    await expectLater(
      api.deleteBookmark(secondId),
      throwsA(
        isA<UiptvApiException>().having(
          (error) => error.statusCode,
          'status',
          404,
        ),
      ),
    );
  });

  test(
    'cachedLiveBookmarkCreationTranslatesLocalRowsToProviderIdentity',
    () async {
      final account = await api.createAccount({
        'accountName': 'cached-bookmark-account',
        'type': 'M3U8_URL',
        'm3u8Path': 'https://playlist.test/bookmark.m3u',
        'cacheEnabled': true,
      });
      final accountId = account['dbId'] as String;
      database.execute(
        'INSERT INTO Category(id, categoryId, accountId, accountType, title) VALUES (?, ?, ?, ?, ?)',
        [91, 'provider-category-91', accountId, 'itv', 'Live News'],
      );
      database.execute(
        'INSERT INTO Channel(id, channelId, categoryId, name, cmd, logo) VALUES (?, ?, ?, ?, ?, ?)',
        [
          101,
          'provider-channel-101',
          '91',
          'Provider Station',
          'https://stream.test/live',
          'station.png',
        ],
      );
      expect(
        database.query('SELECT cacheEnabled FROM Account WHERE id = ?', [
          int.parse(accountId),
        ]).single['cacheEnabled'],
        anyOf(1, true, '1', 'true'),
      );
      expect(
        database.query(
          'SELECT id FROM Category WHERE id = ? AND accountId = ? AND accountType = ?',
          [91, accountId, 'itv'],
        ),
        hasLength(1),
      );
      expect(
        database.query(
          'SELECT id FROM Channel WHERE id = ? AND categoryId = ?',
          [101, '91'],
        ),
        hasLength(1),
      );
      final bookmarkId = await api.addLiveBookmark(
        accountDbId: accountId,
        categoryDbId: '91',
        channelDbId: '101',
      );
      final saved = database.query('SELECT * FROM Bookmark WHERE id = ?', [
        int.parse(bookmarkId),
      ]).single;
      expect(saved['accountName'], 'cached-bookmark-account');
      expect(saved['categoryTitle'], 'Live News');
      expect(saved['categoryJson'], contains('provider-category-91'));
      expect(saved['channelId'], 'provider-channel-101');
      expect(saved['channelName'], 'Provider Station');
      expect(saved['cmd'], 'https://stream.test/live');
      expect(saved['categoryId'], isNull);
      expect(
        await api.addLiveBookmark(
          accountDbId: accountId,
          categoryDbId: '91',
          channelDbId: '101',
        ),
        bookmarkId,
      );
      await expectLater(
        api.addLiveBookmark(
          accountDbId: accountId,
          categoryDbId: '91',
          channelDbId: '999',
        ),
        throwsA(
          isA<UiptvApiException>().having(
            (error) => error.statusCode,
            'status',
            404,
          ),
        ),
      );
    },
  );
}
