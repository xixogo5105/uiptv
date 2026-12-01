import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/playback_selection_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_catalog_store.dart';
import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('uncached Stalker player route resolves by provider ID to an opaque URL', () async {
    final directory = await Directory.systemTemp.createTemp('player-stalker-');
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    final requests = <http.Request>[];
    final providerClient = MockClient((request) async {
      requests.add(request);
      if (request.url.queryParameters['action'] == 'handshake') {
        return http.Response('{"js":{"token":"stalker-session"}}', 200);
      }
      if (request.url.queryParameters['action'] == 'get_ordered_list') {
        final mode = request.url.queryParameters['type'];
        final row = switch (mode) {
          'vod' => {
            'id': 'provider-movie',
            'name': 'Movie',
            'cmd': 'ffmpeg http://portal.test/movie/7',
            'stream_icon': 'https://image.test/stalker-movie.png',
            'plot': 'Stalker provider plot',
            'cast': 'Stalker actor',
            'tv_genre_id': '4',
          },
          'series' => {
            'id': 'provider-series',
            'name': 'Show',
            'cmd': 'ffmpeg http://portal.test/series/7',
            'series': ['provider-episode-1'],
            'tv_genre_id': '4',
          },
          _ => {
            'id': 'provider-channel',
            'name': 'News',
            'cmd': 'ffmpeg http://portal.test/ch/7',
            'tv_genre_id': '4',
          },
        };
        return http.Response(
          jsonEncode({
            'js': {
              'data': [row],
              'total_items': 1,
              'max_page_items': 1,
            },
          }),
          200,
        );
      }
      return http.Response(
        '{"js":{"cmd":"https://media.test/live/channel.ts?signature=x"}}',
        200,
      );
    });
    addTearDown(() async {
      providerClient.close();
      await runtime?.stop();
      database?.close();
      await directory.delete(recursive: true);
    });
    database = await DesktopBackendDatabase.open(
      databaseFile: File('${directory.path}/uiptv.db'),
      readAsset: (path) =>
          File('assets/db/migrations/${path.split('/').last}').readAsString(),
    );
    runtime = await DesktopBackendServerRuntime.create(
      database: database,
      readAsset: (_) async => ByteData(0),
      apiToken: 'player-stalker-test-token',
      lanAddresses: () => const [],
      providerClient: providerClient,
    );
    database.connection.execute(
      'INSERT INTO Account(accountName, type, url, macAddress, cacheEnabled) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        'player-stalker',
        'STALKER_PORTAL',
        'https://portal.test/stalker_portal',
        '00:11:22:33:44:55',
        '0',
      ],
    );
    final accountId = database.connection.lastInsertRowId;

    final channelResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:4&mode=itv',
        ),
      ),
    );
    final channels = jsonDecode(await channelResponse.readAsString()) as List;
    expect(channelResponse.statusCode, 200);
    expect(channels.single['cmd'], '');

    for (final (mode, expectedId) in const [
      ('vod', 'provider-movie'),
      ('series', 'provider-episode-1'),
    ]) {
      final response = await runtime.router.call(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:4&mode=$mode',
          ),
        ),
      );
      final items = jsonDecode(await response.readAsString()) as List;
      expect(response.statusCode, 200);
      expect(items.single['channelId'], expectedId);
      expect(items.single['cmd'], '');
      expect(items.single['extraJson'], isNot(contains('ffmpeg')));
    }

    final vodDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/vodDetails?accountId=$accountId&categoryId=live:$accountId:4&channelId=provider-movie&vodName=Movie',
        ),
      ),
    );
    final vodDetails =
        jsonDecode(await vodDetailsResponse.readAsString()) as Map;
    expect(vodDetailsResponse.statusCode, 200);
    expect(
      vodDetails['vodInfo']['cover'],
      'https://image.test/stalker-movie.png',
    );
    expect(vodDetails['vodInfo']['plot'], 'Stalker provider plot');
    expect(
      database.connection.query(
        'SELECT id FROM VodChannel WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );

    final apiRequest = Request(
      'GET',
      Uri.parse(
        'http://localhost/api/v1/channels?accountId=$accountId&categoryId=live:$accountId:4&mode=vod&page=1&pageSize=10',
      ),
      headers: {'Authorization': 'Bearer player-stalker-test-token'},
    );
    final apiResponse = await runtime.router.call(apiRequest);
    final apiChannels = jsonDecode(await apiResponse.readAsString()) as Map;
    expect(apiResponse.statusCode, 200);
    expect(
      (apiChannels['items'] as List).single['playbackId'],
      'provider-movie',
    );

    final stalkerWatchingEpisodesResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/watchingNowSeriesEpisodes?accountId=$accountId&categoryId=4&seriesId=provider-series',
        ),
      ),
    );
    final stalkerWatchingEpisodes = jsonDecode(
      await stalkerWatchingEpisodesResponse.readAsString(),
    ) as List;
    expect(stalkerWatchingEpisodesResponse.statusCode, 200);
    expect(stalkerWatchingEpisodes.single['channelId'], 'provider-episode-1');
    final seriesDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/seriesDetails?accountId=$accountId&categoryId=4&seriesId=provider-series&seriesName=Show',
        ),
      ),
    );
    final seriesDetails =
        jsonDecode(await seriesDetailsResponse.readAsString()) as Map;
    expect(seriesDetailsResponse.statusCode, 200);
    expect(
      (seriesDetails['episodes'] as List).single['channelId'],
      'provider-episode-1',
    );
    expect(
      database.connection.query(
        'SELECT id FROM SeriesEpisode WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );
    final watchingPlaybackId = const DesktopWatchingNowPlaybackStore()
        .registerSeries((
          accountId: '$accountId',
          accountName: 'player-stalker',
          accountType: 'STALKER_PORTAL',
          categoryId: '4',
          categoryDbId: 'live:$accountId:4',
          seriesId: 'provider-series',
          episodeId: 'provider-episode-1',
          episodeName: 'Episode One',
          season: '1',
          episodeNumber: '1',
          episodeNum: 1,
          seriesTitle: 'Show',
          seriesPoster: '',
          updatedAt: 0,
        ));
    final apiEpisodesResponse = await runtime.watchingNowApi(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/watching-now/episodes?playbackId=$watchingPlaybackId&offset=0&limit=10',
        ),
      ),
    );
    final apiEpisodes =
        jsonDecode(await apiEpisodesResponse.readAsString()) as Map;
    expect(apiEpisodesResponse.statusCode, 200);
    expect((apiEpisodes['items'] as List).single['title'], contains('Episode'));
    expect((apiEpisodes['items'] as List).single, isNot(contains('cmd')));
    expect(
      database.connection.query(
        'SELECT id FROM SeriesEpisode WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );

    final directClient = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:1',
      bearerToken: 'unused-local-transport-token',
      catalogStore: SqliteDesktopApiCatalogStore(database: database.connection),
      uncachedCategoryLoader: runtime.xtremeUncachedCategories,
    );
    addTearDown(directClient.close);
    final inProcessSeries = await directClient.channels(
      accountId: '$accountId',
      categoryDbId: 'live:$accountId:4',
      mode: 'series',
      pageSize: 10,
    );
    expect(inProcessSeries.items.single.playbackId, 'provider-episode-1');

    final response = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/player/live?accountId=$accountId&categoryId=live:$accountId:4&channelId=provider-channel&mode=itv',
        ),
      ),
    );
    final result = jsonDecode(await response.readAsString()) as Map;

    expect(response.statusCode, 200);
    expect(
      requests.map((request) => request.url.queryParameters['action']),
      containsAll(['get_ordered_list', 'handshake', 'create_link']),
    );
    final createLinkRequest = requests.last;
    expect(
      createLinkRequest.headers['authorization'],
      'Bearer stalker-session',
    );
    expect(createLinkRequest.url.queryParameters['action'], 'create_link');
    expect(
      result['url'],
      startsWith('http://127.0.0.1:8888/provider-playback/'),
    );
    expect(result['url'], isNot(contains('signature=x')));
    expect(
      database.connection.query(
        'SELECT serverPortalUrl FROM Account WHERE id = ?',
        [accountId],
      ).single['serverPortalUrl'],
      'https://portal.test/stalker_portal/c/portal.php',
    );

    database.connection.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, '
      'cmd, categoryId, accountAction, categoryJson, channelJson) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'player-stalker',
        'News',
        'provider-channel',
        'Bookmarked News',
        'ffmpeg http://portal.test/ch/7',
        '4',
        'itv',
        jsonEncode({'categoryId': '4'}),
        jsonEncode({
          'channelId': 'provider-channel',
          'name': 'Bookmarked News',
          'cmd': 'ffmpeg http://portal.test/ch/7',
        }),
      ],
    );
    final bookmarkId = database.connection.lastInsertRowId;
    final bookmarkEntryResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/bookmarkEntry.ts?bookmarkId=$bookmarkId'),
      ),
    );
    expect(bookmarkEntryResponse.statusCode, HttpStatus.temporaryRedirect);
    expect(
      bookmarkEntryResponse.headers['location'],
      startsWith('/provider-playback/'),
    );
    expect(
      bookmarkEntryResponse.headers['location'],
      isNot(contains('portal.test')),
    );
    expect(
      requests.map((request) => request.url.queryParameters['action']),
      containsAll(['handshake', 'create_link']),
    );
  });
}
