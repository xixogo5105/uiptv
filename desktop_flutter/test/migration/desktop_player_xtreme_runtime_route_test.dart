import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('Xtreme player route returns an opaque local stream URL', () async {
    final directory = await Directory.systemTemp.createTemp('player-xtreme-');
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
      apiToken: 'player-xtreme-test-token',
      lanAddresses: () => const [],
    );
    database.connection.execute(
      'INSERT INTO Account(accountName, username, password, url, type, cacheEnabled) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      ['player-xtreme', 'secret-user', 'secret-password', 'https://provider.test', 'XTREME_API', '1'],
    );
    final accountId = database.connection.lastInsertRowId;
    database.connection.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title) VALUES (?, ?, ?, ?)',
      ['provider-category', '$accountId', 'XTREME_API', 'Live'],
    );
    final categoryDbId = database.connection.lastInsertRowId;
    database.connection.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd) VALUES (?, ?, ?, ?)',
      ['provider-channel', '$categoryDbId', 'News', ''],
    );
    final channelDbId = database.connection.lastInsertRowId;

    final response = await runtime.router.call(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/player/live?accountId=$accountId&categoryId=$categoryDbId&channelId=$channelDbId&mode=itv',
        ),
      ),
    );
    final result = jsonDecode(await response.readAsString()) as Map;

    expect(response.statusCode, 200);
    expect(result['url'], startsWith('http://127.0.0.1:8888/provider-playback/'));
    expect(result['url'], isNot(contains('secret-user')));
    expect(result['url'], isNot(contains('secret-password')));
    expect(result['url'], isNot(contains('provider-channel.ts')));
  });
}
