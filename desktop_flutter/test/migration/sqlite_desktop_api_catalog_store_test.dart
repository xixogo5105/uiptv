import 'dart:io';

import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_catalog_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore accounts;
  late SqliteDesktopApiCatalogStore catalog;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('desktop-catalog-store-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    accounts = SqliteDesktopApiAccountStore(database: database);
    catalog = SqliteDesktopApiCatalogStore(database: database);
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('legacyCategoriesPreservesJavaCategoryFieldsAndAddsAllCategory', () {
    final accountId = accounts.create(const {
      'accountName': 'stalker',
      'type': 'STALKER_PORTAL',
    });
    database.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias, '
      'activeSub, censored) VALUES (?, ?, ?, ?, ?, ?, ?)',
      ['provider-cat-7', accountId, 'itv', 'News', 'World News', 1, 1],
    );
    database.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd, censored, status, hd) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        'provider-channel-9',
        '1',
        'World News',
        'https://tv.test/live.m3u8',
        1,
        2,
        1,
      ],
    );

    final result = catalog.legacyCategories(accountId: accountId, mode: 'ITV')!;
    expect(result, hasLength(2));
    expect(result.first['categoryId'], 'all');
    expect(result.first['dbId'], 'all');
    expect(result.first['title'], 'All');
    expect(result.first['alias'], 'All');
    expect(result.last, {
      'dbId': '1',
      'accountId': accountId,
      'accountType': 'itv',
      'categoryId': 'provider-cat-7',
      'title': 'News',
      'alias': 'World News',
      'extraJson': '',
      'activeSub': true,
      'censored': 1,
    });
    final channels = catalog.legacyLiveChannels(
      accountId: accountId,
      categoryId: '1',
      mode: 'itv',
    )!;
    expect(channels, hasLength(1));
    expect(channels.single, containsPair('dbId', '1'));
    expect(channels.single, containsPair('channelId', 'provider-channel-9'));
    expect(channels.single, containsPair('categoryId', '1'));
    expect(channels.single, containsPair('cmd', 'https://tv.test/live.m3u8'));
    expect(channels.single, containsPair('watched', false));
  });

  test('legacyCategoriesReturnsNullWhenProviderFetchIsRequired', () {
    final accountId = accounts.create(const {
      'accountName': 'uncached',
      'type': 'XTREME_API',
      'cacheEnabled': false,
    });

    expect(catalog.legacyCategories(accountId: accountId, mode: 'itv'), isNull);
    expect(
      catalog.legacyLiveChannels(
        accountId: accountId,
        categoryId: 'all',
        mode: 'itv',
      ),
      isNull,
    );
  });
}
