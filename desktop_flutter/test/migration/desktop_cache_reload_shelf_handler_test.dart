import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/backend/desktop_cache_reload_job_manager.dart';
import 'package:desktop_flutter/backend/desktop_cache_reload_shelf_handler.dart';
import 'package:desktop_flutter/backend/desktop_m3u_cache_reload_service.dart';
import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore accounts;
  late DesktopCacheReloadShelfHandler handler;
  late UiptvApiClient client;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cache-reload-api-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    accounts = SqliteDesktopApiAccountStore(database: database);
    handler = DesktopCacheReloadShelfHandler(
      accounts: accounts,
      jobs: DesktopCacheReloadJobManager(
        cacheService: DesktopM3uReloadCacheAdapter(
          service: DesktopM3uCacheReloadService(database: database),
        ),
      ),
    );
    client = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:1',
      bearerToken: 'unused',
      cacheReloadHandler: handler,
    );
  });

  tearDown(() {
    client.close();
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('lists starts and reads a production M3U reload job directly', () async {
    final playlist = File('${directory.path}/list.m3u')
      ..writeAsStringSync('''
#EXTM3U
#EXTINF:-1 group-title="News",News One
https://stream.test/news
#EXTINF:-1 group-title="Sports",Sports One
https://stream.test/sports
''');
    final id = accounts.create({
      'accountName': 'reload-me',
      'type': 'M3U8_LOCAL',
      'm3u8Path': playlist.path,
    });
    final xtremeId = accounts.create({
      'accountName': 'reload-xtreme',
      'type': 'XTREME_API',
      'url': 'https://xtreme.test',
      'username': 'user',
      'password': 'pass',
    });
    final stalkerId = accounts.create({
      'accountName': 'reload-stalker',
      'type': 'STALKER_PORTAL',
      'url': 'https://stalker.test',
      'macAddress': '00:1A:79:00:00:01',
    });

    final available = await client.cacheReloadAccounts();
    expect(available.map((account) => account.dbId), [id, xtremeId, stalkerId]);
    final started = await client.startCacheReload(accountIds: [id]);
    final jobId = started['jobId'] as String;
    Map<String, dynamic> status = started;
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (status['status'] != 'completed' && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      status = await client.cacheReloadJob(jobId);
    }
    expect(status['status'], 'completed');
    expect((status['accounts'] as List).single['status'], 'done');
    final reloadState = (status['accounts'] as List).single as Map;
    expect(reloadState['dbId'], id);
    expect(reloadState['type'], 'M3U8_LOCAL');
    expect(reloadState['channelCount'], 2);
    expect(reloadState['fetchedChannelCount'], 2);
    expect(reloadState['logs'], contains('Found Channels 2'));
    expect(status['completed'], 1);
    expect(status['failurePolicy'], 'ask');
    expect(status['finishedAt'], isNotEmpty);
    expect(
      database.query('SELECT COUNT(*) AS count FROM Channel').single['count'],
      4,
    );
  });

  test('validates route methods, request fields and provider account scope', () async {
    final method = await handler.call(
      Request('POST', Uri.parse('http://localhost/api/v1/cache-reloads/accounts')),
    );
    expect(method.statusCode, HttpStatus.methodNotAllowed);

    final invalid = await handler.call(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/cache-reloads'),
        body: jsonEncode({'accountIds': [], 'unexpected': true}),
      ),
    );
    expect(invalid.statusCode, HttpStatus.badRequest);

    final unknown = await handler.call(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/cache-reloads'),
        body: jsonEncode({'accountIds': ['999999']}),
      ),
    );
    expect(unknown.statusCode, HttpStatus.badRequest);

    final missingJob = await handler.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/cache-reloads/missing'),
      ),
    );
    expect(missingJob.statusCode, HttpStatus.notFound);

    final stopMissingJob = await handler.call(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/cache-reloads/missing/stop'),
      ),
    );
    expect(stopMissingJob.statusCode, HttpStatus.conflict);
  });

  test('production runtime mounts the reload route in its router', () async {
    final runtimeDirectory = Directory.systemTemp.createTempSync(
      'cache-reload-runtime-',
    );
    DesktopBackendDatabase? productionDatabase;
    DesktopBackendServerRuntime? runtime;
    addTearDown(() async {
      await runtime?.stop();
      productionDatabase?.close();
      runtimeDirectory.deleteSync(recursive: true);
    });
    final migrations = Directory('assets/db/migrations');
    productionDatabase = await DesktopBackendDatabase.open(
      databaseFile: File('${runtimeDirectory.path}/uiptv.db'),
      readAsset: (path) => File(
        '${migrations.path}/${path.split('/').last}',
      ).readAsString(),
    );
    runtime = await DesktopBackendServerRuntime.create(
      database: productionDatabase,
      apiToken: 'cache-reload-test-token',
      readAsset: (_) async => ByteData(0),
      lanAddresses: () => const [],
    );
    final accountStore = SqliteDesktopApiAccountStore(
      database: productionDatabase.connection,
    );
    accountStore.create(const {
      'accountName': 'runtime-m3u',
      'type': 'M3U8_LOCAL',
      'm3u8Path': '/tmp/unused-runtime-playlist.m3u',
    });
    accountStore.create(const {
      'accountName': 'runtime-xtreme',
      'type': 'XTREME_API',
      'url': 'https://xtreme.test',
      'username': 'user',
      'password': 'pass',
    });
    accountStore.create(const {
      'accountName': 'runtime-stalker',
      'type': 'STALKER_PORTAL',
      'url': 'https://stalker.test',
      'macAddress': '00:1A:79:00:00:01',
    });
    final response = await runtime.router.call(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/cache-reloads/accounts'),
      ),
    );
    expect(response.statusCode, HttpStatus.ok);
    final listed = jsonDecode(await response.readAsString()) as List;
    expect(listed.map((account) => (account as Map)['type']), [
      'M3U8_LOCAL',
      'XTREME_API',
      'STALKER_PORTAL',
    ]);
  });
}
