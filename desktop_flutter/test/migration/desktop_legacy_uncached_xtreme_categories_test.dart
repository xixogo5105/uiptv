import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_catalog_store.dart';
import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('legacy categories fetch Xtream data without populating the cache', () async {
    final directory = await Directory.systemTemp.createTemp('xtreme-categories-');
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    final requests = <http.Request>[];
    final metadataTitlesById = <String, String>{};
    final providerClient = MockClient((request) async {
      requests.add(request);
      if (const {'get_live_streams', 'get_vod_streams', 'get_series'}
          .contains(request.url.queryParameters['action'])) {
        return http.Response(
          jsonEncode([
            {
              'stream_id': '501',
              'category_id': '20',
              'name': 'News &amp; Sports',
              'stream_icon': 'https://image.test/news.png',
              'container_extension': 'ts',
            },
          ]),
          200,
        );
      }
      if (request.url.queryParameters['action'] == 'get_vod_info') {
        return http.Response(jsonEncode({
          'info': {
            'name': 'Uncached Film',
            'movie_image': 'https://image.test/film.png',
            'plot': 'Provider plot',
            'cast': 'Actor One',
            'director': 'Director One',
            'genre': 'Drama',
            'releasedate': '2024-03-01',
            'rating': '7.9',
            'tmdb_id': 77,
            'imdb_id': 'tt77',
            'duration': '95 min',
          },
        }), 200);
      }
      if (request.url.queryParameters['action'] == 'get_series_info') {
        return http.Response(jsonEncode({
          'info': {'name': 'Uncached Series', 'releaseDate': '2022'},
          'episodes': {
            '1': [
              {'id': 'episode-1', 'title': 'Episode One', 'episode_num': 1},
            ],
          },
        }), 200);
      }
      return http.Response(
        jsonEncode([
          {'category_id': '20', 'category_name': 'Films'},
        ]),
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
      readAsset: (path) => File('assets/db/migrations/${path.split('/').last}')
          .readAsString(),
    );
    runtime = await DesktopBackendServerRuntime.create(
      database: database,
      readAsset: (_) async => ByteData(0),
      apiToken: 'uncached-categories-token',
      lanAddresses: () => const [],
      providerClient: providerClient,
      metadataGet: (uri, headers) async {
        if (uri.host == 'v2.sg.media-imdb.com') {
          final title = Uri.decodeComponent(
            uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), ''),
          );
          final numericId = title.codeUnits.fold<int>(
            0,
            (value, code) => (value * 31 + code) % 10000000,
          );
          final id = 'tt${numericId.toString().padLeft(7, '0')}';
          metadataTitlesById[id] = title;
          return http.Response(
            jsonEncode({
              'd': [
                {
                  'id': id,
                  'l': title,
                  'q': 'movie',
                  'i': {'imageUrl': 'https://external.test/cover.jpg'},
                },
              ],
            }),
            200,
          );
        }
        if (uri.host == 'www.imdb.com') {
          final id = uri.pathSegments.length > 1
              ? uri.pathSegments[1]
              : '';
          final title = metadataTitlesById[id] ?? 'External title';
          return http.Response(
            '<script type="application/ld+json">'
            '${jsonEncode({'name': title, 'description': 'External plot'})}'
            '</script>',
            200,
          );
        }
        return http.Response('{}', 404);
      },
    );
    database.connection.execute(
      'INSERT INTO Account(accountName, type, url, username, password, cacheEnabled) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      ['uncached-categories', 'XTREME_API', 'https://provider.test', 'user', 'password', '0'],
    );
    final accountId = database.connection.lastInsertRowId;

    final response = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/categories?accountId=$accountId&mode=vod'),
      ),
    );
    final categories = jsonDecode(await response.readAsString()) as List;

    expect(response.statusCode, 200);
    expect(requests, hasLength(1));
    expect(requests.single.url.queryParameters['action'], 'get_vod_categories');
    expect(categories, hasLength(2));
    expect(categories.first['categoryId'], 'all');
    expect(categories.last['categoryId'], '20');
    expect(categories.last['dbId'], 'live:$accountId:20');
    final desktopApiResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/categories?accountId=$accountId&mode=vod&search=Film',
        ),
      ),
    );
    final desktopApiCategories =
        jsonDecode(await desktopApiResponse.readAsString()) as List;
    expect(desktopApiResponse.statusCode, 200);
    expect(desktopApiCategories, hasLength(1));
    expect(desktopApiCategories.single['dbId'], 'live:$accountId:20');
    expect(desktopApiCategories.single['title'], 'Films');
    final directClient = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:1',
      bearerToken: 'unused-local-transport-token',
      catalogStore: SqliteDesktopApiCatalogStore(
        database: database.connection,
      ),
      uncachedCategoryLoader: runtime.xtremeUncachedCategories,
    );
    addTearDown(directClient.close);
    final inProcessCategories = await directClient.categories(
      accountId: '$accountId',
      mode: 'vod',
      search: 'film',
    );
    expect(inProcessCategories, hasLength(1));
    expect(inProcessCategories.single.title, 'Films');
    final legacyChannelsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:20&mode=itv',
        ),
      ),
    );
    final legacyChannels =
        jsonDecode(await legacyChannelsResponse.readAsString()) as List;
    expect(legacyChannelsResponse.statusCode, 200);
    expect(legacyChannels, hasLength(1));
    expect(legacyChannels.single['channelId'], '501');
    expect(legacyChannels.single['name'], 'News & Sports');
    expect(legacyChannels.single['cmd'], '');
    expect(legacyChannels.single['extraJson'], contains('stream_icon'));
    final desktopApiChannelsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/channels?accountId=$accountId&categoryId=live:$accountId:20&mode=itv&page=1&pageSize=10',
        ),
      ),
    );
    final desktopApiChannels =
        jsonDecode(await desktopApiChannelsResponse.readAsString()) as Map;
    expect(desktopApiChannelsResponse.statusCode, 200);
    expect((desktopApiChannels['items'] as List).single['playbackId'], '501');
    final inProcessChannels = await directClient.channels(
      accountId: '$accountId',
      categoryDbId: 'live:$accountId:20',
      mode: 'itv',
      pageSize: 10,
    );
    expect(inProcessChannels.items, hasLength(1));
    expect(inProcessChannels.items.single.playbackId, '501');
    final vodChannelsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:20&mode=vod',
        ),
      ),
    );
    final vodChannels = jsonDecode(await vodChannelsResponse.readAsString()) as List;
    expect(vodChannelsResponse.statusCode, 200);
    expect(vodChannels, hasLength(1));
    expect(vodChannels.single['channelId'], '501');
    expect(requests.map((request) => request.url.queryParameters['action']),
        contains('get_vod_streams'));
    final vodDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/vodDetails?accountId=$accountId&categoryId=live:$accountId:20&channelId=501&vodName=Fallback'),
      ),
    );
    final vodDetails = jsonDecode(await vodDetailsResponse.readAsString()) as Map;
    expect(vodDetailsResponse.statusCode, 200);
    expect(vodDetails['vodInfo']['name'], 'Fallback');
    expect(vodDetails['vodInfo']['cover'], 'https://external.test/cover.jpg');
    expect(vodDetails['vodInfo']['cast'], 'Actor One');
    expect(vodDetails['vodInfo']['imdbUrl'], contains('tt77'));
    final apiVodDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/vod/details?accountId=$accountId&categoryId=live:$accountId:20&channelId=501&vodName=Fallback'),
      ),
    );
    expect(apiVodDetailsResponse.statusCode, 200);
    final seriesDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/seriesDetails?accountId=$accountId&categoryId=live:$accountId:20&seriesId=501&seriesName=Uncached%20Series'),
      ),
    );
    final seriesDetails = jsonDecode(await seriesDetailsResponse.readAsString()) as Map;
    expect(seriesDetailsResponse.statusCode, 200);
    expect(seriesDetails['seasonInfo']['name'], 'Uncached Series');
    expect((seriesDetails['episodes'] as List).single['channelId'], 'episode-1');
    final legacySeriesEpisodesResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/seriesEpisodes?accountId=$accountId&categoryId=live:$accountId:20&seriesId=501',
        ),
      ),
    );
    final legacySeriesEpisodes =
        jsonDecode(await legacySeriesEpisodesResponse.readAsString()) as List;
    expect(legacySeriesEpisodesResponse.statusCode, 200);
    expect(legacySeriesEpisodes.single['channelId'], 'episode-1');
    expect(legacySeriesEpisodes.single['watched'], '0');
    final watchingEpisodesResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/watchingNowSeriesEpisodes?accountId=$accountId&categoryId=live:$accountId:20&seriesId=501',
        ),
      ),
    );
    final watchingEpisodes =
        jsonDecode(await watchingEpisodesResponse.readAsString()) as List;
    expect(watchingEpisodesResponse.statusCode, 200);
    expect(watchingEpisodes.single['channelId'], 'episode-1');
    expect(watchingEpisodes.single['watched'], '0');
    final apiSeriesDetailsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/series/details?accountId=$accountId&categoryId=live:$accountId:20&seriesId=501&seriesName=Uncached%20Series'),
      ),
    );
    expect(apiSeriesDetailsResponse.statusCode, 200);
    expect(
      database.connection.query(
        'SELECT id FROM VodCategory WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );
    expect(
      database.connection.query(
        'SELECT id FROM SeriesEpisode WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );
    expect(
      database.connection.query(
        'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ?',
        [accountId],
      ),
      isEmpty,
    );
  });
}
