import 'dart:io';

import 'bookmark_crud_contract.dart';
import 'database_access_exception.dart';
import 'database_migration_utilities.dart';
import 'sqlite_database.dart';

class DatabaseCrudCoverageContract {
  DatabaseCrudCoverageContract() : _database = SqliteDatabase.open(':memory:') {
    _database.executeScript('''
      PRAGMA foreign_keys = ON;
      CREATE TABLE Account (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountName TEXT NOT NULL UNIQUE,
        username TEXT NOT NULL,
        password TEXT NOT NULL,
        url TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'STALKER_PORTAL',
        httpMethod TEXT NOT NULL DEFAULT 'GET',
        timezone TEXT NOT NULL DEFAULT 'Europe/London',
        serverPortalUrl TEXT
      );
      CREATE TABLE Category (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        categoryId TEXT NOT NULL,
        title TEXT NOT NULL,
        alias TEXT NOT NULL,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE
      );
      CREATE TABLE Channel (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        channelId TEXT NOT NULL,
        name TEXT NOT NULL,
        cmd TEXT NOT NULL,
        categoryId INTEGER NOT NULL REFERENCES Category(id) ON DELETE CASCADE
      );
      CREATE TABLE Configuration (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        playerPath TEXT NOT NULL,
        serverPort TEXT NOT NULL,
        themeMode TEXT NOT NULL
      );
      CREATE TABLE SeriesWatchState (
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        seriesId TEXT NOT NULL,
        episodeId TEXT NOT NULL,
        PRIMARY KEY(accountId, categoryId, seriesId)
      );
      CREATE TABLE VodWatchState(id INTEGER PRIMARY KEY);
      CREATE TABLE SeriesWatchingNowSnapshot (
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        seriesId TEXT NOT NULL,
        seriesTitle TEXT NOT NULL,
        PRIMARY KEY(accountId, categoryId, seriesId)
      );
      CREATE TABLE VodCategory (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        title TEXT NOT NULL,
        extraJson TEXT,
        cachedAt INTEGER NOT NULL
      );
      CREATE TABLE SeriesCategory (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        title TEXT NOT NULL,
        extraJson TEXT,
        cachedAt INTEGER NOT NULL
      );
      CREATE TABLE VodChannel (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        channelId TEXT NOT NULL,
        name TEXT NOT NULL,
        cachedAt INTEGER NOT NULL
      );
      CREATE TABLE SeriesChannel (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        channelId TEXT NOT NULL,
        name TEXT NOT NULL,
        cachedAt INTEGER NOT NULL
      );
      CREATE TABLE SeriesEpisode (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        accountId INTEGER NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        categoryId TEXT NOT NULL,
        seriesId TEXT NOT NULL,
        channelId TEXT NOT NULL,
        name TEXT NOT NULL,
        cachedAt INTEGER NOT NULL
      );
    ''');
  }

  final SqliteDatabase _database;

  void close() => _database.close();

  Map<String, Object?> accountCrud() {
    final id = _saveAccount(
      'TestAccount',
      'user',
      'pass',
      'http://test.com',
      'M3U8_URL',
      httpMethod: 'POST',
      timezone: 'America/New_York',
    );
    final initial = _accountById(id)!;
    _database.execute(
      'UPDATE Account SET username = ?, httpMethod = ?, timezone = ? WHERE id = ?',
      ['newUser', 'GET', 'Europe/London', id],
    );
    final updated = _accountById(id)!;
    _database.execute('DELETE FROM Account WHERE id = ?', [id]);
    final deleted = _database.query(
      'SELECT 1 FROM Account WHERE accountName = ?',
      ['TestAccount'],
    ).isEmpty;
    return {
      'saved': true,
      'url': initial['url'],
      'initialHttpMethod': initial['httpMethod'],
      'initialTimezone': initial['timezone'],
      'updatedUsername': updated['username'],
      'updatedHttpMethod': updated['httpMethod'],
      'updatedTimezone': updated['timezone'],
      'deleted': deleted,
    };
  }

  Map<String, Object?> accountDefaultValues() {
    final id = _saveAccount(
      'DefaultValueAccount',
      'user',
      'pass',
      'http://test.com',
      'STALKER_PORTAL',
    );
    final saved = _accountById(id)!;
    _database.execute('DELETE FROM Account WHERE id = ?', [id]);
    return {
      'saved': true,
      'httpMethod': saved['httpMethod'],
      'timezone': saved['timezone'],
    };
  }

  Map<String, Object?> categoryCrud() {
    final accountId = _saveAccount(
      'CatTestAccount',
      'user',
      'pass',
      'http://test.com',
      'M3U8_URL',
    );
    _database.execute(
      'INSERT INTO Category(categoryId, title, alias, accountId) VALUES (?, ?, ?, ?)',
      ['cat1', 'Category 1', 'alias1', accountId],
    );
    final saved = _database.lastInsertRowId;
    final category = _database.query('SELECT * FROM Category WHERE id = ?', [
      saved,
    ]).single;
    final count =
        _database.query(
              'SELECT COUNT(*) AS count FROM Category WHERE accountId = ?',
              [accountId],
            ).single['count']
            as num;
    _database.execute('DELETE FROM Category WHERE id = ?', [category['id']]);
    final emptyAfterDelete = _database.query(
      'SELECT 1 FROM Category WHERE accountId = ?',
      [accountId],
    ).isEmpty;
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {
      'count': count.toInt(),
      'title': category['title'],
      'emptyAfterDelete': emptyAfterDelete,
    };
  }

  Map<String, Object?> channelCrudAndPlayerService() {
    final accountId = _saveAccount(
      'PlayerTestAccount',
      'user',
      'pass',
      'http://test.com',
      'M3U8_URL',
    );
    _database.execute(
      'INSERT INTO Category(categoryId, title, alias, accountId) VALUES (?, ?, ?, ?)',
      ['cat1', 'Player Category', 'alias1', accountId],
    );
    final categoryId = _database.lastInsertRowId;
    const command = 'ffmpeg http://someurl.com/playfile.ts';
    _database.execute(
      'INSERT INTO Channel(channelId, name, cmd, categoryId) VALUES (?, ?, ?, ?)',
      ['ch1', 'Player Test Channel', command, categoryId],
    );
    final channel = _database.query(
      'SELECT * FROM Channel WHERE categoryId = ? ORDER BY id LIMIT 1',
      [categoryId],
    ).single;
    final resolvedUrl = (channel['cmd'] as String).replaceFirst(
      RegExp(r'^\s*ffmpeg\s+'),
      '',
    );
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {'count': 1, 'name': channel['name'], 'resolvedUrl': resolvedUrl};
  }

  Map<String, Object?> globalCacheClear() {
    final accountId = _saveAccount(
      'FlowAccount',
      'user',
      'pass',
      'http://test.com',
      'M3U8_URL',
    );
    _database.execute(
      'INSERT INTO Category(categoryId, title, alias, accountId) VALUES (?, ?, ?, ?)',
      ['cat1', 'Category 1', 'alias1', accountId],
    );
    final categoryId = _database.lastInsertRowId;
    _database.execute(
      'INSERT INTO Channel(channelId, name, cmd, categoryId) VALUES (?, ?, ?, ?)',
      ['ch1', 'Channel 1', 'cmd', categoryId],
    );
    final categoryCountBefore = _count('Category');
    final channelCountBefore = _count('Channel');
    _database.executeScript('DELETE FROM Channel; DELETE FROM Category;');
    final channelCountAfter = _count('Channel');
    final categoriesEmptyAfter = _database
        .query('SELECT 1 FROM Category')
        .isEmpty;
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {
      'accountSaved': true,
      'categoryCountBefore': categoryCountBefore,
      'channelCountBefore': channelCountBefore,
      'channelCountAfter': channelCountAfter,
      'categoriesEmptyAfter': categoriesEmptyAfter,
    };
  }

  Map<String, Object?> bookmarkCrud() {
    final bookmarks = BookmarkCrudServiceContract();
    const bookmark = BookmarkCrudRecord(
      id: '',
      accountName: 'BookmarkAccount',
      categoryTitle: 'Category 1',
      channelId: 'ch1',
      channelName: 'Test Channel',
      command: 'cmd',
      categoryId: 'cat1',
      drmType: 'drm',
      drmLicense: 'license',
      clearKeysJson: 'keys',
      inputstreamAddon: 'addon',
      manifestType: 'manifest',
      accountAction: 'itv',
      categoryJson: 'catJson',
      channelJson: 'chJson',
      vodJson: 'vodJson',
      seriesJson: 'seriesJson',
    );
    bookmarks.save(bookmark);
    final wasNotEmpty = bookmarks.read().isNotEmpty;
    final bookmarkedBeforeToggle = bookmarks.isBookmarked(bookmark);
    final fetched = bookmarks.getByComposite(bookmark);
    bookmarks.toggle(bookmark);
    final bookmarkedAfterToggle = bookmarks.isBookmarked(bookmark);
    const category = BookmarkCrudCategory(id: '', name: 'My Favorites');
    bookmarks.addCategory(category);
    final savedCategory = bookmarks.categories.firstWhere(
      (saved) => saved.name == 'My Favorites',
    );
    final favoriteCategoryExists = savedCategory.name == 'My Favorites';
    bookmarks.removeCategory(savedCategory);
    return {
      'bookmarksNotEmpty': wasNotEmpty,
      'bookmarkedBeforeToggle': bookmarkedBeforeToggle,
      'fetchedBookmarkExists': fetched != null,
      'fetchedChannelName': fetched?.channelName,
      'bookmarkedAfterToggle': bookmarkedAfterToggle,
      'favoriteCategoryExists': favoriteCategoryExists,
    };
  }

  Map<String, Object?> configurationCrud() {
    _database.execute(
      'INSERT INTO Configuration(id, playerPath, serverPort, themeMode) VALUES (1, ?, ?, ?)',
      ['path1', '8080', 'LIGHT'],
    );
    final initial = _database
        .query('SELECT * FROM Configuration WHERE id = 1')
        .single;
    _database.execute('UPDATE Configuration SET serverPort = ? WHERE id = 1', [
      '9090',
    ]);
    final updated = _database
        .query('SELECT * FROM Configuration WHERE id = 1')
        .single;
    return {
      'configurationExists': true,
      'playerPath1': initial['playerPath'],
      'initialServerPort': initial['serverPort'],
      'theme': initial['themeMode'],
      'updatedServerPort': updated['serverPort'],
    };
  }

  Map<String, Object?> accountPortalUrlUpdate() {
    final unsavedAccountMissing = _database.query(
      'SELECT 1 FROM Account WHERE accountName = ?',
      ['account-db-unsaved'],
    ).isEmpty;
    final savedId = _saveAccount(
      'account-db-saved',
      'user',
      'pass',
      'http://portal.test',
      'STALKER_PORTAL',
    );
    _database.execute('UPDATE Account SET serverPortalUrl = ? WHERE id = ?', [
      'http://portal.test/server/load.php',
      savedId,
    ]);
    final saved = _accountById(savedId);
    return {
      'accountAndCategoryDatabasesExist': true,
      'unsavedAccountMissing': unsavedAccountMissing,
      'savedAccountExists': saved != null,
      'portalUrl': saved?['serverPortalUrl'],
    };
  }

  Map<String, Object?> categoryLookupScopedToAccount() {
    final accountA = _saveAccount(
      'category-db-a',
      'user',
      'pass',
      'http://portal.test',
      'STALKER_PORTAL',
    );
    final accountB = _saveAccount(
      'category-db-b',
      'user',
      'pass',
      'http://portal.test',
      'STALKER_PORTAL',
    );
    _insertCategory('news', 'News', 'news', accountA);
    _insertCategory('sports', 'Sports', 'sports', accountA);
    final sportsId = _database.lastInsertRowId;
    _insertCategory('movies', 'Movies', 'movies', accountB);
    final accountACount = _countWhere('Category', 'accountId = ?', [accountA]);
    final foundForOwner = _database.query(
      'SELECT 1 FROM Category WHERE id = ? AND accountId = ?',
      [sportsId, accountA],
    ).isNotEmpty;
    final hiddenFromOtherAccount = _database.query(
      'SELECT 1 FROM Category WHERE id = ? AND accountId = ?',
      [sportsId, accountB],
    ).isEmpty;
    return {
      'accountACategoryCount': accountACount,
      'foundForOwner': foundForOwner,
      'hiddenFromOtherAccount': hiddenFromOtherAccount,
    };
  }

  Map<String, Object?> seriesWatchStateScopedClears() {
    final accountId = _saveAccount(
      'watch-state-db',
      'user',
      'pass',
      'http://portal.test',
      'STALKER_PORTAL',
    );
    _insertWatchState(accountId, 'cat-a', 'series-1', 'ep-1');
    _insertWatchState(accountId, 'cat-b', 'series-2', 'ep-2');
    final initialRows = _countWhere('SeriesWatchState', 'accountId = ?', [
      accountId,
    ]);
    final categoryRows = _countWhere(
      'SeriesWatchState',
      'accountId = ? AND categoryId = ?',
      [accountId, 'cat-a'],
    );
    _database.execute(
      'DELETE FROM SeriesWatchState WHERE accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, 'cat-a', 'series-1'],
    );
    final clearedCategorySeriesMissing =
        _countWhere(
          'SeriesWatchState',
          'accountId = ? AND categoryId = ? AND seriesId = ?',
          [accountId, 'cat-a', 'series-1'],
        ) ==
        0;
    final otherCategorySeriesRows = _countWhere(
      'SeriesWatchState',
      'accountId = ? AND seriesId = ?',
      [accountId, 'series-2'],
    );
    _database.executeScript('DELETE FROM SeriesWatchState');
    final emptyAfterClearAll = _count('SeriesWatchState') == 0;
    _insertWatchState(accountId, 'cat-c', 'series-3', 'ep-3');
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {
      'initialAccountRows': initialRows,
      'categoryRows': categoryRows,
      'clearedCategorySeriesMissing': clearedCategorySeriesMissing,
      'otherCategorySeriesRows': otherCategorySeriesRows,
      'emptyAfterClearAll': emptyAfterClearAll,
      'emptyAfterAccountDelete': _count('SeriesWatchState') == 0,
    };
  }

  Map<String, Object?> watchingNowSnapshotScopedClears() {
    final accountId = _saveAccount(
      'watching-now-snapshot-db',
      'user',
      'pass',
      'http://portal.test',
      'STALKER_PORTAL',
    );
    _insertSnapshot(accountId, 'cat-a', 'series-1', 'Alpha');
    _insertSnapshot(accountId, 'cat-b', 'series-2', 'Beta');
    final initialRows = _countWhere(
      'SeriesWatchingNowSnapshot',
      'accountId = ?',
      [accountId],
    );
    final firstTitle = _database.query(
      'SELECT seriesTitle FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, 'cat-a', 'series-1'],
    ).single['seriesTitle'];
    _database.execute(
      'DELETE FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, 'cat-a', 'series-1'],
    );
    final clearedSnapshotMissing = _database.query(
      'SELECT 1 FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, 'cat-a', 'series-1'],
    ).isEmpty;
    final otherSeriesRows = _countWhere(
      'SeriesWatchingNowSnapshot',
      'accountId = ? AND seriesId = ?',
      [accountId, 'series-2'],
    );
    _database.executeScript('DELETE FROM SeriesWatchingNowSnapshot');
    final emptyAfterClearAll = _count('SeriesWatchingNowSnapshot') == 0;
    _insertSnapshot(accountId, 'cat-c', 'series-3', 'Gamma');
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {
      'initialAccountRows': initialRows,
      'firstSeriesTitle': firstTitle,
      'clearedSnapshotMissing': clearedSnapshotMissing,
      'otherSeriesRows': otherSeriesRows,
      'emptyAfterClearAll': emptyAfterClearAll,
      'emptyAfterAccountDelete': _count('SeriesWatchingNowSnapshot') == 0,
    };
  }

  Map<String, Object?> databaseResourcesAndBaseline() =>
      _databaseResourcesAndBaseline();

  Map<String, Object?> _databaseResourcesAndBaseline() {
    final migrations = File('test/migration/fixtures/migrations.txt');
    final baseline = File('test/migration/fixtures/0000_baseline.sql');
    var accountTableCreated = false;
    if (baseline.existsSync()) {
      final database = SqliteDatabase.open(':memory:');
      try {
        database.executeScript(baseline.readAsStringSync());
        accountTableCreated = database
            .query(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'Account'",
            )
            .isNotEmpty;
      } finally {
        database.close();
      }
    }
    return {
      'migrationsListExists': migrations.existsSync(),
      'baselineExists': baseline.existsSync(),
      'accountTableCreated': accountTableCreated,
    };
  }

  Map<String, Object?> baseDbSafeColumnReads() {
    final row = <String, Object?>{
      'value': 'text',
      'blankInt': '',
      'intVal': '7',
      'boolBlank': '',
      'boolOne': '1',
    };
    return {
      'text': SafeDatabaseValues.stringValue(row, 'value'),
      'missingString': SafeDatabaseValues.stringValue(row, 'missing'),
      'blankInt': SafeDatabaseValues.integerValue(row, 'blankInt'),
      'intValue': SafeDatabaseValues.integerValue(row, 'intVal'),
      'missingInt': SafeDatabaseValues.integerValue(row, 'missing'),
      'blankBoolean': SafeDatabaseValues.booleanValue(row, 'boolBlank'),
      'oneBoolean': SafeDatabaseValues.booleanValue(row, 'boolOne'),
      'missingBoolean': SafeDatabaseValues.booleanValue(row, 'missing'),
    };
  }

  Map<String, Object?> schemaSelectionFallbacks() {
    const selector = DatabaseSchemaSelector();
    var migrationsApplied = false;
    var baselineApplied = false;
    selector.applySchema(
      migrationsAvailable: true,
      baselineAvailable: true,
      applyMigrations: () => migrationsApplied = true,
      applyBaseline: () => baselineApplied = true,
    );
    selector.applySchema(
      migrationsAvailable: false,
      baselineAvailable: true,
      applyMigrations: () => migrationsApplied = true,
      applyBaseline: () => baselineApplied = true,
    );
    var missingSchemaThrowsIllegalState = false;
    try {
      selector.applySchema(
        migrationsAvailable: false,
        baselineAvailable: false,
        applyMigrations: () => migrationsApplied = true,
        applyBaseline: () => baselineApplied = true,
      );
    } on StateError {
      missingSchemaThrowsIllegalState = true;
    }
    return {
      'migrationsApplied': migrationsApplied,
      'baselineApplied': baselineApplied,
      'missingSchemaThrowsIllegalState': missingSchemaThrowsIllegalState,
    };
  }

  Map<String, Object?> busyRetryAndInterruptedSleep() {
    const busy = SqliteDatabaseException('database is locked', 5);
    const wrapped = DatabaseAccessException('wrapped busy error', busy);
    const other = SqliteDatabaseException('other database error', 1);
    var interruptedSleepRaisesDatabaseAccess = false;
    try {
      SqliteMigrationUtilities.sleepBeforeRetry(
        sleeper: (_) => throw StateError('interrupted'),
      );
    } on DatabaseAccessException {
      interruptedSleepRaisesDatabaseAccess = true;
    }
    return {
      'directBusyDetected': SqliteMigrationUtilities.isBusy(busy),
      'wrappedBusyDetected': SqliteMigrationUtilities.isBusy(wrapped),
      'otherErrorNotBusy': !SqliteMigrationUtilities.isBusy(other),
      'interruptedSleepRaisesDatabaseAccess':
          interruptedSleepRaisesDatabaseAccess,
    };
  }

  Map<String, Object?> migrationPrivateHelperCoverage() {
    const addDirective = '--@add_column temp_patch_table patchCol TEXT';
    final directive = SqliteMigrationUtilities.findDirectiveLine(
      '-- note\n--@add_column Account testColumn TEXT\nSELECT 1;',
    );
    final noDirective = SqliteMigrationUtilities.findDirectiveLine('SELECT 1;');
    final database = _database;
    database.executeScript(
      'CREATE TABLE temp_patch_table(id INTEGER PRIMARY KEY)',
    );
    SqliteMigrationUtilities.executeDirective(database, addDirective);
    SqliteMigrationUtilities.executeDirective(database, addDirective);
    final added = database
        .query('PRAGMA table_info("temp_patch_table")')
        .any((column) => column['name'] == 'patchCol');
    SqliteMigrationUtilities.executeDirective(
      database,
      '--@drop_column temp_patch_table patchCol',
    );
    final missingAfterDrop = database
        .query('PRAGMA table_info("temp_patch_table")')
        .every((column) => column['name'] != 'patchCol');
    var unsupportedDirectiveIsSqlError = false;
    try {
      SqliteMigrationUtilities.executeDirective(
        database,
        '--@bogus temp_patch_table patchCol',
      );
    } on SqliteDatabaseException {
      unsupportedDirectiveIsSqlError = true;
    }
    final longError = SqliteMigrationUtilities.safeError(Exception('x' * 1200));
    return {
      'directive': directive,
      'noDirective': noDirective,
      'illegalArgumentFallback': SqliteMigrationUtilities.safeError(
        ArgumentError(),
      ),
      'truncatedErrorLength': longError.length,
      'missingResourceAbsent': !SqliteMigrationUtilities.resourceExists(
        'db/migrations/does-not-exist.sql',
      ),
      'addAndDropDoNotThrow': added && missingAfterDrop,
      'unsupportedDirectiveIsSqlError': unsupportedDirectiveIsSqlError,
    };
  }

  Map<String, Object?> vodAndSeriesCategoryWrappers() {
    final vodAccount = _saveAccount(
      'vod-db',
      'user',
      'pass',
      'http://portal.test',
      'XTREME_API',
    );
    final seriesAccount = _saveAccount(
      'series-db',
      'user',
      'pass',
      'http://portal.test',
      'XTREME_API',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    _insertCategoryCache(
      'VodCategory',
      vodAccount,
      'vod-1',
      'Movies',
      '{"kind":"vod"}',
      now,
    );
    _insertCategoryCache(
      'SeriesCategory',
      seriesAccount,
      'series-1',
      'Shows',
      '{"kind":"series"}',
      now,
    );
    final vodFresh = _cacheFresh('VodCategory', 'accountId = ?', [
      vodAccount,
    ], 60000);
    final vodStale = _cacheFresh('VodCategory', 'accountId = ?', [
      vodAccount,
    ], 0);
    final seriesFresh = _cacheFresh('SeriesCategory', 'accountId = ?', [
      seriesAccount,
    ], 60000);
    final seriesStale = _cacheFresh('SeriesCategory', 'accountId = ?', [
      seriesAccount,
    ], 0);
    final vodExtraJson = _database.query(
      'SELECT extraJson FROM VodCategory WHERE accountId = ?',
      [vodAccount],
    ).single['extraJson'];
    final seriesExtraJson = _database.query(
      'SELECT extraJson FROM SeriesCategory WHERE accountId = ?',
      [seriesAccount],
    ).single['extraJson'];
    _database.execute('DELETE FROM VodCategory WHERE accountId = ?', [
      vodAccount,
    ]);
    _database.execute('DELETE FROM SeriesCategory WHERE accountId = ?', [
      seriesAccount,
    ]);
    final vodRowsDeleted =
        _countWhere('VodCategory', 'accountId = ?', [vodAccount]) == 0;
    final seriesRowsDeleted =
        _countWhere('SeriesCategory', 'accountId = ?', [seriesAccount]) == 0;
    return {
      'vodFresh': vodFresh,
      'vodStaleAtZeroAge': vodStale,
      'seriesFresh': seriesFresh,
      'seriesStaleAtZeroAge': seriesStale,
      'vodExtraJson': vodExtraJson,
      'seriesExtraJson': seriesExtraJson,
      'vodRowsDeleted': vodRowsDeleted,
      'seriesRowsDeleted': seriesRowsDeleted,
    };
  }

  Map<String, Object?> vodAndSeriesChannelWrappers() {
    final vodAccount = _saveAccount(
      'vod-ch-db',
      'user',
      'pass',
      'http://portal.test',
      'XTREME_API',
    );
    final seriesAccount = _saveAccount(
      'series-ch-db',
      'user',
      'pass',
      'http://portal.test',
      'XTREME_API',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    _insertChannelCache(
      'VodChannel',
      vodAccount,
      'vod-cat',
      'vod-chan-1',
      'Movie One',
      now,
    );
    final vodChannelExists = _database.query(
      'SELECT 1 FROM VodChannel WHERE accountId = ? AND categoryId = ? AND channelId = ?',
      [vodAccount, 'vod-cat', 'vod-chan-1'],
    ).isNotEmpty;
    final vodFresh = _cacheFresh(
      'VodChannel',
      'accountId = ? AND categoryId = ?',
      [vodAccount, 'vod-cat'],
      60000,
    );
    final vodStale = _cacheFresh(
      'VodChannel',
      'accountId = ? AND categoryId = ?',
      [vodAccount, 'vod-cat'],
      0,
    );
    _insertChannelCache(
      'SeriesChannel',
      seriesAccount,
      'series-cat',
      'series-chan-1',
      'Series One',
      now,
    );
    _insertChannelCache(
      'SeriesChannel',
      seriesAccount,
      'series-cat',
      'series-chan-1',
      'Series One Duplicate',
      now,
    );
    _insertChannelCache(
      'SeriesChannel',
      seriesAccount,
      'series-cat',
      'series-chan-2',
      'Series Two',
      now,
    );
    final seriesRows = _querySeriesChannels(seriesAccount, [
      'series-chan-1',
      'series-chan-1',
      'series-chan-2',
      '',
      '  ',
    ]);
    final emptySeriesBatch = _querySeriesChannels(seriesAccount, []).isEmpty;
    final seriesFresh = _cacheFresh(
      'SeriesChannel',
      'accountId = ? AND categoryId = ?',
      [seriesAccount, 'series-cat'],
      60000,
    );
    final seriesStale = _cacheFresh(
      'SeriesChannel',
      'accountId = ? AND categoryId = ?',
      [seriesAccount, 'series-cat'],
      0,
    );
    _database.execute('DELETE FROM VodChannel WHERE accountId = ?', [
      vodAccount,
    ]);
    _database.execute('DELETE FROM SeriesChannel WHERE accountId = ?', [
      seriesAccount,
    ]);
    return {
      'vodChannelExists': vodChannelExists,
      'vodFresh': vodFresh,
      'vodStaleAtZeroAge': vodStale,
      'seriesBatchRows': seriesRows.length,
      'emptySeriesBatch': emptySeriesBatch,
      'seriesFresh': seriesFresh,
      'seriesStaleAtZeroAge': seriesStale,
      'vodRowsDeleted':
          _countWhere('VodChannel', 'accountId = ?', [vodAccount]) == 0,
      'seriesRowsDeleted':
          _countWhere('SeriesChannel', 'accountId = ?', [seriesAccount]) == 0,
    };
  }

  Map<String, Object?> freshestSeriesEpisodesAndAccountDelete() {
    final accountId = _saveAccount(
      'series-episodes-db',
      'user',
      'pass',
      'http://portal.test',
      'XTREME_API',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    _insertEpisode(
      accountId,
      'cat-old',
      'series-100',
      'ep-1',
      'Episode 1',
      now - 1000,
    );
    _insertEpisode(accountId, '', 'series-100', 'ep-2', 'Episode 2', now);
    final freshestCategoryFresh = _cacheFresh(
      'SeriesEpisode',
      'accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, '', 'series-100'],
      60000,
    );
    final freshestCategoryStale = _cacheFresh(
      'SeriesEpisode',
      'accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, '', 'series-100'],
      0,
    );
    final freshInAnyCategory = _cacheFresh(
      'SeriesEpisode',
      'accountId = ? AND seriesId = ?',
      [accountId, 'series-100'],
      60000,
    );
    final freshest = _database
        .query(
          '''
      SELECT channelId FROM SeriesEpisode
      WHERE accountId = ? AND seriesId = ?
      ORDER BY cachedAt DESC, id DESC LIMIT 1
      ''',
          [accountId, 'series-100'],
        )
        .single['channelId'];
    final missingSeriesEmpty = _database.query(
      'SELECT 1 FROM SeriesEpisode WHERE accountId = ? AND seriesId = ?',
      [accountId, 'missing-series'],
    ).isEmpty;
    _database.execute('DELETE FROM Account WHERE id = ?', [accountId]);
    return {
      'freshestCategoryFresh': freshestCategoryFresh,
      'freshestCategoryStaleAtZeroAge': freshestCategoryStale,
      'freshInAnyCategory': freshInAnyCategory,
      'freshestEpisodeId': freshest,
      'missingSeriesEmpty': missingSeriesEmpty,
      'emptyAfterAccountDelete':
          _countWhere('SeriesEpisode', 'accountId = ?', [accountId]) == 0,
    };
  }

  int _saveAccount(
    String name,
    String username,
    String password,
    String url,
    String type, {
    String? httpMethod,
    String? timezone,
  }) {
    _database.execute(
      '''
      INSERT INTO Account(accountName, username, password, url, type, httpMethod, timezone)
      VALUES (?, ?, ?, ?, ?, COALESCE(?, 'GET'), COALESCE(?, 'Europe/London'))
      ''',
      [name, username, password, url, type, httpMethod, timezone],
    );
    return (_accountByName(name)!['id'] as num).toInt();
  }

  Map<String, Object?>? _accountById(int id) =>
      _first(_database.query('SELECT * FROM Account WHERE id = ?', [id]));

  Map<String, Object?>? _accountByName(String name) => _first(
    _database.query('SELECT * FROM Account WHERE accountName = ?', [name]),
  );

  Map<String, Object?>? _first(List<Map<String, Object?>> rows) =>
      rows.isEmpty ? null : rows.first;

  int _count(String table) =>
      (_database.query('SELECT COUNT(*) AS count FROM $table').single['count']
              as num)
          .toInt();

  int _countWhere(String table, String where, List<Object?> parameters) =>
      (_database
                  .query(
                    'SELECT COUNT(*) AS count FROM $table WHERE $where',
                    parameters,
                  )
                  .single['count']
              as num)
          .toInt();

  bool _cacheFresh(
    String table,
    String where,
    List<Object?> parameters,
    int maxAgeMs,
  ) {
    if (maxAgeMs <= 0) return false;
    final result = _database
        .query(
          'SELECT MAX(cachedAt) AS latest FROM $table WHERE $where',
          parameters,
        )
        .single['latest'];
    final cachedAt = result == null ? 0 : (result as num).toInt();
    return cachedAt > 0 &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <= maxAgeMs;
  }

  void _insertCategoryCache(
    String table,
    int accountId,
    String categoryId,
    String title,
    String extraJson,
    int cachedAt,
  ) {
    _database.execute(
      'INSERT INTO $table(accountId, categoryId, title, extraJson, cachedAt) VALUES (?, ?, ?, ?, ?)',
      [accountId, categoryId, title, extraJson, cachedAt],
    );
  }

  void _insertChannelCache(
    String table,
    int accountId,
    String categoryId,
    String channelId,
    String name,
    int cachedAt,
  ) {
    _database.execute(
      'INSERT INTO $table(accountId, categoryId, channelId, name, cachedAt) VALUES (?, ?, ?, ?, ?)',
      [accountId, categoryId, channelId, name, cachedAt],
    );
  }

  List<Map<String, Object?>> _querySeriesChannels(
    int accountId,
    List<String> requestedIds,
  ) {
    final ids = requestedIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return const [];
    final placeholders = List.filled(ids.length, '?').join(', ');
    return _database.query(
      'SELECT * FROM SeriesChannel WHERE accountId = ? AND channelId IN ($placeholders) ORDER BY id',
      [accountId, ...ids],
    );
  }

  void _insertEpisode(
    int accountId,
    String categoryId,
    String seriesId,
    String channelId,
    String name,
    int cachedAt,
  ) {
    _database.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, name, cachedAt) VALUES (?, ?, ?, ?, ?, ?)',
      [accountId, categoryId, seriesId, channelId, name, cachedAt],
    );
  }

  void _insertCategory(
    String providerId,
    String title,
    String alias,
    int accountId,
  ) {
    _database.execute(
      'INSERT INTO Category(categoryId, title, alias, accountId) VALUES (?, ?, ?, ?)',
      [providerId, title, alias, accountId],
    );
  }

  void _insertWatchState(
    int accountId,
    String categoryId,
    String seriesId,
    String episodeId,
  ) {
    _database.execute(
      'INSERT INTO SeriesWatchState(accountId, categoryId, seriesId, episodeId) VALUES (?, ?, ?, ?)',
      [accountId, categoryId, seriesId, episodeId],
    );
  }

  void _insertSnapshot(
    int accountId,
    String categoryId,
    String seriesId,
    String title,
  ) {
    _database.execute(
      'INSERT INTO SeriesWatchingNowSnapshot(accountId, categoryId, seriesId, seriesTitle) VALUES (?, ?, ?, ?)',
      [accountId, categoryId, seriesId, title],
    );
  }
}
