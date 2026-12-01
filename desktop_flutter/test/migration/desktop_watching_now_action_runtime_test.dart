import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/playback_selection_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('saves a selected series episode through the production action handler', () async {
    final directory = Directory.systemTemp.createTempSync('watching-save-runtime-');
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    addTearDown(() async {
      await runtime?.stop();
      database?.close();
      directory.deleteSync(recursive: true);
    });

    database = await DesktopBackendDatabase.open(
      databaseFile: File('${directory.path}/uiptv.db'),
      readAsset: (path) => File('assets/db/migrations/${path.split('/').last}').readAsString(),
    );
    runtime = await DesktopBackendServerRuntime.create(
      database: database,
      apiToken: 'watching-save-test-token',
      readAsset: (_) async => ByteData(0),
      lanAddresses: () => const [],
    );
    final accountId = SqliteDesktopApiAccountStore(
      database: database.connection,
    ).create(const {
      'accountName': 'series-save-account',
      'type': 'XTREME_API',
      'url': 'https://provider.test',
      'username': 'user',
      'password': 'pass',
    });
    database.connection.execute(
      'INSERT INTO SeriesCategory(categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?)',
      ['provider-category', accountId, 'XTREME_API', 'Shows'],
    );
    final categoryDbId = database.connection.lastInsertRowId.toString();
    database.connection.execute(
      'INSERT INTO SeriesChannel(channelId, categoryId, accountId, name, logo) '
      'VALUES (?, ?, ?, ?, ?)',
      ['provider-series', categoryDbId, accountId, 'Example Series', 'poster.png'],
    );
    database.connection.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, '
      'name, cmd, season, episodeNum, logo) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [accountId, categoryDbId, 'provider-series', 'episode-1', 'Episode One',
        'https://provider.test/episode-1', '1', '1', 'episode.png'],
    );

    const store = DesktopWatchingNowPlaybackStore();
    final seriesSelection = store.resolve(store.registerSeries((
      accountId: accountId,
      accountName: 'series-save-account',
      accountType: 'XTREME_API',
      categoryId: 'provider-category',
      categoryDbId: categoryDbId,
      seriesId: 'provider-series',
      episodeId: 'episode-1',
      episodeName: 'Episode One',
      season: '1',
      episodeNumber: '1',
      episodeNum: 1,
      seriesTitle: 'Example Series',
      seriesPoster: 'poster.png',
      updatedAt: 1,
    )));
    final playbackId = store.registerEpisode(
      seriesSelection,
      CatalogueChannel(
        channelId: 'episode-1',
        name: 'Episode One',
        command: 'https://provider.test/episode-1',
        season: '1',
        episodeNumber: '1',
        logo: 'episode.png',
      ),
    );

    final response = await runtime.watchingNowApi(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/watching-now/action'),
        body: jsonEncode({'playbackId': playbackId, 'action': 'save'}),
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(jsonDecode(await response.readAsString()), {'status': 'ok'});
    final state = database.connection.query(
      "SELECT accountId, categoryId, seriesId, episodeId, episodeName, "
      "season, episodeNum, source FROM SeriesWatchState WHERE accountId = ?",
      [accountId],
    ).single;
    expect(state['categoryId'], 'provider-category');
    expect(state['seriesId'], 'provider-series');
    expect(state['episodeId'], 'episode-1');
    expect(state['episodeName'], 'Episode One');
    expect(state['episodeNum'], 1);
    expect(state['source'], 'MANUAL');
    final snapshot = database.connection.query(
      'SELECT categoryDbId, seriesTitle, seriesPoster, episodesJson '
      'FROM SeriesWatchingNowSnapshot WHERE accountId = ?',
      [accountId],
    ).single;
    expect(snapshot['categoryDbId'], categoryDbId);
    expect(snapshot['seriesTitle'], 'Example Series');
    expect(snapshot['seriesPoster'], 'poster.png');
    expect(jsonDecode('${snapshot['episodesJson']}'), hasLength(1));
    expect(database.connection.integrityCheck(), 'ok');
  });
}
