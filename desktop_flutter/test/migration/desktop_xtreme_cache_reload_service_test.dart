import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_xtreme_cache_reload_service.dart';
import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore accounts;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('xtreme-cache-reload-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    accounts = SqliteDesktopApiAccountStore(database: database);
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('reloads live channels and all three mode category lists', () async {
    final actions = <String>[];
    final client = MockClient((request) async {
      final action = request.url.queryParameters['action']!;
      actions.add(action);
      final data = switch (action) {
        'get_live_categories' => [
            {'category_id': '10', 'category_name': 'News'},
          ],
        'get_live_streams' => [
            {
              'stream_id': '501',
              'category_id': '10',
              'name': 'News One',
              'stream_icon': 'https://image.test/news.png',
              'container_extension': 'ts',
            },
            {
              'stream_id': '502',
              'category_id': 'missing',
              'name': 'Orphan',
              'stream_icon': '',
              'container_extension': 'm3u8',
            },
          ],
        'get_vod_categories' => [
            {'category_id': '20', 'category_name': 'Films'},
          ],
        'get_series_categories' => [
            {'category_id': '30', 'category_name': 'Shows'},
          ],
        _ => throw StateError('Unexpected Xtream action $action'),
      };
      return http.Response(jsonEncode(data), 200);
    });
    final id = accounts.create({
      'accountName': 'xtreme-reload',
      'type': 'XTREME_API',
      'url': 'http://provider.test',
      'username': 'user',
      'password': 'pass',
      'xtremeCredentials': [
        {'username': 'user', 'password': 'pass', 'default': true},
      ],
    });
    final service = DesktopXtremeCacheReloadService(
      database: database,
      client: client,
    );
    addTearDown(client.close);

    final count = await service.reload(id);

    expect(count, 2);
    expect(actions, [
      'get_live_categories',
      'get_live_streams',
      'get_vod_categories',
      'get_series_categories',
    ]);
    final categories = database.query(
      'SELECT id, categoryId, title FROM Category WHERE accountId = ? ORDER BY id',
      [id],
    );
    expect(categories.map((row) => row['title']), ['News', 'Uncategorized']);
    final newsRows = database.query(
      'SELECT channelId, name, cmd, logo, extraJson FROM Channel WHERE categoryId = ?',
      ['${categories.first['id']}'],
    );
    expect(newsRows.single['channelId'], '501');
    expect(newsRows.single['name'], 'News One');
    expect(newsRows.single['cmd'], 'http://provider.test/user/pass/501');
    expect(newsRows.single['logo'], 'https://image.test/news.png');
    expect(newsRows.single['extraJson'], contains('stream_icon'));
    expect(
      database.query('SELECT title FROM VodCategory WHERE accountId = ?', [id])
          .single['title'],
      'Films',
    );
    expect(
      database.query('SELECT title FROM SeriesCategory WHERE accountId = ?', [id])
          .single['title'],
      'Shows',
    );
  });

  test('loads uncached categories without persisting provider results', () async {
    final requests = <Uri>[];
    final id = accounts.create({
      'accountName': 'xtreme-uncached',
      'type': 'XTREME_API',
      'url': 'http://provider.test',
      'username': 'user',
      'password': 'pass',
      'cacheEnabled': false,
    });
    final client = MockClient((request) async {
      requests.add(request.url);
      return http.Response(
        jsonEncode([
          {'category_id': '20', 'category_name': 'Films'},
        ]),
        200,
      );
    });
    final service = DesktopXtremeCacheReloadService(
      database: database,
      client: client,
    );
    addTearDown(client.close);

    final categories = await service.loadCategories(
      id,
      action: AccountAction.vod,
    );

    expect(categories.map((category) => category.categoryId), ['20']);
    expect(requests.single.queryParameters['action'], 'get_vod_categories');
    expect(database.query('SELECT * FROM VodCategory WHERE accountId = ?', [id]), isEmpty);
  });

  test('keeps the prior live cache when the live category list is empty', () async {
    final id = accounts.create({
      'accountName': 'xtreme-reload',
      'type': 'XTREME_API',
      'url': 'http://provider.test',
      'username': 'user',
      'password': 'pass',
    });
    database.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias) '
      'VALUES (?, ?, ?, ?, ?)',
      ['prior', id, 'itv', 'Prior', 'Prior'],
    );
    final service = DesktopXtremeCacheReloadService(
      database: database,
      client: MockClient((_) async => http.Response('[]', 200)),
    );

    await expectLater(service.reload(id), throwsStateError);

    expect(
      database.query('SELECT title FROM Category WHERE accountId = ?', [id])
          .single['title'],
      'Prior',
    );
    expect(database.integrityCheck(), 'ok');
  });
}
