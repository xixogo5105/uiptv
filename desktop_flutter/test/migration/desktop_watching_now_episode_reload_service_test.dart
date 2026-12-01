import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_watching_now_episode_reload_service.dart';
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
    directory = Directory.systemTemp.createTempSync('watching-episodes-');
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

  test('reloads Xtream episodes and atomically replaces cached rows', () async {
    final accountId = accounts.create({
      'accountName': 'series-provider',
      'type': 'XTREME_API',
      'url': 'http://provider.test',
      'username': 'user',
      'password': 'pass',
      'cacheEnabled': true,
    });
    database.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, '
      'name) VALUES (?, ?, ?, ?, ?)',
      [accountId, 'shows', 'series-7', 'stale', 'Old episode'],
    );
    final seen = <Uri>[];
    final client = MockClient((request) async {
      seen.add(request.url);
      expect(request.url.queryParameters['action'], 'get_series_info');
      expect(request.url.queryParameters['series_id'], 'series-7');
      return http.Response(
        jsonEncode({
          'episodes': {
            '1': [
              {
                'id': 'episode-1',
                'title': 'Pilot',
                'episode_num': 1,
                'container_extension': 'mp4',
                'info': {'movie_image': 'still.jpg', 'plot': 'Pilot plot'},
              },
            ],
          },
        }),
        200,
      );
    });
    addTearDown(client.close);
    final service = DesktopWatchingNowEpisodeReloadService(
      database: database,
      client: client,
    );

    final refreshed = await service.reload(
      accountId: accountId,
      categoryId: 'shows',
      seriesId: 'series-7',
    );

    expect(seen, hasLength(1));
    expect(refreshed, hasLength(1));
    expect(refreshed.single['channelId'], 'episode-1');
    expect(refreshed.single['season'], '1');
    final cached = database.query(
      'SELECT channelId, name, cmd, logo, description FROM SeriesEpisode '
      'WHERE accountId = ? AND categoryId = ? AND seriesId = ?',
      [accountId, 'shows', 'series-7'],
    );
    expect(cached, hasLength(1));
    expect(cached.single['channelId'], 'episode-1');
    expect(cached.single['name'], 'Pilot');
    expect(cached.single['cmd'], contains('/series/'));
    expect(cached.single['logo'], 'still.jpg');
    expect(cached.single['description'], 'Pilot plot');
  });
}
