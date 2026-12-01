import 'dart:io';

import 'generated_database_schema.dart';
import 'sqlite_database.dart';

class BaselineSchemaCompatibilityContract {
  BaselineSchemaCompatibilityContract({
    this.baselinePath = 'test/migration/fixtures/0000_baseline.sql',
  });

  final String baselinePath;
  SqliteDatabase? _database;

  Map<String, List<String>> get declaredTableColumns =>
      generatedDatabaseTableColumns;

  Map<String, List<String>> get actualTableColumns {
    final database = _requireDatabase();
    final tables = database.query(
      "SELECT name FROM sqlite_master WHERE type='table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    return {
      for (final row in tables)
        row['name']! as String: [
          for (final column in database.query(
            'PRAGMA table_info(${row['name']})',
          ))
            column['name']! as String,
        ],
    };
  }

  void applyBaseline() {
    _database?.close();
    final database = SqliteDatabase.open(':memory:');
    try {
      database.executeScript(File(baselinePath).readAsStringSync());
      _database = database;
    } on Object {
      database.close();
      rethrow;
    }
  }

  BaselinePersistenceSnapshot persistRepresentativeCoreFlows() {
    final database = _requireDatabase();
    return database.transaction(() {
      database.execute(
        'INSERT INTO Configuration '
        '(playerPath1, defaultPlayerPath, serverPort, wideView, uiZoomPercent, '
        'autoRunServerOnStartup) VALUES (?, ?, ?, ?, ?, ?)',
        ['player-1', 'player-1', '8899', '1', '125', '1'],
      );
      final savedConfiguration = database
          .query(
            'SELECT playerPath1, serverPort, uiZoomPercent, wideView, '
            'autoRunServerOnStartup FROM Configuration ORDER BY id DESC LIMIT 1',
          )
          .single;

      database.execute(
        'INSERT INTO Account '
        '(accountName, username, password, url, macAddress, type, epg, '
        'm3u8Path, httpMethod, timezone) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'BaselineAccount',
          'user',
          'pass',
          'http://example.test',
          '00:11:22:33:44:55',
          'XTREME_API',
          'epg.xml',
          'playlist.m3u8',
          'POST',
          'America/New_York',
        ],
      );
      final account = database.query(
        'SELECT id, accountName, httpMethod, timezone FROM Account '
        'WHERE accountName = ?',
        ['BaselineAccount'],
      ).single;
      final accountId = account['id'].toString();

      database.execute(
        'INSERT INTO Category '
        '(categoryId, accountId, accountType, title, alias, activeSub, censored) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        ['live-cat', accountId, 'XTREME_API', 'Live Category', 'live', 1, 0],
      );
      final liveCategory = database.query(
        'SELECT id, categoryId, title FROM Category WHERE accountId = ?',
        [accountId],
      ).single;
      final liveCategoryDbId = liveCategory['id'].toString();
      database.execute(
        'INSERT INTO Channel '
        '(channelId, categoryId, name, number, cmd, cmd_1, cmd_2, cmd_3, logo, '
        'censored, status, hd, drmType, drmLicenseUrl, clearKeysJson, '
        'inputstreamaddon, manifestType) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'live-1',
          liveCategoryDbId,
          'Live One',
          '1',
          'http://stream/live.m3u8',
          'alt-1',
          'alt-2',
          'alt-3',
          'logo-live',
          0,
          1,
          1,
          'widevine',
          'http://license/live',
          '{"kid-live":"key-live"}',
          'input-live',
          'hls',
        ],
      );
      final liveChannel = database.query(
        'SELECT channelId, name, cmd, drmType FROM Channel WHERE categoryId = ?',
        [liveCategoryDbId],
      ).single;

      database.execute(
        'INSERT INTO Bookmark '
        '(accountName, categoryTitle, channelId, channelName, cmd, serverPortalUrl, '
        'categoryId, accountAction, categoryJson, channelJson, vodJson, seriesJson) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'BaselineAccount',
          'Live Category',
          'live-1',
          'Live One',
          'http://stream/live.m3u8',
          'http://example.test',
          'live-cat',
          'live',
          '{"id":"cat"}',
          '{"id":"chan"}',
          '{"id":"vod"}',
          '{"id":"series"}',
        ],
      );
      final bookmarkCount = _count(
        database,
        'SELECT COUNT(*) AS count FROM Bookmark WHERE accountName = ?',
        ['BaselineAccount'],
      );
      final liveCategoryHasBookmark =
          _count(
            database,
            'SELECT COUNT(*) AS count FROM Bookmark WHERE categoryId = ?',
            ['live-cat'],
          ) >
          0;

      database.execute('INSERT INTO BookmarkCategory(name) VALUES (?)', [
        'Pinned',
      ]);
      final pinnedBookmarkCategoryExists = database.query(
        'SELECT id FROM BookmarkCategory WHERE name = ?',
        ['Pinned'],
      ).isNotEmpty;

      database.execute(
        'INSERT INTO VodCategory '
        '(categoryId, accountId, accountType, title, alias, activeSub, censored, extraJson) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'vod-cat',
          accountId,
          'XTREME_API',
          'Vod Category',
          'vod',
          0,
          0,
          '{"kind":"vod"}',
        ],
      );
      database.execute(
        'INSERT INTO VodChannel '
        '(channelId, categoryId, accountId, name, number, cmd, logo, censored, '
        'status, hd, drmType, drmLicenseUrl, clearKeysJson, inputstreamaddon, '
        'manifestType, extraJson) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'vod-1',
          'vod-cat',
          accountId,
          'Vod One',
          '10',
          'http://stream/vod.mp4',
          'logo-vod',
          0,
          1,
          1,
          'playready',
          'http://license/vod',
          '{"kid-vod":"key-vod"}',
          'input-vod',
          'mp4',
          '{"rating":"5"}',
        ],
      );
      database.execute(
        'INSERT INTO VodWatchState '
        '(accountId, categoryId, vodId, vodName, vodCmd, vodLogo, updatedAt) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          accountId,
          'vod-cat',
          'vod-1',
          'Vod One',
          'http://stream/vod.mp4',
          'logo-vod',
          1,
        ],
      );
      final vodCategoryCount = _count(
        database,
        'SELECT COUNT(*) AS count FROM VodCategory WHERE accountId = ?',
        [accountId],
      );
      final vodChannelCount = _count(
        database,
        'SELECT COUNT(*) AS count FROM VodChannel WHERE accountId = ?',
        [accountId],
      );
      final savedVod = database.query(
        'SELECT channelId, name, extraJson FROM VodChannel WHERE channelId = ?',
        ['vod-1'],
      ).single;
      final vodWatchStateExists = database.query(
        'SELECT id FROM VodWatchState WHERE accountId = ? AND categoryId = ? AND vodId = ?',
        [accountId, 'vod-cat', 'vod-1'],
      ).isNotEmpty;

      database.execute(
        'INSERT INTO SeriesCategory '
        '(categoryId, accountId, accountType, title, alias, activeSub, censored, extraJson) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'series-cat',
          accountId,
          'XTREME_API',
          'Series Category',
          'series',
          0,
          0,
          '{"kind":"series"}',
        ],
      );
      final seriesCategory = database.query(
        'SELECT id FROM SeriesCategory WHERE accountId = ?',
        [accountId],
      ).single;
      final seriesCategoryDbId = seriesCategory['id'].toString();
      database.execute(
        'INSERT INTO SeriesChannel '
        '(channelId, categoryId, accountId, name, number, cmd, logo, censored, '
        'status, hd, extraJson) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'series-1',
          'series-cat',
          accountId,
          'Series One',
          '20',
          '',
          'logo-series',
          0,
          1,
          1,
          '{"seasons":1}',
        ],
      );
      database.execute(
        'INSERT INTO SeriesEpisode '
        '(accountId, categoryId, seriesId, channelId, name, cmd, logo, season, '
        'episodeNum, description, releaseDate, rating, duration, extraJson) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          accountId,
          'series-cat',
          'series-1',
          'episode-1',
          'Episode 1',
          'http://stream/episode-1.mp4',
          'episode-logo',
          '1',
          '1',
          'Pilot',
          '2025-01-01',
          '8.4',
          '45',
          '{"episode":1}',
        ],
      );
      database.execute(
        'INSERT INTO SeriesWatchState '
        '(accountId, mode, categoryId, seriesId, episodeId, episodeName, season, '
        'episodeNum, updatedAt, source, seriesCategorySnapshot, seriesChannelSnapshot, '
        'seriesEpisodeSnapshot) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          accountId,
          'series',
          'series-cat',
          'series-1',
          'episode-1',
          'Episode 1',
          '1',
          1,
          1,
          'MANUAL',
          '{"id":"series-cat"}',
          '{"id":"series-1"}',
          '{"id":"episode-1"}',
        ],
      );
      database.execute(
        'INSERT INTO SeriesWatchingNowSnapshot '
        '(accountId, categoryId, seriesId, categoryDbId, seriesTitle, seriesPoster, '
        'episodesJson, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          accountId,
          'series-cat',
          'series-1',
          seriesCategoryDbId,
          'Series One',
          'logo-series',
          '["episode-1"]',
          1,
        ],
      );
      final seriesCategoryCount = _count(
        database,
        'SELECT COUNT(*) AS count FROM SeriesCategory WHERE accountId = ?',
        [accountId],
      );
      final seriesChannelCount = _count(
        database,
        'SELECT COUNT(*) AS count FROM SeriesChannel WHERE accountId = ?',
        [accountId],
      );
      final episode = database.query(
        'SELECT description FROM SeriesEpisode WHERE channelId = ?',
        ['episode-1'],
      ).single;
      final watchState = database.query(
        'SELECT episodeId, source FROM SeriesWatchState WHERE accountId = ? AND seriesId = ?',
        [accountId, 'series-1'],
      ).single;
      final snapshot = database.query(
        'SELECT seriesTitle, categoryDbId FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND seriesId = ?',
        [accountId, 'series-1'],
      ).single;

      return BaselinePersistenceSnapshot(
        playerPath: savedConfiguration['playerPath1']! as String,
        serverPort: savedConfiguration['serverPort']! as String,
        uiZoomPercent: savedConfiguration['uiZoomPercent']! as String,
        wideView: savedConfiguration['wideView'] == '1',
        autoRunServerOnStartup:
            savedConfiguration['autoRunServerOnStartup'] == '1',
        accountExists: account.isNotEmpty,
        httpMethod: account['httpMethod']! as String,
        timezone: account['timezone']! as String,
        liveCategoryCount: _count(
          database,
          'SELECT COUNT(*) AS count FROM Category WHERE accountId = ?',
          [accountId],
        ),
        liveDrmType: liveChannel['drmType']! as String,
        bookmarkCount: bookmarkCount,
        liveCategoryHasBookmark: liveCategoryHasBookmark,
        pinnedBookmarkCategoryExists: pinnedBookmarkCategoryExists,
        vodCategoryCount: vodCategoryCount,
        vodChannelCount: vodChannelCount,
        vodExtraJson: savedVod['extraJson']! as String,
        vodWatchStateExists: vodWatchStateExists,
        vodId: savedVod['channelId']! as String,
        vodName: savedVod['name']! as String,
        seriesCategoryCount: seriesCategoryCount,
        seriesChannelCount: seriesChannelCount,
        episodeCount: _count(
          database,
          'SELECT COUNT(*) AS count FROM SeriesEpisode WHERE accountId = ?',
          [accountId],
        ),
        episodeDescription: episode['description']! as String,
        seriesWatchEpisodeId: watchState['episodeId']! as String,
        seriesWatchSource: watchState['source']! as String,
        snapshotSeriesTitle: snapshot['seriesTitle']! as String,
        snapshotCategoryDatabaseId: snapshot['categoryDbId']! as String,
      );
    });
  }

  void close() {
    _database?.close();
    _database = null;
  }

  SqliteDatabase _requireDatabase() =>
      _database ??
      (throw StateError('Apply the baseline before using the database'));

  static int _count(
    SqliteDatabase database,
    String sql, [
    List<Object?> parameters = const [],
  ]) => database.query(sql, parameters).single['count']! as int;
}

class BaselinePersistenceSnapshot {
  const BaselinePersistenceSnapshot({
    required this.playerPath,
    required this.serverPort,
    required this.uiZoomPercent,
    required this.wideView,
    required this.autoRunServerOnStartup,
    required this.accountExists,
    required this.httpMethod,
    required this.timezone,
    required this.liveCategoryCount,
    required this.liveDrmType,
    required this.bookmarkCount,
    required this.liveCategoryHasBookmark,
    required this.pinnedBookmarkCategoryExists,
    required this.vodCategoryCount,
    required this.vodChannelCount,
    required this.vodExtraJson,
    required this.vodWatchStateExists,
    required this.vodId,
    required this.vodName,
    required this.seriesCategoryCount,
    required this.seriesChannelCount,
    required this.episodeCount,
    required this.episodeDescription,
    required this.seriesWatchEpisodeId,
    required this.seriesWatchSource,
    required this.snapshotSeriesTitle,
    required this.snapshotCategoryDatabaseId,
  });

  final String playerPath;
  final String serverPort;
  final String uiZoomPercent;
  final bool wideView;
  final bool autoRunServerOnStartup;
  final bool accountExists;
  final String httpMethod;
  final String timezone;
  final int liveCategoryCount;
  final String liveDrmType;
  final int bookmarkCount;
  final bool liveCategoryHasBookmark;
  final bool pinnedBookmarkCategoryExists;
  final int vodCategoryCount;
  final int vodChannelCount;
  final String vodExtraJson;
  final bool vodWatchStateExists;
  final String vodId;
  final String vodName;
  final int seriesCategoryCount;
  final int seriesChannelCount;
  final int episodeCount;
  final String episodeDescription;
  final String seriesWatchEpisodeId;
  final String seriesWatchSource;
  final String snapshotSeriesTitle;
  final String snapshotCategoryDatabaseId;
}
