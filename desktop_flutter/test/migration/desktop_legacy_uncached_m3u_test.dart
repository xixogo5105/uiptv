import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_catalog_store.dart';
import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('uncached M3U categories, channels, and playback stay out of SQLite/JSON', () async {
    final directory = await Directory.systemTemp.createTemp('uncached-m3u-');
    final playlist = File('${directory.path}/playlist.m3u');
    await playlist.writeAsString('''#EXTM3U
#EXTINF:-1 tvg-id="news-1" tvg-chno="7" group-title="News",News One
https://streams.test/news.m3u8?token=secret
#EXTINF:-1 tvg-id="sports-1" group-title="Sports",Sports One
https://streams.test/sports.m3u8?token=secret
''');
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    addTearDown(() async {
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
      apiToken: 'uncached-m3u-test-token',
      lanAddresses: () => const [],
    );
    database.connection.execute(
      'INSERT INTO Account(accountName, type, m3u8Path, cacheEnabled) '
      'VALUES (?, ?, ?, ?)',
      ['uncached-m3u', 'M3U8_LOCAL', playlist.path, '0'],
    );
    final accountId = database.connection.lastInsertRowId;

    final categoryResponse = await runtime.router.call(
      Request('GET', Uri.parse('http://localhost/categories?accountId=$accountId&mode=itv')),
    );
    final categories = jsonDecode(await categoryResponse.readAsString()) as List;
    expect(categoryResponse.statusCode, 200);
    expect(categories.map((row) => row['title']), ['All', 'News', 'Sports']);
    expect(categories[1]['dbId'], 'live:$accountId:News');
    final apiCategoriesResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/categories?accountId=$accountId&mode=itv'),
      ),
    );
    final apiCategories = jsonDecode(await apiCategoriesResponse.readAsString()) as List;
    expect(apiCategoriesResponse.statusCode, 200);
    expect(apiCategories.map((row) => row['title']), ['All', 'News', 'Sports']);

    final channelResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:News&mode=itv'),
      ),
    );
    final channels = jsonDecode(await channelResponse.readAsString()) as List;
    expect(channelResponse.statusCode, 200);
    expect(channels, hasLength(1));
    expect(channels.single['channelId'], 'news-1');
    expect(channels.single['name'], 'News One');
    expect(channels.single['cmd'], '');
    expect(jsonEncode(channels), isNot(contains('secret')));
    final apiChannelsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/channels?accountId=$accountId&categoryId=live:$accountId:News&mode=itv&page=1&pageSize=10'),
      ),
    );
    final apiChannels = jsonDecode(await apiChannelsResponse.readAsString()) as Map;
    expect(apiChannelsResponse.statusCode, 200);
    expect((apiChannels['items'] as List).single['playbackId'], 'news-1');

    final unsupportedM3uModeResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/channels?accountId=$accountId&categoryId=live:$accountId:News&mode=vod',
        ),
      ),
    );
    expect(unsupportedM3uModeResponse.statusCode, 200);
    expect(await unsupportedM3uModeResponse.readAsString(), '[]');

    final unknownCategoriesResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/categories?accountId=999999&mode=itv'),
      ),
    );
    final unknownChannelsResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/channels?accountId=999999&categoryId=missing&mode=itv',
        ),
      ),
    );
    expect(unknownCategoriesResponse.statusCode, 200);
    expect(await unknownCategoriesResponse.readAsString(), '[]');
    expect(unknownChannelsResponse.statusCode, 200);
    expect(await unknownChannelsResponse.readAsString(), '[]');

    final playerResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/player/live?accountId=$accountId&categoryId=live:$accountId:News&channelId=news-1&mode=itv'),
      ),
    );
    final player = jsonDecode(await playerResponse.readAsString()) as Map;
    expect(playerResponse.statusCode, 200);
    expect(player['url'], contains('/provider-playback/'));
    expect(player['url'], isNot(contains('streams.test')));

    expect(database.connection.query('SELECT id FROM Category WHERE accountId = ?', [accountId]), isEmpty);
    expect(database.connection.query('SELECT id FROM Channel'), isEmpty);
    expect(database.connection.integrityCheck(), 'ok');

    final directApi = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:1',
      bearerToken: 'unused-m3u-test-token',
      catalogStore: SqliteDesktopApiCatalogStore(database: database.connection),
      uncachedCategoryLoader: runtime.xtremeUncachedCategories,
    );
    addTearDown(directApi.close);
    final directCategories = await directApi.categories(
      accountId: '$accountId',
      mode: 'itv',
    );
    expect(directCategories.map((category) => category.title), ['All', 'News', 'Sports']);
    final directChannels = await directApi.channels(
      accountId: '$accountId',
      categoryDbId: 'live:$accountId:News',
      mode: 'itv',
      pageSize: 10,
    );
    expect(directChannels.items.single.playbackId, 'news-1');
  });
}
