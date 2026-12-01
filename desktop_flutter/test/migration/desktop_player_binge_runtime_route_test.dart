import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('production router resolves a Binge Watch player request', () async {
    final directory = await Directory.systemTemp.createTemp('player-binge-');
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
      apiToken: 'player-binge-test-token',
      lanAddresses: () => const [],
    );
    final accountId = SqliteDesktopApiAccountStore(
      database: database.connection,
    ).create({
      'accountName': 'player-binge-account',
      'type': 'XTREME_API',
      'url': 'https://provider.test',
    });
    final sessionResponse = await runtime.router.call(
      Request(
        'POST',
        Uri.parse('http://localhost/bingeWatchSession'),
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'shows',
          'seriesId': 'show-7',
          'season': '1',
          'episodes': [
            {
              'channelId': 'episode-9',
              'name': 'Episode Nine',
              'season': '1',
              'episodeNum': '9',
              'cmd': 'https://provider.test/episode-9.mkv',
            },
          ],
        }),
      ),
    );
    final session = jsonDecode(await sessionResponse.readAsString()) as Map;
    expect(sessionResponse.statusCode, 200);

    final playerResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/player/bingewatch?bingeWatchToken=${session['token']}&episodeId=episode-9',
        ),
      ),
    );
    final player = jsonDecode(await playerResponse.readAsString()) as Map;

    expect(playerResponse.statusCode, 200);
    expect(player['url'], startsWith('http://127.0.0.1:8888/provider-playback/'));
    expect(player['url'], isNot(contains('provider.test')));
    expect(player['mode'], 'series');
    expect(player['channel']['channelId'], 'episode-9');
    expect(player['channel']['season'], '1');
    expect(player['channel']['episodeNum'], '9');

    database.connection.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, '
      'logo, cmd, categoryId, accountAction, channelJson) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'player-binge-account',
        'Saved',
        'saved-channel',
        'Saved channel',
        'saved.png',
        'https://provider.test/saved-channel.ts',
        '1',
        'itv',
        jsonEncode({
          'channelId': 'saved-channel',
          'name': 'Saved channel',
          'logo': 'saved.png',
          'cmd': 'https://provider.test/saved-channel.ts',
        }),
      ],
    );
    final bookmarkId = database.connection.lastInsertRowId;
    final bookmarkPlayerResponse = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/player/live?bookmarkId=$bookmarkId'),
      ),
    );
    final bookmarkPlayer =
        jsonDecode(await bookmarkPlayerResponse.readAsString()) as Map;
    expect(bookmarkPlayerResponse.statusCode, 200);
    expect(bookmarkPlayer['url'], startsWith('http://127.0.0.1:8888/provider-playback/'));
    expect(bookmarkPlayer['url'], isNot(contains('provider.test')));
    expect(bookmarkPlayer['channel']['channelId'], 'saved-channel');
    expect(bookmarkPlayer['title'], 'Saved channel');
  });
}
