import 'dart:io';

import 'package:desktop_flutter/backend/bookmark_resolver.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_bookmark_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late String accountId;

  setUp(() {
    directory = Directory.systemTemp.createTempSync(
      'bookmark-resolver-sqlite-',
    );
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    accountId = SqliteDesktopApiAccountStore(database: database).create(const {
      'accountName': 'bookmark-resolver-account',
      'type': 'XTREME_API',
    });
    database.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias, '
      'activeSub, censored) VALUES (?, ?, ?, ?, ?, 0, 0)',
      ['provider-category', accountId, 'itv', 'News', 'News'],
    );
    database.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd, logo, drmType, '
      'drmLicenseUrl, clearKeysJson, inputstreamaddon, manifestType, censored, '
      'status, hd) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0)',
      [
        'provider-channel',
        '1',
        'News',
        'https://stream.test/news',
        'https://image.test/news.png',
        'widevine',
        'https://license.test/key',
        '{"kid":"key"}',
        'inputstream.adaptive',
        'dash',
      ],
    );
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test(
    'resolves missing saved render fields from the account channel cache',
    () {
      final row = _insertBookmark(database);
      final resolved = SqliteBookmarkResolutionService(database: database)
          .resolveRows([row])
          .single;

      expect(resolved['logo'], 'https://image.test/news.png');
      expect(resolved['drmType'], 'widevine');
      expect(resolved['drmLicenseUrl'], 'https://license.test/key');
      expect(resolved['clearKeysJson'], '{"kid":"key"}');
      expect(resolved['inputstreamaddon'], 'inputstream.adaptive');
      expect(resolved['manifestType'], 'dash');
    },
  );

  test(
    'does not use the channel cache when the saved policy forbids fallback',
    () {
      final row = _insertBookmark(
        database,
        categoryJson: '{"catalogCacheEnabledAtSave":false}',
      );
      final resolved = SqliteBookmarkResolutionService(database: database)
          .resolveRows([row])
          .single;

      expect(resolved['logo'], '');
      expect(resolved['drmType'], '');
    },
  );

  test(
    'saved bookmark API page returns Java-enriched logo and playable DTO',
    () {
      _insertBookmark(database);
      final page = SqliteDesktopBookmarkStore(database: database)
          .page(offset: 0, limit: 1);

      expect(page.single['logo'], 'https://image.test/news.png');
      expect(page.single['playable'], isTrue);
      expect(page.single['mode'], 'itv');
    },
  );
}

Map<String, Object?> _insertBookmark(
  SqliteDatabase database, {
  String categoryJson = '{"catalogCacheEnabledAtSave":true}',
}) {
  database.execute(
    'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, '
    'logo, cmd, serverPortalUrl, accountAction, drmType, drmLicenseUrl, '
    'clearKeysJson, inputstreamaddon, manifestType, categoryJson, channelJson) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      'bookmark-resolver-account',
      'News',
      'provider-channel',
      'News',
      '',
      'https://stream.test/news',
      'https://provider.test',
      'itv',
      '',
      '',
      '',
      '',
      '',
      categoryJson,
      '{}',
    ],
  );
  return database
      .query(
        'SELECT id, accountName, categoryTitle, channelId, channelName, logo, '
        'cmd, serverPortalUrl, categoryId, accountAction, drmType, drmLicenseUrl, '
        'clearKeysJson, inputstreamaddon, manifestType, categoryJson, channelJson, '
        'vodJson, seriesJson FROM Bookmark ORDER BY id DESC LIMIT 1',
      )
      .single;
}
