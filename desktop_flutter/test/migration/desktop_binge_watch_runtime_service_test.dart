import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_binge_watch_runtime_service.dart';
import 'package:desktop_flutter/backend/server_addressing.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('resolves selected Binge Watch episode into player metadata', () async {
    final directory = Directory.systemTemp.createTempSync('binge-player-');
    final database = SqliteDatabase.open('${directory.path}/uiptv.db');
    addTearDown(() {
      database.close();
      directory.deleteSync(recursive: true);
    });
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    final accountId = SqliteDesktopApiAccountStore(
      database: database,
    ).create({
      'accountName': 'binge-account',
      'type': 'XTREME_API',
      'url': 'https://provider.test',
    });
    final service = DesktopBingeWatchRuntimeService(
      database: database,
      resolvePlayerResponse: (_, _) async => Response.ok(
        jsonEncode({'url': 'http://127.0.0.1:8888/provider-playback/opaque'}),
      ),
      addressing: ServerAddressing(
        readConfiguration: () => (
          httpPort: '8888',
          httpsEnabled: false,
          httpsPort: '8443',
        ),
        lanEnabled: () => false,
      ),
    );
    final response = await service.create(
      Request(
        'POST',
        Uri.parse('http://localhost/bingeWatchSession'),
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'series-category',
          'seriesId': 'show-1',
          'season': '1',
          'episodes': [
            {
              'channelId': 'episode-1',
              'name': 'Pilot',
              'season': '1',
              'episodeNum': '1',
              'cmd': 'https://provider.test/pilot.mkv',
            },
          ],
        }),
      ),
    );
    final body = jsonDecode(await response.readAsString()) as Map;
    expect(response.statusCode, 200);
    final token = '${body['token']}';

    expect(
      service.resolvePlayerEpisode(token: token, episodeId: 'episode-1'),
      {
        'accountId': accountId,
        'categoryId': 'series-category',
        'seriesId': 'show-1',
        'channelId': 'episode-1',
        'name': 'Pilot',
        'season': '1',
        'episodeNum': '1',
        'cmd': 'https://provider.test/pilot.mkv',
      },
    );
    expect(service.resolvePlayerEpisode(token: 'expired', episodeId: ''), isNull);
    expect(service.resolvePlayerEpisode(token: token, episodeId: 'missing'), isNull);
    final entry = await service.playbackHandler(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/bingwatch?token=$token&episodeId=episode-1',
        ),
      ),
    );
    expect(entry.statusCode, 307);
    expect(
      entry.headers['location'],
      'http://127.0.0.1:8888/provider-playback/opaque',
    );
  });
}
