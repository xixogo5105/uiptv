import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('M3U local file commands bypass the HTTP playback proxy', () async {
    final directory = await Directory.systemTemp.createTemp(
      'player-local-file-',
    );
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    addTearDown(() async {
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
      apiToken: 'player-local-file-test-token',
      lanAddresses: () => const [],
    );
    database.connection.execute(
      'INSERT INTO Account(accountName, type, m3u8Path, cacheEnabled, webPlaybackProxy) '
      'VALUES (?, ?, ?, ?, ?)',
      ['local-files', 'M3U8_LOCAL', '/tmp/local-playlist.m3u', '1', '1'],
    );
    final accountId = database.connection.lastInsertRowId;
    database.connection.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias) '
      'VALUES (?, ?, ?, ?, ?)',
      ['all', accountId, 'itv', 'All', 'All'],
    );
    final categoryDbId = database.connection.lastInsertRowId;
    database.connection.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd) VALUES (?, ?, ?, ?)',
      [
        'absolute-path',
        categoryDbId,
        'Absolute path',
        '/media/episode one.mkv',
      ],
    );
    final absolutePathRowId = database.connection.lastInsertRowId;
    database.connection.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd) VALUES (?, ?, ?, ?)',
      ['file-uri', categoryDbId, 'File URI', 'file:///media/episode-two.mkv'],
    );
    final fileUriRowId = database.connection.lastInsertRowId;
    database.connection.execute(
      "UPDATE Configuration SET webPlaybackProxyEnabled = '1'",
    );

    for (final (channelId, expectedUrl) in [
      (absolutePathRowId, '/media/episode one.mkv'),
      (fileUriRowId, 'file:///media/episode-two.mkv'),
    ]) {
      final response = await runtime.router.call(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/player/live?accountId=$accountId&categoryId=$categoryDbId&channelId=$channelId&mode=itv',
          ),
        ),
      );
      final payload = jsonDecode(await response.readAsString()) as Map;
      expect(response.statusCode, HttpStatus.ok);
      expect(payload['url'], expectedUrl);
      expect(payload['url'], isNot(contains('/provider-playback/')));
      expect(payload['url'], isNot(contains('/proxy-stream')));
    }
  });
}
