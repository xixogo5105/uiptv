import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_stalker_cache_reload_service.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore accounts;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('stalker-cache-reload-');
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

  test('handshakes, loads live and secondary categories, and persists rows', () async {
    final requests = <({Uri uri, Map<String, String> headers})>[];
    final id = accounts.create({
      'accountName': 'stalker-reload',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:01',
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        requests.add((uri: uri, headers: headers));
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'];
        final response = switch (action) {
          'handshake' => {'js': {'token': 'access-token'}},
          'get_genres' => {'js': {'data': [
            {'id': '7', 'title': 'News'},
          ]}},
          'get_all_channels' => {'js': {'data': [
            {
              'id': '101',
              'name': 'News One',
              'number': '1',
              'cmd': 'ffmpeg http://stream.test/live',
              'logo': 'https://image.test/news.png',
              'tv_genre_id': '7',
              'xmltv_id': 'news.test',
            },
          ], 'total_items': 1}},
          'get_categories' => {'js': {'data': [
            {'id': '9', 'title': 'Films'},
          ]}},
          _ => throw StateError('Unexpected Stalker action: $action'),
        };
        return http.Response(jsonEncode(response), 200);
      },
    );

    final count = await service.reload(id);

    expect(count, 1);
    expect(requests.map((request) => request.headers['Authorization']),
        [null, 'Bearer access-token', 'Bearer access-token', 'Bearer access-token', 'Bearer access-token']);
    expect(requests.map((request) => request.headers['Cookie']).toSet(),
        {'mac=00:1A:79:00:00:01; stb_lang=en; timezone=Europe/London;'});
    final category = database.query(
      'SELECT id, title FROM Category WHERE accountId = ? AND accountType = ?',
      [id, 'itv'],
    ).single;
    final channel = database.query(
      'SELECT channelId, name, number, cmd, logo, extraJson FROM Channel WHERE categoryId = ?',
      ['${category['id']}'],
    ).single;
    expect(category['title'], 'News');
    expect(channel['channelId'], '101');
    expect(channel['cmd'], 'ffmpeg http://stream.test/live');
    expect(channel['logo'], 'https://image.test/news.png');
    expect(jsonDecode('${channel['extraJson']}')['xmltv_id'], 'news.test');
    expect(
      database.query('SELECT title FROM VodCategory WHERE accountId = ?', [id]).single['title'],
      'Films',
    );
    expect(
      database.query('SELECT title FROM SeriesCategory WHERE accountId = ?', [id]).single['title'],
      'Films',
    );
    expect(database.integrityCheck(), 'ok');
  });

  test('reads Stalker categories for uncached mode without persisting them', () async {
    final id = accounts.create({
      'accountName': 'stalker-uncached',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:02',
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    final actions = <String>[];
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'] ?? '';
        actions.add(action);
        return http.Response(jsonEncode(switch (action) {
          'handshake' => {'js': {'token': 'access-token'}},
          'get_categories' => {'js': {'data': [
            {'id': '22', 'title': 'Films'},
          ]}},
          _ => throw StateError('Unexpected Stalker action: $action'),
        }), 200);
      },
    );

    final categories = await service.loadCategories(id, mode: 'vod');

    expect(actions, ['handshake', 'get_categories']);
    expect(categories, [{'id': '22', 'title': 'Films'}]);
    expect(database.query('SELECT id FROM VodCategory WHERE accountId = ?', [id]), isEmpty);
    expect(database.query('SELECT id FROM Category WHERE accountId = ?', [id]), isEmpty);
  });

  test('reads uncached Stalker ITV without persisting credentials or rows', () async {
    final id = accounts.create({
      'accountName': 'stalker-live',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:03',
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'] ?? '';
        return http.Response(jsonEncode(switch (action) {
          'handshake' => {'js': {'token': 'access-token'}},
          'get_ordered_list' => {'js': {
            'data': [
              {'id': '55', 'name': 'News', 'cmd': 'secret-provider-cmd', 'tv_genre_id': '4'},
            ],
            'total_items': 1,
            'max_page_items': 1,
          }},
          _ => throw StateError('Unexpected Stalker action: $action'),
        }), 200);
      },
    );

    final channels = await service.loadLiveChannels(
      accountId: id,
      categoryId: 'live:$id:4',
    );

    expect(channels, hasLength(1));
    expect(channels.single['channelId'], '55');
    expect(channels.single['cmd'], 'secret-provider-cmd');
    expect(channels.single['extraJson'], isNot(contains('secret-provider-cmd')));
    expect(database.query('SELECT id FROM Channel'), isEmpty);
  });

  test('reads uncached Stalker VOD and series pages with Java request shapes', () async {
    final requests = <Uri>[];
    final id = accounts.create({
      'accountName': 'stalker-vod-series',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:04',
      'cacheEnabled': false,
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        requests.add(uri);
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'] ?? '';
        final response = switch (action) {
          'handshake' => {'js': {'token': 'access-token'}},
          'get_ordered_list' => {
              'js': {
                'data': uri.queryParameters['type'] == 'series'
                    ? [
                        {
                          'id': 'show-7',
                          'name': 'Example Show',
                          'cmd': 'https://stream.test/show',
                          'series': ['episode-1', 'episode-2'],
                          'tv_genre_id': 'shows',
                        },
                      ]
                    : [
                        {
                          'id': 'movie-9',
                          'name': 'Example Film',
                          'cmd': 'https://stream.test/movie',
                          'tv_genre_id': 'films',
                        },
                      ],
                'total_items': 1,
                'max_page_items': 999,
              },
            },
          _ => throw StateError('Unexpected Stalker action: $action'),
        };
        return http.Response(jsonEncode(response), 200);
      },
    );

    final vod = await service.loadChannels(
      accountId: id,
      categoryId: 'live:$id:films',
      mode: 'vod',
    );
    final series = await service.loadChannels(
      accountId: id,
      categoryId: 'live:$id:shows',
      mode: 'series',
    );

    expect(vod.single['channelId'], 'movie-9');
    expect(vod.single['cmd'], 'https://stream.test/movie');
    expect(series.map((row) => row['channelId']), ['episode-1', 'episode-2']);
    expect(series.first['name'], 'Example Show - Episode episode-1');
    expect(requests.map((uri) => uri.queryParameters['type']), [
      'stb',
      'vod',
      'stb',
      'series',
    ]);
    final seriesRequest = requests.last;
    expect(seriesRequest.queryParameters['action'], 'get_ordered_list');
    expect(seriesRequest.queryParameters['genre'], 'shows');
    expect(seriesRequest.queryParameters['movie_id'], '0');
    expect(seriesRequest.queryParameters['category'], 'shows');
    expect(seriesRequest.queryParameters['season_id'], '0');
    expect(seriesRequest.queryParameters['episode_id'], '0');
    expect(database.query('SELECT id FROM VodChannel'), isEmpty);
    expect(database.query('SELECT id FROM SeriesChannel'), isEmpty);
  });

  test('fetches Stalker EPG actions in Java order without persisting schedules', () async {
    final requests = <({Uri uri, Map<String, String> headers})>[];
    final id = accounts.create({
      'accountName': 'stalker-guide',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:05',
      'epg': 'http://guide.test/guide.xml',
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        requests.add((uri: uri, headers: headers));
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'] ?? '';
        return http.Response(switch (action) {
          'handshake' => jsonEncode({'js': {'token': 'guide-token'}}),
          'get_short_epg' => '{"js":{"data":[]}}',
          'get_epg_info' => '{"js":{"data":[{"title":"Programme"}]}}',
          _ => throw StateError('Unexpected Stalker action: $action'),
        }, 200);
      },
    );

    final payloads = await service.fetchEpgPayloads(
      accountId: id,
      channelId: 'provider-channel-7',
    );

    expect(requests.map((request) => request.uri.queryParameters['action']), [
      'handshake',
      'get_short_epg',
      'get_epg_info',
    ]);
    expect(requests[1].uri.queryParameters['ch_id'], 'provider-channel-7');
    expect(requests[1].uri.queryParameters['period'], '24');
    expect(requests[1].uri.queryParameters['size'], '100');
    expect(requests[1].headers['Cookie'], contains('timezone=UTC'));
    expect(requests[1].headers['Authorization'], 'Bearer guide-token');
    expect(payloads, ['{"js":{"data":[]}}', '{"js":{"data":[{"title":"Programme"}]}}']);
    expect(database.query('SELECT id FROM Channel'), isEmpty);
    expect(database.query('SELECT id FROM SeriesEpisode'), isEmpty);
  });

  test('reloads and persists Stalker series episode rows', () async {
    final requests = <Uri>[];
    final id = accounts.create({
      'accountName': 'stalker-series',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:01',
      'cacheEnabled': true,
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    database.execute(
      'INSERT INTO SeriesCategory(accountId, categoryId, title) VALUES (?, ?, ?)',
      [id, 'series-category', 'Shows'],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, headers, method, body) async {
        requests.add(uri);
        final action = uri.queryParameters['action'] ??
            Uri.splitQueryString(body ?? '')['action'];
        final response = switch (action) {
          'handshake' => {'js': {'token': 'series-token'}},
          'get_ordered_list' => {
              'js': {
                'data': [
                  {
                    'id': 'series-7',
                    'name': 'Example Show',
                    'cmd': 'https://stream.test/series',
                    'series': ['episode-1', 'episode-2'],
                    'tv_genre_id': 'series-category',
                  },
                ],
                'total_items': 2,
                'max_page_items': 999,
              },
            },
          _ => throw StateError('Unexpected Stalker action: $action'),
        };
        return http.Response(jsonEncode(response), 200);
      },
    );

    final refreshed = await service.reloadSeriesEpisodes(
      accountId: id,
      categoryId: 'series-category',
      seriesId: 'series-7',
    );

    expect(requests.map((uri) => uri.queryParameters['action']), [
      'handshake',
      'get_ordered_list',
    ]);
    expect(requests.last.queryParameters['type'], 'series');
    expect(requests.last.queryParameters['movie_id'], 'series-7');
    expect(requests.last.queryParameters['season_id'], '0');
    expect(refreshed, hasLength(2));
    expect(refreshed.first['name'], 'Example Show - Episode episode-1');
    final cached = database.query(
      'SELECT channelId, name, cmd FROM SeriesEpisode WHERE accountId = ? '
      'AND categoryId = ? AND seriesId = ? ORDER BY id',
      [id, 'series-category', 'series-7'],
    );
    expect(cached, hasLength(2));
    expect(cached.first['channelId'], 'episode-1');
    expect(cached.first['cmd'], 'https://stream.test/series');
  });

  test('keeps prior live rows when provider returns an empty catalogue', () async {
    final id = accounts.create({
      'accountName': 'stalker-reload',
      'type': 'STALKER_PORTAL',
      'url': 'http://portal.test',
      'macAddress': '00:1A:79:00:00:01',
    });
    database.execute(
      'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
      ['http://portal.test/server/load.php', id],
    );
    database.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias) '
      'VALUES (?, ?, ?, ?, ?)',
      ['old', id, 'itv', 'Prior', 'Prior'],
    );
    final localCategoryId = database.lastInsertRowId.toString();
    database.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd) VALUES (?, ?, ?, ?)',
      ['old-channel', localCategoryId, 'Prior channel', 'http://old.test/live'],
    );
    final service = DesktopStalkerCacheReloadService(
      database: database,
      send: (uri, _, __, ___) async {
        final action = uri.queryParameters['action'];
        final payload = action == 'handshake'
            ? {'js': {'token': 'access-token'}}
            : {'js': {'data': <Object?>[]}};
        return http.Response(jsonEncode(payload), 200);
      },
    );

    await expectLater(service.reload(id), throwsStateError);

    expect(
      database.query('SELECT title FROM Category WHERE accountId = ?', [id]).single['title'],
      'Prior',
    );
    expect(
      database.query('SELECT channelId FROM Channel WHERE categoryId = ?', [localCategoryId]).single['channelId'],
      'old-channel',
    );
    expect(database.integrityCheck(), 'ok');
  });
}
