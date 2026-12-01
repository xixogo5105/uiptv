import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:desktop_flutter/backend/desktop_backend_server_runtime.dart';
import 'package:desktop_flutter/backend/playback_selection_store.dart';
import 'package:desktop_flutter/backend/desktop_lan_access_service.dart';
import 'package:desktop_flutter/backend/local_https_certificate_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_settings_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:desktop_flutter/backend/stalker_mac_verification_service.dart';
import 'package:desktop_flutter/backend/ping_stalker_portal.dart';
import 'package:desktop_flutter/backend/remote_sync_transfer_cipher.dart';
import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('runtime mounts persisted API services and bundled SPA on loopback', () async {
    final directory = await Directory.systemTemp.createTemp(
      'uiptv-backend-runtime-',
    );
    DesktopBackendDatabase? database;
    DesktopBackendServerRuntime? runtime;
    final client = HttpClient();
    final mediaProbeRequests = <HttpRequest>[];
    final mediaServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    mediaServer.listen((request) async {
      mediaProbeRequests.add(request);
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'video/mp4; codecs="avc1.4d401f,mp4a.40.2"',
      );
      request.response.add([0, 0, 0, 0, 0x66, 0x74, 0x79, 0x70]);
      await request.response.close();
    });
    addTearDown(() async {
      client.close(force: true);
      await mediaServer.close(force: true);
      await runtime?.stop();
      database?.close();
      await directory.delete(recursive: true);
    });

    Future<String> readMigration(String path) => File(path).readAsString();
    database = await DesktopBackendDatabase.open(
      readAsset: readMigration,
      databaseFile: File('${directory.path}/uiptv.db'),
    );
    final settings = SqliteDesktopApiSettingsStore(
      database: database.connection,
    );
    final portProbe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = portProbe.port;
    await portProbe.close();
    final httpsProbe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final httpsPort = httpsProbe.port;
    await httpsProbe.close();
    expect(
      settings.save({
        'serverPort': '$port',
        'httpsServerPort': '$httpsPort',
        'webPlaybackProxyEnabled': false,
      }),
      200,
    );

    Future<ByteData> readWebAsset(String path) async => ByteData.sublistView(
      await File(path).readAsBytes().then(Uint8List.fromList),
    );
    final macVerification = StalkerMacVerificationService(
      send: (url, headers, method, body) async {
        final uri = Uri.parse(url);
        if (uri.path.endsWith('xpcom.common.js')) {
          return const StalkerPingResponse(statusCode: 404, body: '');
        }
        switch (uri.queryParameters['action']) {
          case 'handshake':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"token":"runtime-candidate-token"}}',
            );
          case 'get_profile':
            return const StalkerPingResponse(
              statusCode: 200,
              body:
                  '{"js":{"tariff_expired_date":"2027-06-01","blocked":false}}',
            );
          case 'get_main_info':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"account_info":"active"}}',
            );
          case 'get_genres':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"data":[{"id":"1","title":"News"}]}}',
            );
          default:
            return const StalkerPingResponse(statusCode: 404, body: '');
        }
      },
    );
    final providerClient = MockClient((request) async {
      expect(request.url.queryParameters['action'], 'get_series_info');
      return http.Response(
        jsonEncode({
          'episodes': {
            '1': [
              {
                'id': 'episode-4',
                'title': 'Episode Four',
                'episode_num': 4,
                'container_extension': 'mp4',
              },
              {
                'id': 'episode-5',
                'title': 'Episode Five',
                'episode_num': 5,
                'container_extension': 'mp4',
              },
            ],
          },
        }),
        200,
      );
    });
    addTearDown(providerClient.close);
    runtime = await DesktopBackendServerRuntime.create(
      database: database,
      readAsset: readWebAsset,
      apiToken: 'runtime-test-token',
      lanAccessService: DesktopLanAccessService(
        preferencesFile: File('${directory.path}/lan-access.json'),
      ),
      certificateStore: LocalHttpsCertificateStore(
        storageDirectory: Directory('${directory.path}/certificates'),
      ),
      stalkerMacVerificationService: macVerification,
      lanAddresses: () => const [],
      providerClient: providerClient,
    );
    await runtime.start();
    final runtimeBaseUrl = runtime!.localBaseUrl;
    final directApi = UiptvApiClient(
      baseUrl: 'http://127.0.0.1:1',
      bearerToken: 'unused-for-direct-services',
      filterLockHandler: runtime.filterLock,
      cacheClearHandler: runtime.cacheClear,
      backupHandler: runtime.backups,
      accountImportHandler: runtime.accountImport,
      watchingNowHandler: runtime.watchingNowApi,
      playerService: runtime.player,
      macVerificationHandler: runtime.macVerification,
    );
    addTearDown(directApi.close);
    expect((await directApi.filterLockStatus())['passwordConfigured'], isFalse);
    await directApi.clearCache();

    final healthRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/health'),
    );
    healthRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final health = await healthRequest.close();
    expect(health.statusCode, 200);
    expect(jsonDecode(await health.transform(utf8.decoder).join()), {
      'status': 'ok',
      'apiVersion': 'v1',
    });

    Future<(int, String)> apiGet(String path) async {
      final request = await client.getUrl(Uri.parse('$runtimeBaseUrl$path'));
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer runtime-test-token',
      );
      final response = await request.close();
      return (
        response.statusCode,
        await response.transform(utf8.decoder).join(),
      );
    }

    final about = await apiGet('/api/v1/about');
    expect(about.$1, HttpStatus.ok);
    expect(jsonDecode(about.$2)['projectUrl'], contains('github.com'));
    runtime.diagnostics.appendAppLog(
      'Request https://provider.test/get.php?username=user&password=secret token=abc',
    );
    final appLogs = await apiGet('/api/v1/logs?source=app');
    expect(appLogs.$1, HttpStatus.ok);
    expect(appLogs.$2, contains('[redacted]'));
    expect(appLogs.$2, isNot(contains('username=user')));
    expect(appLogs.$2, isNot(contains('password=secret')));
    expect(appLogs.$2, isNot(contains('token=abc')));
    expect((await apiGet('/api/v1/logs?source=invalid')).$1, 400);
    final rootAsset = await (await client.getUrl(Uri.parse('$runtimeBaseUrl/')))
        .close();
    expect(rootAsset.statusCode, HttpStatus.ok);
    await rootAsset.drain<void>();
    final webLogs = await apiGet('/api/v1/logs?source=web');
    expect(webLogs.$1, HttpStatus.ok);
    expect(webLogs.$2, contains('GET /'));
    final clearLogsRequest = await client.deleteUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/logs?source=app'),
    );
    clearLogsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final clearLogsResponse = await clearLogsRequest.close();
    expect(clearLogsResponse.statusCode, HttpStatus.ok);
    expect(jsonDecode(await clearLogsResponse.transform(utf8.decoder).join()), {
      'status': 'ok',
    });

    final clearCacheRequest = await client.deleteUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/cache'),
    );
    clearCacheRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final clearCacheResponse = await clearCacheRequest.close();
    expect(clearCacheResponse.statusCode, HttpStatus.ok);
    expect(
      jsonDecode(await clearCacheResponse.transform(utf8.decoder).join()),
      {'status': 'ok'},
    );

    Future<(int, Map<String, dynamic>)> filterLockRequest(
      String method,
      String path, [
      Object? body,
    ]) async {
      final request = await client.openUrl(
        method,
        Uri.parse('$runtimeBaseUrl$path'),
      );
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer runtime-test-token',
      );
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body is String ? body : jsonEncode(body));
      }
      final response = await request.close();
      final raw = await response.transform(utf8.decoder).join();
      return (
        response.statusCode,
        raw.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    }

    final initialFilterLock = await filterLockRequest(
      'GET',
      '/api/v1/filter-lock',
    );
    expect(initialFilterLock.$1, HttpStatus.ok);
    expect(initialFilterLock.$2, {
      'passwordConfigured': false,
      'unlocked': true,
      'unlockWindowMinutes': 10,
      'minimumPasswordLength': 6,
    });
    final shortTrimmedPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'setPassword', 'newPassword': '  abc  '},
    );
    expect(shortTrimmedPassword.$1, HttpStatus.badRequest);
    expect(shortTrimmedPassword.$2['errorKey'], 'filterLockPasswordTooShort');
    final setFilterPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'setPassword', 'newPassword': 'safe-pass-1'},
    );
    expect(setFilterPassword.$1, HttpStatus.ok);
    expect(setFilterPassword.$2['passwordConfigured'], isTrue);
    expect(setFilterPassword.$2['unlocked'], isFalse);
    expect(jsonEncode(setFilterPassword.$2), isNot(contains('safe-pass-1')));
    expect(jsonEncode(setFilterPassword.$2), isNot(contains('pbkdf2')));
    final malformedFilterLockBody = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      '{not-json',
    );
    expect(malformedFilterLockBody.$1, HttpStatus.badRequest);
    expect(
      malformedFilterLockBody.$2['error'],
      'A valid JSON request body is required',
    );
    final lockedFilters = await filterLockRequest(
      'GET',
      '/api/v1/filter-lock/filters',
    );
    expect(lockedFilters.$1, 423);
    expect(lockedFilters.$2['errorKey'], 'filterLockHiddenCategoriesPrompt');
    final invalidUnlock = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'unlock', 'currentPassword': 'wrong-password'},
    );
    expect(invalidUnlock.$1, 401);
    final unlockFilter = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'unlock', 'currentPassword': 'safe-pass-1'},
    );
    expect(unlockFilter.$1, HttpStatus.ok);
    expect(unlockFilter.$2['unlocked'], isTrue);
    final changeFilterPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {
        'action': 'changePassword',
        'currentPassword': 'safe-pass-1',
        'newPassword': 'safe-pass-2',
      },
    );
    expect(changeFilterPassword.$1, HttpStatus.ok);
    final unlockWithOldFilterPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'unlock', 'currentPassword': 'safe-pass-1'},
    );
    expect(unlockWithOldFilterPassword.$1, HttpStatus.unauthorized);
    final unlockWithNewFilterPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'unlock', 'currentPassword': 'safe-pass-2'},
    );
    expect(unlockWithNewFilterPassword.$1, HttpStatus.ok);
    final updateProtectedFilters = await filterLockRequest(
      'PUT',
      '/api/v1/filter-lock/filters',
      {
        'filterCategoriesList': 'adult,xxx',
        'filterChannelsList': 'restricted',
        'restrictionsActive': true,
      },
    );
    expect(updateProtectedFilters.$1, HttpStatus.ok);
    expect(updateProtectedFilters.$2, {
      'filterCategoriesList': 'adult,xxx',
      'filterChannelsList': 'restricted',
      'restrictionsActive': true,
    });
    final updateSingleProtectedFilter = await filterLockRequest(
      'PUT',
      '/api/v1/filter-lock/filters',
      {'filterCategoriesList': 'adult-only'},
    );
    expect(updateSingleProtectedFilter.$1, HttpStatus.ok);
    expect(updateSingleProtectedFilter.$2, {
      'filterCategoriesList': 'adult-only',
      'filterChannelsList': 'restricted',
      'restrictionsActive': true,
    });
    final invalidProtectedFilter = await filterLockRequest(
      'PUT',
      '/api/v1/filter-lock/filters',
      {'restrictionsActive': 'yes'},
    );
    expect(invalidProtectedFilter.$1, HttpStatus.badRequest);
    expect(invalidProtectedFilter.$2, {
      'error': 'restrictionsActive must be a boolean',
    });
    final lockFilter = await filterLockRequest('POST', '/api/v1/filter-lock', {
      'action': 'lock',
    });
    expect(lockFilter.$1, HttpStatus.ok);
    expect(lockFilter.$2['unlocked'], isFalse);
    final clearFilterPasswordWithWrongPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {
        'action': 'clearPassword',
        'currentPassword': 'incorrect-password',
      },
    );
    expect(clearFilterPasswordWithWrongPassword.$1, HttpStatus.unauthorized);
    final clearFilterPassword = await filterLockRequest(
      'POST',
      '/api/v1/filter-lock',
      {'action': 'clearPassword', 'currentPassword': 'safe-pass-2'},
    );
    expect(clearFilterPassword.$1, HttpStatus.ok);
    expect(clearFilterPassword.$2['passwordConfigured'], isFalse);

    final sql = database!.connection;
    sql.execute(
      "INSERT INTO Account (id, accountName, serverPortalUrl) "
      "VALUES (777, 'cache-test', 'https://portal.example.test')",
    );
    sql.execute(
      "INSERT INTO Category (id, categoryId, accountId) "
      "VALUES (7770, 'provider-category', '777')",
    );
    sql.execute(
      "INSERT INTO Channel (channelId, categoryId, name) "
      "VALUES ('provider-channel', '7770', 'Cached channel')",
    );
    sql.execute(
      "INSERT INTO Account (id, accountName) VALUES (778, 'other-cache-test')",
    );
    sql.execute(
      "INSERT INTO Category (id, categoryId, accountId) "
      "VALUES (7771, 'provider-category', '778')",
    );
    sql.execute(
      "INSERT INTO Channel (channelId, categoryId, name) "
      "VALUES ('other-provider-channel', '7771', 'Other account channel')",
    );
    sql.execute(
      "INSERT INTO SeriesEpisode (accountId, channelId) "
      "VALUES ('777', 'episode-1')",
    );
    final missingCacheAccount = await filterLockRequest(
      'DELETE',
      '/api/v1/cache?accountId=missing',
    );
    expect(missingCacheAccount.$1, HttpStatus.notFound);
    expect(missingCacheAccount.$2['error'], 'Account not found');
    final clearAccountCache = await filterLockRequest(
      'DELETE',
      '/api/v1/cache?accountId=777',
    );
    expect(clearAccountCache.$1, HttpStatus.ok);
    expect(
      sql.query("SELECT id FROM Category WHERE accountId = '777'"),
      isEmpty,
    );
    expect(
      sql.query("SELECT id FROM Channel WHERE categoryId = '7770'"),
      isEmpty,
    );
    expect(
      sql.query("SELECT id FROM Channel WHERE categoryId = '7771'"),
      hasLength(1),
    );
    expect(
      sql.query("SELECT id FROM SeriesEpisode WHERE accountId = '777'"),
      isEmpty,
    );
    expect(
      sql
          .query('SELECT serverPortalUrl FROM Account WHERE id = 777')
          .single['serverPortalUrl'],
      '',
    );
    sql.execute('DELETE FROM Account WHERE id = 777');
    sql.execute("DELETE FROM Channel WHERE categoryId = '7771'");
    sql.execute('DELETE FROM Category WHERE id = 7771');
    sql.execute('DELETE FROM Account WHERE id = 778');
    sql.execute(
      'INSERT INTO SeriesWatchState (accountId, mode, seriesId) '
      "VALUES ('runtime-account', 'xtreme_api', 'series-1')",
    );
    sql.execute(
      'INSERT INTO SeriesWatchingNowSnapshot (accountId, seriesId) '
      "VALUES ('runtime-account', 'series-1')",
    );
    sql.execute(
      'INSERT INTO VodWatchState (accountId, vodId) '
      "VALUES ('runtime-account', 'vod-1')",
    );
    final clearHistoryRequest = await client.deleteUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/watching-now/history'),
    );
    clearHistoryRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final clearHistoryResponse = await clearHistoryRequest.close();
    expect(clearHistoryResponse.statusCode, HttpStatus.ok);
    expect(sql.query('SELECT id FROM SeriesWatchState'), isEmpty);
    expect(sql.query('SELECT id FROM SeriesWatchingNowSnapshot'), isEmpty);
    expect(sql.query('SELECT id FROM VodWatchState'), isEmpty);

    final directPlaybackUri = Uri.parse('${runtime.localBaseUrl}/player')
        .replace(
          queryParameters: {
            'mode': 'itv',
            'url': 'https://media.example.test/live/channel.m3u8',
            'name': 'Runtime direct channel',
            'logo': 'https://media.example.test/channel.png',
          },
        );
    final directPlaybackResponse = await (await client.getUrl(
      directPlaybackUri,
    )).close();
    expect(directPlaybackResponse.statusCode, HttpStatus.ok);
    final directPlaybackJson = jsonDecode(
      await directPlaybackResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(
      directPlaybackJson['url'],
      'https://media.example.test/live/channel.m3u8',
    );
    expect(directPlaybackJson['strategyHint'], 'NATIVE');
    expect(directPlaybackJson['title'], 'Runtime direct channel');
    expect(directPlaybackJson['channel'], {
      'channelId': '',
      'name': 'Runtime direct channel',
      'logo': 'https://media.example.test/channel.png',
      'season': '',
      'episodeNum': '',
    });

    final remoteHealth = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/remote-sync/health'),
    )).close();
    expect(remoteHealth.statusCode, 200);
    expect(jsonDecode(await remoteHealth.transform(utf8.decoder).join()), {
      'status': 'ok',
    });

    final remoteRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/remote-sync/request'),
    );
    remoteRequest.headers.contentType = ContentType.json;
    remoteRequest.write(
      jsonEncode({
        'direction': 'EXPORT_TO_REMOTE',
        'verificationCode': 'AAAAAAAAAAAAAAAAAAAAAA',
        'requesterName': 'Runtime peer',
        'syncConfiguration': false,
        'archiveTransfer': true,
        'encryptedTransfer': true,
      }),
    );
    final pendingRemote = await remoteRequest.close();
    expect(pendingRemote.statusCode, 200);
    final pendingRemoteState =
        jsonDecode(await pendingRemote.transform(utf8.decoder).join()) as Map;
    expect(pendingRemoteState['status'], 'PENDING_APPROVAL');
    final sessionId = '${pendingRemoteState['sessionId']}';

    final incomingRemoteRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/remote-sync?view=incoming'),
    );
    incomingRemoteRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final incomingRemote = await incomingRemoteRequest.close();
    expect(incomingRemote.statusCode, 200);
    final incomingRemoteJson =
        jsonDecode(await incomingRemote.transform(utf8.decoder).join()) as Map;
    expect(incomingRemoteJson['approval']['sessionId'], sessionId);
    expect(incomingRemoteJson['approval']['message'], contains('Runtime peer'));

    final directRemoteApi = UiptvApiClient(
      baseUrl: 'http://unused.invalid',
      bearerToken: 'unused',
      remoteSyncService: runtime.remoteSync,
      epgService: runtime.epg,
    );
    addTearDown(directRemoteApi.close);
    final directIncoming = await directRemoteApi.remoteSyncStatus(
      incoming: true,
    );
    expect(directIncoming['approval']['sessionId'], sessionId);

    final decideRemoteRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/remote-sync'),
    );
    decideRemoteRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    decideRemoteRequest.headers.contentType = ContentType.json;
    decideRemoteRequest.write(
      jsonEncode({
        'action': 'decision',
        'sessionId': sessionId,
        'approved': false,
      }),
    );
    final decidedRemote = await decideRemoteRequest.close();
    expect(decidedRemote.statusCode, 200);

    final rejectedRemote = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/remote-sync/status?sessionId=$sessionId',
      ),
    );
    rejectedRemote.headers.set(
      'X-UIPTV-Remote-Sync-Secret',
      'AAAAAAAAAAAAAAAAAAAAAA',
    );
    final rejectedRemoteResponse = await rejectedRemote.close();
    expect(rejectedRemoteResponse.statusCode, 200);
    expect(
      (jsonDecode(await rejectedRemoteResponse.transform(utf8.decoder).join())
          as Map)['status'],
      'REJECTED',
    );

    final runningRuntime = runtime!;
    const importSecret = 'BBBBBBBBBBBBBBBBBBBBBB';
    final incomingImportRequest = await client.postUrl(
      Uri.parse('${runningRuntime.localBaseUrl}/remote-sync/request'),
    );
    incomingImportRequest.headers.contentType = ContentType.json;
    incomingImportRequest.write(
      jsonEncode({
        'direction': 'IMPORT_FROM_REMOTE',
        'verificationCode': importSecret,
        'requesterName': 'Java import compatibility',
        'syncConfiguration': true,
        'archiveTransfer': true,
        'encryptedTransfer': true,
      }),
    );
    final incomingImport = await incomingImportRequest.close();
    expect(incomingImport.statusCode, HttpStatus.ok);
    final incomingImportState =
        jsonDecode(await incomingImport.transform(utf8.decoder).join()) as Map;
    expect(incomingImportState['status'], 'PENDING_APPROVAL');
    final incomingImportSessionId = '${incomingImportState['sessionId']}';
    expect(
      runningRuntime.remoteSync.decide(
        sessionId: incomingImportSessionId,
        approved: true,
      ),
      isTrue,
    );

    Future<Map<String, dynamic>> readImportState() async {
      final statusRequest = await client.getUrl(
        Uri.parse(
          '${runningRuntime.localBaseUrl}/remote-sync/status'
          '?sessionId=$incomingImportSessionId',
        ),
      );
      statusRequest.headers.set(
        'X-UIPTV-Remote-Sync-Secret',
        importSecret,
      );
      final statusResponse = await statusRequest.close();
      expect(statusResponse.statusCode, HttpStatus.ok);
      return Map<String, dynamic>.from(
        jsonDecode(await statusResponse.transform(utf8.decoder).join()) as Map,
      );
    }

    var incomingImportStatus = await readImportState();
    for (var attempt = 0;
        incomingImportStatus['status'] != 'READY_FOR_DOWNLOAD' && attempt < 100;
        attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      incomingImportStatus = await readImportState();
    }
    expect(incomingImportStatus['status'], 'READY_FOR_DOWNLOAD');
    final incomingDownloadRequest = await client.getUrl(
      Uri.parse(
        '${runningRuntime.localBaseUrl}/remote-sync/download'
        '?sessionId=$incomingImportSessionId',
      ),
    );
    incomingDownloadRequest.headers.set(
      'X-UIPTV-Remote-Sync-Secret',
      importSecret,
    );
    final incomingDownload = await incomingDownloadRequest.close();
    expect(incomingDownload.statusCode, HttpStatus.ok);
    final encryptedSnapshot = await incomingDownload
        .fold<BytesBuilder>(BytesBuilder(copy: false), (bytes, chunk) {
          bytes.add(chunk);
          return bytes;
        })
        .then((bytes) => bytes.takeBytes());
    expect(utf8.decode(encryptedSnapshot.sublist(0, 8)), 'UIPTVRS2');
    final encryptedSnapshotFile = File('${directory.path}/remote-transfer.bin')
      ..writeAsBytesSync(encryptedSnapshot);
    final decryptedSnapshotFile = File('${directory.path}/remote-transfer.zip');
    await RemoteSyncTransferCipher.decrypt(
      encrypted: encryptedSnapshotFile,
      decrypted: decryptedSnapshotFile,
      transferSecret: importSecret,
      sessionId: incomingImportSessionId,
    );
    expect(
      decryptedSnapshotFile.readAsBytesSync().take(2).toList(),
      [0x50, 0x4b],
    );

    final unauthorizedMismatchedComplete = await client.postUrl(
      Uri.parse(
        '${runningRuntime.localBaseUrl}/remote-sync/complete'
        '?sessionId=$incomingImportSessionId',
      ),
    );
    unauthorizedMismatchedComplete.headers.set(
      'X-UIPTV-Remote-Sync-Secret',
      importSecret,
    );
    unauthorizedMismatchedComplete.headers.contentType = ContentType.json;
    unauthorizedMismatchedComplete.write(
      jsonEncode({
        'sessionId': sessionId,
        'success': true,
        'message': 'must not complete another session',
      }),
    );
    final mismatchedCompleteResponse =
        await unauthorizedMismatchedComplete.close();
    expect(mismatchedCompleteResponse.statusCode, HttpStatus.badRequest);
    expect((await readImportState())['status'], 'READY_FOR_DOWNLOAD');

    final javaCompatibleComplete = await client.postUrl(
      Uri.parse('${runningRuntime.localBaseUrl}/remote-sync/complete'),
    );
    javaCompatibleComplete.headers.set(
      'X-UIPTV-Remote-Sync-Secret',
      importSecret,
    );
    javaCompatibleComplete.headers.contentType = ContentType.json;
    javaCompatibleComplete.write(
      jsonEncode({
        'sessionId': incomingImportSessionId,
        'success': true,
        'message': 'Remote database sync completed.',
      }),
    );
    final completedImport = await javaCompatibleComplete.close();
    expect(completedImport.statusCode, HttpStatus.ok);
    expect((await readImportState())['status'], 'COMPLETED');

    final unauthorized = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/health'),
    )).close();
    expect(unauthorized.statusCode, 401);

    final spa = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/'),
    )).close();
    expect(spa.statusCode, 200);
    expect(spa.headers.contentType?.mimeType, 'text/html');
    expect(await spa.transform(utf8.decoder).join(), contains('<html'));

    final legacyConfig = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/config'),
    )).close();
    expect(legacyConfig.statusCode, 200);
    final legacyConfigJson =
        jsonDecode(await legacyConfig.transform(utf8.decoder).join()) as Map;
    expect(legacyConfigJson, contains('themeMode'));
    expect(legacyConfigJson, isNot(contains('globalEpgSource')));

    final apiConfigRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/config'),
    );
    apiConfigRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiConfig = await apiConfigRequest.close();
    expect(apiConfig.statusCode, 200);
    expect(
      jsonDecode(await apiConfig.transform(utf8.decoder).join())['themeMode'],
      'light',
    );

    final accountsRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/accounts'),
    );
    accountsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final accounts = await accountsRequest.close();
    expect(accounts.statusCode, 200);
    expect(jsonDecode(await accounts.transform(utf8.decoder).join()), isEmpty);

    final createAccountRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/accounts'),
    );
    createAccountRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    createAccountRequest.headers.contentType = ContentType.json;
    createAccountRequest.write(
      jsonEncode({
        'accountName': 'runtime-catalog',
        'type': 'M3U8_URL',
        'm3u8Path': 'https://playlist.test/runtime.m3u',
      }),
    );
    final createdAccount = await createAccountRequest.close();
    expect(createdAccount.statusCode, 201);
    final accountId =
        (jsonDecode(await createdAccount.transform(utf8.decoder).join())
                as Map)['dbId']
            as String;
    final recentSnapshot = {
      'accountName': 'runtime-catalog',
      'accountAction': 'itv',
      'categoryTitle': 'News',
      'channelId': 'provider-recent-channel',
      'channelName': 'Recent station',
      'logo': 'https://provider.test/logo.png',
      'cmd': 'https://provider.test/private/stream-token',
      'serverPortalUrl': 'https://provider.test/private',
      'categoryId': 'provider-category',
      'channelJson': '{"channelId":"provider-recent-channel"}',
    };
    database.connection.execute(
      'INSERT INTO BookmarkPlayHistory(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'runtime-catalog',
        'itv',
        'provider-recent-channel',
        2,
        1700000000,
        jsonEncode(recentSnapshot),
      ],
    );
    final recentListRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmarks/recent'),
    );
    recentListRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final recentResponse = await recentListRequest.close();
    expect(recentResponse.statusCode, HttpStatus.ok);
    final recentJson =
        jsonDecode(await recentResponse.transform(utf8.decoder).join()) as Map;
    expect(recentJson['count'], 1);
    expect(recentJson['items'], [
      {
        'dbId': 'recent:1',
        'categoryId': 'provider-category',
        'channelName': 'Recent station',
        'categoryTitle': 'News',
        'accountName': 'runtime-catalog',
        'logo': 'https://provider.test/logo.png',
        'isBookmarked': false,
        'playable': true,
        'mode': 'itv',
      },
    ]);
    expect(jsonEncode(recentJson), isNot(contains('private/stream-token')));
    expect(jsonEncode(recentJson), isNot(contains('provider.test/private')));
    final removeRecentRequest = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmarks/recent?bookmarkId=recent%3A1',
      ),
    );
    removeRecentRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final removedRecent = await removeRecentRequest.close();
    expect(removedRecent.statusCode, HttpStatus.ok);
    final removeMissingRecentRequest = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmarks/recent?bookmarkId=recent%3A1',
      ),
    );
    removeMissingRecentRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final missingRecent = await removeMissingRecentRequest.close();
    expect(missingRecent.statusCode, HttpStatus.notFound);
    final invalidRecentMethod = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmarks/recent'),
    );
    invalidRecentMethod.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final methodNotAllowed = await invalidRecentMethod.close();
    expect(methodNotAllowed.statusCode, HttpStatus.methodNotAllowed);
    expect(
      methodNotAllowed.headers.value(HttpHeaders.allowHeader),
      'GET,DELETE',
    );
    database.connection.execute(
      'INSERT INTO BookmarkPlayHistory(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'runtime-catalog',
        'itv',
        'provider-recent-channel',
        2,
        1700000000,
        jsonEncode(recentSnapshot),
      ],
    );
    final clearRecentRequest = await client.deleteUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmarks/recent'),
    );
    clearRecentRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final clearedRecent = await clearRecentRequest.close();
    expect(clearedRecent.statusCode, HttpStatus.ok);
    expect(
      database.connection.query('SELECT id FROM BookmarkPlayHistory'),
      isEmpty,
    );
    database.connection.execute(
      'INSERT INTO BookmarkCategory(name) VALUES (?)',
      ['Primary'],
    );
    final primaryBookmarkCategoryId =
        '${database.connection.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.connection.execute(
      'INSERT INTO BookmarkCategory(name) VALUES (?)',
      ['Secondary'],
    );
    final secondaryBookmarkCategoryId =
        '${database.connection.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.connection.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, serverPortalUrl, categoryId, accountAction) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'runtime-catalog',
        'News',
        'saved-provider-1',
        'Saved One',
        'one.png',
        'https://provider.test/private/one',
        'https://provider.test/private',
        primaryBookmarkCategoryId,
        'itv',
      ],
    );
    final savedOneId =
        '${database.connection.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.connection.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, serverPortalUrl, categoryId, accountAction) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'runtime-catalog',
        'News',
        'saved-provider-2',
        'Saved Two',
        'two.png',
        'https://provider.test/private/two',
        'https://provider.test/private',
        primaryBookmarkCategoryId,
        'itv',
      ],
    );
    final savedTwoId =
        '${database.connection.query('SELECT last_insert_rowid() AS id').single['id']}';
    database.connection.execute(
      'INSERT INTO BookmarkOrder(bookmark_db_id, category_id, display_order) VALUES (?, ?, ?)',
      [savedTwoId, primaryBookmarkCategoryId, 1],
    );
    final savedBookmarksRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmarks?offset=0&limit=1&categoryId=$primaryBookmarkCategoryId',
      ),
    );
    savedBookmarksRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final savedBookmarksResponse = await savedBookmarksRequest.close();
    expect(savedBookmarksResponse.statusCode, HttpStatus.ok);
    final savedBookmarksJson = jsonDecode(
      await savedBookmarksResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(savedBookmarksJson['offset'], 0);
    expect(savedBookmarksJson['limit'], 1);
    expect(savedBookmarksJson['hasMore'], isTrue);
    expect(savedBookmarksJson['items'], [
      {
        'dbId': savedTwoId,
        'categoryId': primaryBookmarkCategoryId,
        'channelName': 'Saved Two',
        'categoryTitle': 'News',
        'accountName': 'runtime-catalog',
        'logo': 'two.png',
        'isBookmarked': true,
        'playable': true,
        'mode': 'itv',
      },
    ]);
    expect(jsonEncode(savedBookmarksJson), isNot(contains('private')));
    final moveSavedBookmarkRequest = await client.patchUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmarks'),
    );
    moveSavedBookmarkRequest.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer runtime-test-token')
      ..contentType = ContentType.json;
    moveSavedBookmarkRequest.write(
      jsonEncode({
        'bookmarkId': savedTwoId,
        'categoryId': secondaryBookmarkCategoryId,
      }),
    );
    final movedSavedBookmark = await moveSavedBookmarkRequest.close();
    expect(movedSavedBookmark.statusCode, HttpStatus.ok);
    expect(
      database.connection.query(
        'SELECT categoryId FROM Bookmark WHERE id = ?',
        [int.parse(savedTwoId)],
      ).single['categoryId'],
      secondaryBookmarkCategoryId,
    );
    final deleteSavedBookmarkRequest = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmarks?bookmarkId=$savedTwoId',
      ),
    );
    deleteSavedBookmarkRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final deletedSavedBookmark = await deleteSavedBookmarkRequest.close();
    expect(deletedSavedBookmark.statusCode, HttpStatus.ok);
    expect(
      database.connection.query('SELECT id FROM Bookmark WHERE id = ?', [
        int.parse(savedTwoId),
      ]),
      isEmpty,
    );
    expect(
      database.connection.query(
        'SELECT id FROM BookmarkOrder WHERE bookmark_db_id = ?',
        [savedTwoId],
      ),
      isEmpty,
    );
    expect(
      database.connection.query('SELECT id FROM Bookmark WHERE id = ?', [
        int.parse(savedOneId),
      ]),
      hasLength(1),
    );
    final deleteSavedOneRequest = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmarks?bookmarkId=$savedOneId',
      ),
    );
    deleteSavedOneRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    expect((await deleteSavedOneRequest.close()).statusCode, HttpStatus.ok);
    database.connection.execute(
      'DELETE FROM BookmarkCategory WHERE id IN (?, ?)',
      [
        int.parse(primaryBookmarkCategoryId),
        int.parse(secondaryBookmarkCategoryId),
      ],
    );
    final bookmarkCategoryListRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmark-categories'),
    );
    bookmarkCategoryListRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final bookmarkCategoryList = await bookmarkCategoryListRequest.close();
    expect(bookmarkCategoryList.statusCode, HttpStatus.ok);
    final initialBookmarkCategories = jsonDecode(
      await bookmarkCategoryList.transform(utf8.decoder).join(),
    ) as List;
    final addBookmarkCategoryRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmark-categories'),
    );
    addBookmarkCategoryRequest.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer runtime-test-token')
      ..contentType = ContentType.json;
    addBookmarkCategoryRequest.write(jsonEncode({'name': ' Runtime list '}));
    final addedBookmarkCategory = await addBookmarkCategoryRequest.close();
    expect(addedBookmarkCategory.statusCode, HttpStatus.created);
    expect(
      jsonDecode(await addedBookmarkCategory.transform(utf8.decoder).join()),
      {'status': 'created'},
    );
    final bookmarkCategoriesAfterAddRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmark-categories'),
    );
    bookmarkCategoriesAfterAddRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final bookmarkCategoriesAfterAdd = await bookmarkCategoriesAfterAddRequest
        .close();
    final bookmarkCategoriesAfterAddJson = jsonDecode(
      await bookmarkCategoriesAfterAdd.transform(utf8.decoder).join(),
    ) as List;
    expect(
      bookmarkCategoriesAfterAddJson,
      hasLength(initialBookmarkCategories.length + 1),
    );
    final newBookmarkCategory = bookmarkCategoriesAfterAddJson
        .cast<Map>()
        .singleWhere((item) => item['name'] == 'Runtime list');
    final bookmarkCategoryId = '${newBookmarkCategory['id']}';
    final removeBookmarkCategoryRequest = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/bookmark-categories?categoryId=$bookmarkCategoryId',
      ),
    );
    removeBookmarkCategoryRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final removedBookmarkCategory = await removeBookmarkCategoryRequest.close();
    expect(removedBookmarkCategory.statusCode, HttpStatus.ok);
    expect(
      jsonDecode(await removedBookmarkCategory.transform(utf8.decoder).join()),
      {'status': 'deleted'},
    );
    final translationsRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/translations?keys=bookmarkRecent,autoAll',
      ),
    );
    translationsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final translations = await translationsRequest.close();
    expect(translations.statusCode, HttpStatus.ok);
    expect(jsonDecode(await translations.transform(utf8.decoder).join()), {
      'bookmarkRecent': 'Recent',
      'autoAll': 'All',
    });
    final bingeSessionRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/bingeWatchSession'),
    );
    bingeSessionRequest.headers.contentType = ContentType.json;
    bingeSessionRequest.write(
      jsonEncode({
        'accountId': accountId,
        'categoryId': '1',
        'seriesId': 'runtime-series',
        'season': '1',
        'episodes': [
          jsonEncode({
            'channelId': 'runtime-episode',
            'name': 'Runtime Episode',
            'season': '1',
            'episodeNum': '1',
            'cmd': 'https://provider.test/runtime-episode.ts',
          }),
        ],
      }),
    );
    final bingeSession = await bingeSessionRequest.close();
    expect(bingeSession.statusCode, 200);
    final bingeSessionJson =
        jsonDecode(await bingeSession.transform(utf8.decoder).join()) as Map;
    expect(bingeSessionJson['status'], 'ok');
    final bingeToken = '${bingeSessionJson['token']}';
    final bingePlayerResponse = await (await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/player/bingewatch?bingeWatchToken=$bingeToken&accountId=$accountId&episodeId=runtime-episode',
      ),
    )).close();
    expect(bingePlayerResponse.statusCode, HttpStatus.ok);
    final bingePlayer = jsonDecode(
      await bingePlayerResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(bingePlayer['url'], startsWith('http://127.0.0.1:'));
    expect(bingePlayer['url'], contains('/provider-playback/'));
    expect(bingePlayer['url'], isNot(contains('provider.test')));
    expect(bingePlayer['mode'], 'series');
    expect(bingePlayer['channel']['channelId'], 'runtime-episode');
    expect(bingePlayer['channel']['name'], 'Runtime Episode');
    final versionedBingeSessionRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/series/binge-watch'),
    );
    versionedBingeSessionRequest.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer runtime-test-token')
      ..contentType = ContentType.json;
    versionedBingeSessionRequest.write(
      jsonEncode({
        'accountId': accountId,
        'categoryId': '1',
        'seriesId': 'runtime-series',
        'season': '1',
        'episodes': [
          jsonEncode({
            'channelId': 'runtime-episode-v2',
            'name': 'Runtime Episode Two',
            'season': '1',
            'episodeNum': '2',
            'cmd': 'https://provider.test/runtime-episode-v2.ts',
          }),
        ],
      }),
    );
    final versionedBingeSession = await versionedBingeSessionRequest.close();
    expect(versionedBingeSession.statusCode, HttpStatus.ok);
    final versionedBingeSessionJson = jsonDecode(
      await versionedBingeSession.transform(utf8.decoder).join(),
    ) as Map;
    expect(versionedBingeSessionJson['status'], 'ok');
    final bingePlaylist = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/bingewatch.m3u8?token=$bingeToken'),
    )).close();
    expect(bingePlaylist.statusCode, 200);
    expect(
      await bingePlaylist.transform(utf8.decoder).join(),
      contains('Season 1 - Episode 1'),
    );
    final bingeEntryRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/bingwatch?token=$bingeToken&episodeId=runtime-episode',
      ),
    );
    bingeEntryRequest.followRedirects = false;
    final bingeEntry = await bingeEntryRequest.close();
    expect(bingeEntry.statusCode, HttpStatus.temporaryRedirect);
    expect(
      bingeEntry.headers.value(HttpHeaders.locationHeader),
      startsWith('http://127.0.0.1:'),
    );
    expect(
      bingeEntry.headers.value(HttpHeaders.locationHeader),
      contains('/provider-playback/'),
    );
    final guideStart = DateTime.now().toUtc().subtract(
      const Duration(minutes: 5),
    );
    final guideStop = guideStart.add(const Duration(hours: 1));
    String xmltvTime(DateTime value) {
      String two(int field) => field.toString().padLeft(2, '0');
      final utc = value.toUtc();
      return '${utc.year}${two(utc.month)}${two(utc.day)}'
          '${two(utc.hour)}${two(utc.minute)}${two(utc.second)} +0000';
    }

    final guideFile = File('${directory.path}/runtime-guide.xml')
      ..writeAsStringSync(
        '<tv><channel id="runtime-channel"><display-name>Runtime Channel</display-name></channel>'
        '<programme channel="runtime-channel" start="${xmltvTime(guideStart)}" '
        'stop="${xmltvTime(guideStop)}"><title>Runtime News</title>'
        '<desc>Live guide details</desc></programme></tv>',
      );
    expect(settings.save({'epgEnabled': true}), 200);
    final accountStore = SqliteDesktopApiAccountStore(
      database: database.connection,
    );
    accountStore.update(accountId, {'epg': guideFile.path});
    database.connection.execute(
      'INSERT INTO Category(categoryId, accountId, accountType, title, alias) '
      'VALUES (?, ?, ?, ?, ?)',
      ['provider-runtime-category', accountId, 'itv', 'Runtime News', 'News'],
    );
    database.connection.execute(
      'INSERT INTO Channel(channelId, categoryId, name, cmd, extraJson) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        'provider-runtime-channel',
        '1',
        'Runtime Channel',
        'https://provider.test/runtime.m3u8',
        jsonEncode({'tvg-id': 'runtime-channel'}),
      ],
    );
    final localChannelId =
        '${database.connection.query('SELECT id FROM Channel ORDER BY id DESC LIMIT 1').single['id']}';
    final cachedPlaybackRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/player?mode=itv&accountId=$accountId&categoryId=1&channelId=$localChannelId&output=native',
      ),
    );
    cachedPlaybackRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final cachedPlayback = await cachedPlaybackRequest.close();
    expect(cachedPlayback.statusCode, HttpStatus.ok);
    final cachedPlaybackJson =
        jsonDecode(await cachedPlayback.transform(utf8.decoder).join()) as Map;
    expect(cachedPlaybackJson['url'], startsWith('http://127.0.0.1:'));
    expect(cachedPlaybackJson['url'], contains('/provider-playback/'));
    expect(cachedPlaybackJson['url'], isNot(contains('provider.test')));
    expect(cachedPlaybackJson['mode'], 'itv');
    final directCachedPlayback = await directApi.resolveLivePlayback(
      accountId: accountId,
      categoryDbId: '1',
      channelDbId: localChannelId,
    );
    expect(directCachedPlayback['url'], startsWith('http://127.0.0.1:'));
    expect(directCachedPlayback['url'], contains('/provider-playback/'));
    expect(directCachedPlayback['url'], isNot(contains('provider.test')));
    expect(
      cachedPlaybackJson['channel']['channelId'],
      'provider-runtime-channel',
    );
    final runtimeAccountStore = SqliteDesktopApiAccountStore(
      database: database.connection,
    );
    runtimeAccountStore.update(accountId, {'cacheEnabled': false});
    final uncachedPlaybackRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/player?mode=itv&accountId=$accountId&categoryId=1&channelId=$localChannelId&output=native',
      ),
    );
    uncachedPlaybackRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final uncachedPlayback = await uncachedPlaybackRequest.close();
    expect(uncachedPlayback.statusCode, HttpStatus.notImplemented);
    runtimeAccountStore.update(accountId, {'cacheEnabled': true});
    database.connection.execute(
      'INSERT INTO VodChannel(channelId, categoryId, accountId, name, cmd) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        'provider-runtime-vod',
        'provider-vod-category',
        accountId,
        'Runtime Movie',
        'http://${mediaServer.address.address}:${mediaServer.port}/runtime-movie',
      ],
    );
    final cachedVodPlaybackRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/player/vod?mode=vod&accountId=$accountId&categoryId=provider-vod-category&channelId=provider-runtime-vod',
      ),
    );
    final cachedVodPlayback = await cachedVodPlaybackRequest.close();
    expect(cachedVodPlayback.statusCode, HttpStatus.ok);
    final cachedVodPlaybackJson = jsonDecode(
      await cachedVodPlayback.transform(utf8.decoder).join(),
    ) as Map;
    expect(cachedVodPlaybackJson['url'], startsWith('http://127.0.0.1:'));
    expect(cachedVodPlaybackJson['url'], contains('/provider-playback/'));
    expect(cachedVodPlaybackJson['url'], isNot(contains('provider.test')));
    expect(cachedVodPlaybackJson['mode'], 'vod');
    expect(cachedVodPlaybackJson['channel']['name'], 'Runtime Movie');
    expect(cachedVodPlaybackJson['mediaInfo']['strategy'], 'native');
    expect(cachedVodPlaybackJson['mediaInfo']['formatName'], 'mp4');
    expect(cachedVodPlaybackJson['mediaInfo']['videoCodec'], 'avc1.4d401f');
    expect(cachedVodPlaybackJson['mediaInfo']['audioCodec'], 'mp4a.40.2');
    expect(cachedVodPlaybackJson['mediaInfo']['durationMs'], 0);
    expect(mediaProbeRequests, hasLength(1));
    expect(
      mediaProbeRequests.single.headers.value(HttpHeaders.rangeHeader),
      'bytes=0-2047',
    );
    final nativeVodPlaybackRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/player?mode=vod&accountId=$accountId&categoryId=provider-vod-category&channelId=provider-runtime-vod&output=native',
      ),
    );
    nativeVodPlaybackRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final nativeVodPlayback = await nativeVodPlaybackRequest.close();
    final nativeVodPlaybackJson = jsonDecode(
      await nativeVodPlayback.transform(utf8.decoder).join(),
    ) as Map;
    expect(nativeVodPlayback.statusCode, HttpStatus.ok);
    expect(nativeVodPlaybackJson.containsKey('mediaInfo'), isFalse);
    final playerGuideRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/epg/player?accountId=$accountId&categoryId=1&channelId=$localChannelId&details=1',
      ),
    );
    playerGuideRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final playerGuideResponse = await playerGuideRequest.close();
    expect(playerGuideResponse.statusCode, 200);
    final playerGuideJson = jsonDecode(
      await playerGuideResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(playerGuideResponse.headers.value('cache-control'), 'no-store');
    expect((playerGuideJson['now'] as Map)['title'], 'Runtime News');
    expect(playerGuideJson['programmes'], hasLength(1));
    final directPlayerGuide = await directRemoteApi.playerGuide(
      accountId: accountId,
      categoryId: '1',
      channelId: localChannelId,
    );
    expect((directPlayerGuide['now'] as Map)['title'], 'Runtime News');
    final liveGuideResponse = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/liveGuide?accountId=$accountId'),
    )).close();
    expect(liveGuideResponse.statusCode, 200);
    expect(liveGuideResponse.headers.value('cache-control'), 'no-store');
    final liveGuideRows = jsonDecode(
      await liveGuideResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(liveGuideRows, hasLength(1));
    expect(liveGuideRows.single['channel']['dbId'], localChannelId);
    final createCachedBookmarkRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/bookmarks'),
    );
    createCachedBookmarkRequest.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer runtime-test-token')
      ..contentType = ContentType.json;
    createCachedBookmarkRequest.write(
      jsonEncode({
        'accountId': accountId,
        'categoryId': '1',
        'channelId': localChannelId,
      }),
    );
    final createdCachedBookmark = await createCachedBookmarkRequest.close();
    expect(createdCachedBookmark.statusCode, HttpStatus.ok);
    final createCachedBookmarkJson = jsonDecode(
      await createdCachedBookmark.transform(utf8.decoder).join(),
    ) as Map;
    expect(createCachedBookmarkJson['status'], 'saved');
    final bookmarkId = '${createCachedBookmarkJson['bookmarkId']}';
    expect(
      database.connection.query('SELECT channelId FROM Bookmark WHERE id = ?', [
        int.parse(bookmarkId),
      ]).single['channelId'],
      'provider-runtime-channel',
    );

    final legacyBookmarksResponse = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/bookmarks'),
    )).close();
    expect(legacyBookmarksResponse.statusCode, 200);
    final legacyBookmarks = jsonDecode(
      await legacyBookmarksResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(legacyBookmarks, hasLength(1));
    expect(legacyBookmarks.single['dbId'], bookmarkId);
    expect(legacyBookmarks.single['channelName'], 'Runtime Channel');

    final saveLegacyBookmark = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/bookmarks'),
    );
    saveLegacyBookmark.headers.contentType = ContentType.json;
    saveLegacyBookmark.write(
      jsonEncode({
        'accountId': accountId,
        'categoryId': '1',
        'mode': 'itv',
        'channelId': 'provider-runtime-channel-2',
        'name': 'Runtime Channel Two',
        'cmd': 'https://provider.test/runtime-2.m3u8',
      }),
    );
    final savedLegacyBookmark = await saveLegacyBookmark.close();
    expect(savedLegacyBookmark.statusCode, 200);
    final savedLegacyBookmarkJson = jsonDecode(
      await savedLegacyBookmark.transform(utf8.decoder).join(),
    ) as Map;
    expect(savedLegacyBookmarkJson['action'], 'saved');
    final legacyBookmarkId = '${savedLegacyBookmarkJson['bookmarkId']}';
    expect(
      database.connection.query('SELECT channelId FROM Bookmark WHERE id = ?', [
        int.parse(legacyBookmarkId),
      ]).single['channelId'],
      'provider-runtime-channel-2',
    );
    final deleteLegacyBookmark = await client.deleteUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/bookmarks?bookmarkId=$legacyBookmarkId',
      ),
    );
    final deletedLegacyBookmark = await deleteLegacyBookmark.close();
    expect(deletedLegacyBookmark.statusCode, 200);
    expect(
      database.connection.query('SELECT id FROM Bookmark WHERE id = ?', [
        int.parse(legacyBookmarkId),
      ]),
      isEmpty,
    );

    final apiCategoriesRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/categories?accountId=$accountId&mode=itv',
      ),
    );
    apiCategoriesRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiCategories = await apiCategoriesRequest.close();
    expect(apiCategories.statusCode, 200);
    final apiCategoryRows =
        jsonDecode(await apiCategories.transform(utf8.decoder).join()) as List;
    expect(
      apiCategoryRows.where(
        (category) =>
            category['dbId'] == '1' && category['title'] == 'Runtime News',
      ),
      isNotEmpty,
    );

    final apiChannelsRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/channels?accountId=$accountId&categoryId=1&mode=itv&page=1&pageSize=20',
      ),
    );
    apiChannelsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiChannels = await apiChannelsRequest.close();
    expect(apiChannels.statusCode, 200);
    final apiChannelPage =
        jsonDecode(await apiChannels.transform(utf8.decoder).join()) as Map;
    expect(apiChannelPage['items'], hasLength(1));
    expect(apiChannelPage['items'].single['name'], 'Runtime Channel');

    final watchingAccountId =
        SqliteDesktopApiAccountStore(database: database.connection).create({
          'accountName': 'runtime-series',
          'type': 'XTREME_API',
          'url': 'http://series.test',
          'username': 'series-user',
          'password': 'series-password',
          'cacheEnabled': true,
        });
    database.connection.execute(
      'INSERT INTO SeriesCategory(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [91, 'provider-series-category', watchingAccountId, 'series', 'Shows'],
    );
    database.connection.execute(
      'INSERT INTO SeriesChannel(id, channelId, categoryId, accountId, name, logo) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        201,
        'show-1',
        '91',
        watchingAccountId,
        'Cached Example Series',
        'poster.png',
      ],
    );
    database.connection.execute(
      'INSERT INTO SeriesWatchState(accountId, mode, categoryId, seriesId, '
      'episodeId, episodeName, season, episodeNum, updatedAt, seriesCategorySnapshot) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        watchingAccountId,
        'series',
        'provider-series-category',
        'show-1',
        'episode-5',
        'Episode Five',
        '1',
        5,
        1700000000000,
        jsonEncode({'categoryId': 'provider-series-category'}),
      ],
    );
    database.connection.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, '
      'name, cmd, season, episodeNum) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        watchingAccountId,
        'provider-series-category',
        'show-1',
        'episode-4',
        'Episode Four',
        'https://series.test/4',
        '1',
        '4',
      ],
    );
    database.connection.execute(
      'INSERT INTO VodCategory(id, categoryId, accountId, accountType, title) '
      'VALUES (?, ?, ?, ?, ?)',
      [92, 'provider-vod-category', watchingAccountId, 'vod', 'Movies'],
    );
    database.connection.execute(
      'INSERT INTO VodChannel(id, channelId, categoryId, accountId, name, cmd, logo, extraJson) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        301,
        'stage5-movie',
        'provider-vod-category',
        watchingAccountId,
        'Cached Example Movie',
        'https://vod.test/stage5-movie',
        'movie.png',
        jsonEncode({
          'plot': 'A saved movie',
          'rating': '8.1',
          'duration': '90 min',
        }),
      ],
    );
    database.connection.execute(
      'INSERT INTO VodWatchState(accountId, categoryId, vodId, vodName, vodCmd, vodLogo, updatedAt) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        watchingAccountId,
        'provider-vod-category',
        'stage5-movie',
        'Cached Example Movie',
        'https://vod.test/stage5-movie',
        'movie.png',
        1700000000001,
      ],
    );
    database.connection.execute(
      'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, channelId, '
      'name, cmd, season, episodeNum) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        watchingAccountId,
        'provider-series-category',
        'show-1',
        'episode-5',
        'Episode Five',
        'https://series.test/5',
        '1',
        '5',
      ],
    );
    final watchingNowApi = await apiGet(
      '/api/v1/watching-now?offset=0&limit=20',
    );
    expect(watchingNowApi.$1, HttpStatus.ok);
    final watchingNowApiJson = jsonDecode(watchingNowApi.$2) as Map;
    expect(watchingNowApiJson['series'], hasLength(1));
    expect(watchingNowApiJson['vod'], hasLength(1));
    expect(watchingNowApiJson['vod'].single['vodName'], 'Cached Example Movie');
    expect(watchingNowApiJson['vod'].single['plot'], 'A saved movie');
    final watchingPlaybackId =
        watchingNowApiJson['series'].single['playbackId'] as String;
    final watchingEpisodesApi = await apiGet(
      '/api/v1/watching-now/episodes?playbackId=$watchingPlaybackId&offset=0&limit=1',
    );
    expect(watchingEpisodesApi.$1, HttpStatus.ok);
    final watchingEpisodesApiJson = jsonDecode(watchingEpisodesApi.$2) as Map;
    expect(watchingEpisodesApiJson['items'], hasLength(1));
    expect(watchingEpisodesApiJson['items'].single['title'], 'Episode Four');
    expect(watchingEpisodesApiJson['nextOffset'], 1);
    expect(watchingEpisodesApiJson['hasMore'], isTrue);
    final directWatchingNow = await directApi.watchingNow();
    expect(directWatchingNow.entries, hasLength(2));
    expect(
      directWatchingNow.entries.where((entry) => entry.isSeries),
      hasLength(1),
    );
    expect(
      directWatchingNow.entries.where((entry) => !entry.isSeries),
      hasLength(1),
    );
    final vodPlaybackId = directWatchingNow.entries
        .singleWhere((entry) => !entry.isSeries)
        .playbackId;
    final directVodPlayback = await directApi.resolveWatchingNowPlayback(
      vodPlaybackId,
      mode: 'vod',
    );
    expect(directVodPlayback['url'], startsWith('http://127.0.0.1:'));
    expect(directVodPlayback['url'], contains('/provider-playback/'));
    expect(directVodPlayback['url'], isNot(contains('vod.test')));
    await directApi.updateWatchingNowAction(
      playbackId: vodPlaybackId,
      save: true,
    );
    expect(
      database.connection.query(
        'SELECT id FROM VodWatchState WHERE accountId = ? AND vodId = ?',
        [watchingAccountId, 'stage5-movie'],
      ),
      hasLength(1),
    );
    await directApi.removeWatchingNow(vodPlaybackId);
    expect(
      database.connection.query(
        'SELECT id FROM VodWatchState WHERE accountId = ? AND vodId = ?',
        [watchingAccountId, 'stage5-movie'],
      ),
      isEmpty,
    );
    expect(
      const DesktopWatchingNowPlaybackStore().resolve(watchingPlaybackId)?.mode,
      'series',
    );
    await directApi.updateWatchingNowAction(
      playbackId: watchingPlaybackId,
      save: true,
    );
    final savedSeriesState = database.connection.query(
      "SELECT episodeId, source FROM SeriesWatchState WHERE accountId = ? "
      "AND mode = 'series' AND seriesId = ?",
      [watchingAccountId, 'show-1'],
    );
    expect(savedSeriesState, hasLength(1));
    expect(savedSeriesState.single['episodeId'], 'episode-5');
    expect(savedSeriesState.single['source'], 'MANUAL');
    final directEpisodes = await directApi.watchingNowEpisodes(
      directWatchingNow.entries
          .singleWhere((entry) => entry.isSeries)
          .playbackId,
    );
    expect(directEpisodes, hasLength(2));
    final directEpisodePlayback = await directApi.resolveWatchingNowPlayback(
      directEpisodes.first.playbackId,
      mode: 'series',
    );
    expect(directEpisodePlayback['url'], startsWith('http://127.0.0.1:'));
    expect(directEpisodePlayback['url'], contains('/provider-playback/'));
    expect(directEpisodePlayback['url'], isNot(contains('series.test')));
    database.connection.execute(
      'DELETE FROM VodChannel WHERE accountId = ? AND channelId = ?',
      [watchingAccountId, 'stage5-movie'],
    );
    final watchingDetailsUnavailable = await apiGet(
      '/api/v1/watching-now/details?playbackId=$watchingPlaybackId',
    );
    expect(watchingDetailsUnavailable.$1, HttpStatus.ok);
    final watchingDetails = jsonDecode(watchingDetailsUnavailable.$2) as Map;
    expect(watchingDetails['name'], 'Cached Example Series');
    expect(watchingDetails['poster'], 'poster.png');
    expect(watchingDetails['plot'], '');
    expect(watchingDetails['episodesMeta'], hasLength(2));
    expect(watchingDetails['episodesMeta'].first['name'], 'Episode Four');
    final watchingEpisodesReloadRequest = await client.postUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/watching-now/episodes?playbackId=$watchingPlaybackId&offset=0&limit=20',
      ),
    );
    watchingEpisodesReloadRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final watchingEpisodesReloadResponse =
        await watchingEpisodesReloadRequest.close();
    expect(watchingEpisodesReloadResponse.statusCode, HttpStatus.ok);
    final watchingEpisodesReload = jsonDecode(
      await watchingEpisodesReloadResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(watchingEpisodesReload['items'], hasLength(2));
    expect(watchingEpisodesReload['items'].first['title'], 'Episode Four');
    expect(watchingEpisodesReload['hasMore'], isFalse);
    final cachedSeriesPlaybackRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/player/series?mode=series&accountId=$watchingAccountId&categoryId=91&seriesId=show-1&channelId=episode-4',
      ),
    );
    final cachedSeriesPlayback = await cachedSeriesPlaybackRequest.close();
    expect(cachedSeriesPlayback.statusCode, HttpStatus.ok);
    final cachedSeriesPlaybackJson = jsonDecode(
      await cachedSeriesPlayback.transform(utf8.decoder).join(),
    ) as Map;
    expect(cachedSeriesPlaybackJson['url'], startsWith('http://127.0.0.1:'));
    expect(cachedSeriesPlaybackJson['url'], contains('/provider-playback/'));
    expect(cachedSeriesPlaybackJson['url'], isNot(contains('series-user')));
    expect(cachedSeriesPlaybackJson['url'], isNot(contains('series-password')));
    expect(cachedSeriesPlaybackJson['mode'], 'series');
    expect(cachedSeriesPlaybackJson['channel']['season'], '1');
    expect(cachedSeriesPlaybackJson['channel']['episodeNum'], '4');
    final watchingNowResponse = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNow'),
    )).close();
    expect(watchingNowResponse.statusCode, 200);
    final watchingNowRows = jsonDecode(
      await watchingNowResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(watchingNowRows, hasLength(1));
    expect(watchingNowRows.single['accountId'], watchingAccountId);
    expect(watchingNowRows.single['categoryId'], 'provider-series-category');
    expect(watchingNowRows.single['categoryDbId'], '91');
    expect(watchingNowRows.single['seriesTitle'], 'Cached Example Series');
    expect(watchingNowRows.single['episodeName'], 'Episode Five');
    expect(watchingNowRows.single['episodeNum'], 5);

    final seriesEpisodesResponse = await (await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/watchingNowSeriesEpisodes?accountId=$watchingAccountId&categoryId=provider-series-category&seriesId=show-1',
      ),
    )).close();
    expect(seriesEpisodesResponse.statusCode, 200);
    final seriesEpisodes = jsonDecode(
      await seriesEpisodesResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(seriesEpisodes, hasLength(2));
    expect(seriesEpisodes.first['channelId'], 'episode-4');
    expect(seriesEpisodes.first['watched'], '0');
    expect(seriesEpisodes.last['channelId'], 'episode-5');
    expect(seriesEpisodes.last['watched'], '1');

    final catalogSeriesEpisodesResponse = await (await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/seriesEpisodes?accountId=$watchingAccountId&categoryId=provider-series-category&seriesId=series:show-1',
      ),
    )).close();
    expect(catalogSeriesEpisodesResponse.statusCode, 200);
    final catalogSeriesEpisodes = jsonDecode(
      await catalogSeriesEpisodesResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(catalogSeriesEpisodes, hasLength(2));
    expect(catalogSeriesEpisodes.last['channelId'], 'episode-5');
    expect(catalogSeriesEpisodes.last['watched'], '1');

    final apiSeriesEpisodesRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/series/episodes?accountId=$watchingAccountId&categoryId=provider-series-category&seriesId=show-1',
      ),
    );
    apiSeriesEpisodesRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiSeriesEpisodesResponse = await apiSeriesEpisodesRequest.close();
    expect(apiSeriesEpisodesResponse.statusCode, HttpStatus.ok);
    final apiSeriesEpisodes = jsonDecode(
      await apiSeriesEpisodesResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(apiSeriesEpisodes, hasLength(2));
    expect(apiSeriesEpisodes.last['channelId'], 'episode-5');

    final seriesDetailsResponse = await (await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/seriesDetails?accountId=$watchingAccountId&categoryId=provider-series-category&seriesId=show-1&seriesName=Cached%20Example%20Series',
      ),
    )).close();
    expect(seriesDetailsResponse.statusCode, 200);
    final seriesDetails = jsonDecode(
      await seriesDetailsResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(seriesDetails['seasonInfo'], isA<Map>());
    expect(seriesDetails['episodes'], hasLength(2));
    expect(seriesDetails['episodes'].last['name'], 'Episode Five');
    expect(seriesDetails['episodesMeta'], isA<List>());
    final apiSeriesDetailsRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/series/details?accountId=$watchingAccountId&categoryId=provider-series-category&seriesId=show-1&seriesName=Cached%20Example%20Series',
      ),
    );
    apiSeriesDetailsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiSeriesDetailsResponse = await apiSeriesDetailsRequest.close();
    expect(apiSeriesDetailsResponse.statusCode, HttpStatus.ok);
    final apiSeriesDetails = jsonDecode(
      await apiSeriesDetailsResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(apiSeriesDetails['episodes'], hasLength(2));
    expect(apiSeriesDetails['episodesMeta'], isA<List>());

    final saveSeriesAction = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNowSeriesAction'),
    );
    saveSeriesAction.headers.contentType = ContentType.json;
    saveSeriesAction.write(
      jsonEncode({
        'accountId': watchingAccountId,
        'categoryId': 'provider-series-category',
        'seriesId': 'series:show-1',
        'episodeId': 'episode-6',
        'episodeName': 'Episode Six',
        'season': '1',
        'episodeNum': '6',
        'categoryDbId': '91',
        'seriesTitle': 'Cached Example Series',
        'seriesPoster': 'poster.png',
        'episodes': [
          jsonEncode({
            'channelId': 'episode-4',
            'name': 'Episode Four',
            'cmd': 'https://series.test/4',
            'season': '1',
            'episodeNum': '4',
          }),
          jsonEncode({
            'channelId': 'episode-5',
            'name': 'Episode Five',
            'cmd': 'https://series.test/5',
            'season': '1',
            'episodeNum': '5',
          }),
          jsonEncode({
            'channelId': 'episode-6',
            'name': 'Episode Six',
            'cmd': 'https://series.test/6',
            'season': '1',
            'episodeNum': '6',
          }),
        ],
      }),
    );
    final savedSeriesAction = await saveSeriesAction.close();
    expect(savedSeriesAction.statusCode, 200);
    expect(jsonDecode(await savedSeriesAction.transform(utf8.decoder).join()), {
      'status': 'ok',
    });
    final savedSeriesActionState = database.connection.query(
      'SELECT seriesId, episodeId, episodeNum FROM SeriesWatchState '
      'WHERE accountId = ? AND mode = ? LIMIT 1',
      [watchingAccountId, 'series'],
    ).single;
    expect(savedSeriesActionState['seriesId'], 'show-1');
    expect(savedSeriesActionState['episodeId'], 'episode-6');
    expect(savedSeriesActionState['episodeNum'], 6);
    expect(
      database.connection.query(
        'SELECT episodesJson FROM SeriesWatchingNowSnapshot '
        'WHERE accountId = ? AND seriesId = ?',
        [watchingAccountId, 'show-1'],
      ),
      hasLength(1),
    );

    final removeSeriesAction = await client.deleteUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNowSeriesAction'),
    );
    removeSeriesAction.headers.contentType = ContentType.json;
    removeSeriesAction.write(
      jsonEncode({
        'accountId': watchingAccountId,
        'categoryId': 'provider-series-category',
        'seriesId': 'series:show-1',
      }),
    );
    final removedSeriesAction = await removeSeriesAction.close();
    expect(removedSeriesAction.statusCode, 200);
    expect(
      database.connection.query(
        'SELECT id FROM SeriesWatchState WHERE accountId = ? AND seriesId = ?',
        [watchingAccountId, 'show-1'],
      ),
      isEmpty,
    );
    expect(
      database.connection.query(
        'SELECT id FROM SeriesWatchingNowSnapshot '
        'WHERE accountId = ? AND seriesId = ?',
        [watchingAccountId, 'show-1'],
      ),
      isEmpty,
    );

    database.connection.execute(
      'INSERT INTO VodWatchState(accountId, categoryId, vodId, vodName, '
      'vodCmd, vodLogo, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        watchingAccountId,
        'provider-vod-category',
        'movie-1',
        'Saved Movie',
        'https://vod.test/movie-1',
        'movie.png',
        1700000000001,
      ],
    );
    database.connection.execute(
      'INSERT INTO VodChannel(channelId, categoryId, accountId, name, logo, extraJson) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        'movie-1',
        'provider-vod-category',
        watchingAccountId,
        'Cached Movie Title',
        'cached-movie.png',
        jsonEncode({'plot': 'Cached plot', 'rating': '8.1'}),
      ],
    );
    final vodDetailsResponse = await (await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/vodDetails?accountId=$watchingAccountId&categoryId=provider-vod-category&channelId=movie-1&vodName=Saved%20Movie',
      ),
    )).close();
    expect(vodDetailsResponse.statusCode, 200);
    final vodDetails = jsonDecode(
      await vodDetailsResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(vodDetails['vodInfo']['name'], 'Saved Movie');
    expect(vodDetails['vodInfo']['cover'], 'cached-movie.png');
    expect(vodDetails['vodInfo']['plot'], 'Cached plot');
    expect(vodDetails['vodInfo']['rating'], '8.1');
    final apiVodDetailsRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/vod/details?accountId=$watchingAccountId&categoryId=provider-vod-category&channelId=movie-1&vodName=Saved%20Movie',
      ),
    );
    apiVodDetailsRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final apiVodDetailsResponse = await apiVodDetailsRequest.close();
    expect(apiVodDetailsResponse.statusCode, HttpStatus.ok);
    final apiVodDetails = jsonDecode(
      await apiVodDetailsResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(apiVodDetails['vodInfo']['name'], 'Saved Movie');
    expect(apiVodDetails['vodInfo']['plot'], 'Cached plot');
    final watchingVodResponse = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNowVod'),
    )).close();
    expect(watchingVodResponse.statusCode, 200);
    final watchingVodRows = jsonDecode(
      await watchingVodResponse.transform(utf8.decoder).join(),
    ) as List;
    expect(watchingVodRows, hasLength(1));
    expect(watchingVodRows.single['vodName'], 'Saved Movie');
    expect(watchingVodRows.single['plot'], 'Cached plot');
    expect(
      watchingVodRows.single['playItem']['cmd'],
      'https://vod.test/movie-1',
    );

    final saveVodAction = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNowVodAction'),
    );
    saveVodAction.headers.contentType = ContentType.json;
    saveVodAction.write(
      jsonEncode({
        'accountId': watchingAccountId,
        'categoryId': 'provider-vod-category',
        'vodId': 'movie:movie-2',
        'vodName': 'New Movie',
        'vodCmd': 'https://vod.test/movie-2',
        'vodLogo': 'new-movie.png',
      }),
    );
    final savedVodAction = await saveVodAction.close();
    expect(savedVodAction.statusCode, 200);
    expect(jsonDecode(await savedVodAction.transform(utf8.decoder).join()), {
      'status': 'ok',
    });
    expect(
      database.connection.query(
        'SELECT vodName FROM VodWatchState WHERE accountId = ? AND vodId = ?',
        [watchingAccountId, 'movie-2'],
      ).single['vodName'],
      'New Movie',
    );

    final removeVodAction = await client.deleteUrl(
      Uri.parse('${runtime.localBaseUrl}/watchingNowVodAction'),
    );
    removeVodAction.headers.contentType = ContentType.json;
    removeVodAction.write(
      jsonEncode({
        'accountId': watchingAccountId,
        'categoryId': 'provider-vod-category',
        'vodId': 'movie:movie-2',
      }),
    );
    final removedVodAction = await removeVodAction.close();
    expect(removedVodAction.statusCode, 200);
    expect(
      database.connection.query(
        'SELECT id FROM VodWatchState WHERE accountId = ? AND vodId = ?',
        [watchingAccountId, 'movie-2'],
      ),
      isEmpty,
    );

    final singlePlaylistRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/playlist.m3u8?accountId=$accountId&categoryId=1&channelId=provider-runtime-channel',
      ),
    );
    final singlePlaylist = await singlePlaylistRequest.close();
    expect(singlePlaylist.statusCode, 200);
    final singlePlaylistText = await singlePlaylist
        .transform(utf8.decoder)
        .join();
    expect(singlePlaylistText, contains('#EXTM3U'));
    expect(singlePlaylistText, contains('Runtime Channel'));
    expect(singlePlaylistText, contains('https://provider.test/runtime.m3u8'));

    final publicationRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/publication'),
    );
    publicationRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final publicationResponse = await publicationRequest.close();
    expect(publicationResponse.statusCode, 200);
    final publicationSettings = jsonDecode(
      await publicationResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(
      publicationSettings['accounts'],
      contains(containsPair('id', accountId)),
    );
    expect(publicationSettings['modes'], hasLength(4));

    final savePublicationRequest = await client.putUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/publication'),
    );
    savePublicationRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    savePublicationRequest.headers.contentType = ContentType.json;
    savePublicationRequest.write(
      jsonEncode({
        'mode': 'multi-group',
        'accountIds': [accountId],
        'categories': [
          {
            'accountId': accountId,
            'category': 'Runtime News',
            'selected': true,
          },
        ],
        'channels': [
          {
            'accountId': accountId,
            'category': 'Runtime News',
            'channelId': 'provider-runtime-channel',
            'selected': true,
          },
        ],
      }),
    );
    final savedPublication = await savePublicationRequest.close();
    expect(savedPublication.statusCode, 200);
    expect(jsonDecode(await savedPublication.transform(utf8.decoder).join()), {
      'status': 'ok',
    });

    final publishedPlaylistRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/iptv.m3u8'),
    );
    final publishedPlaylist = await publishedPlaylistRequest.close();
    expect(publishedPlaylist.statusCode, 200);
    expect(
      publishedPlaylist.headers.contentType?.mimeType,
      'vnd.apple.mpegurl/',
    );
    final publishedPlaylistText = await publishedPlaylist
        .transform(utf8.decoder)
        .join();
    expect(publishedPlaylistText, contains('#EXTM3U'));
    expect(publishedPlaylistText, contains('Runtime Channel'));
    expect(publishedPlaylistText, contains('/proxy-stream?src='));
    expect(
      Uri.decodeComponent(publishedPlaylistText),
      contains('https://provider.test/runtime.m3u8'),
    );

    final publishedBookmarksRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/bookmarks.m3u8'),
    );
    final publishedBookmarks = await publishedBookmarksRequest.close();
    expect(publishedBookmarks.statusCode, 200);
    final publishedBookmarksText = await publishedBookmarks
        .transform(utf8.decoder)
        .join();
    expect(publishedBookmarksText, contains('Runtime Channel'));
    expect(
      publishedBookmarksText,
      contains('/bookmarkEntry.ts?bookmarkId=$bookmarkId'),
    );

    final publishedBookmarkEntryRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/bookmarkEntry.ts?bookmarkId=$bookmarkId',
      ),
    );
    publishedBookmarkEntryRequest.followRedirects = false;
    final publishedBookmarkEntry = await publishedBookmarkEntryRequest.close();
    expect(publishedBookmarkEntry.statusCode, 307);
    expect(
      publishedBookmarkEntry.headers.value(HttpHeaders.locationHeader),
      startsWith('/provider-playback/'),
    );
    expect(
      publishedBookmarkEntry.headers.value(HttpHeaders.locationHeader),
      isNot(contains('provider.test')),
    );

    final publicationPlaylistRequest = await client.getUrl(
      Uri.parse(
        '${runtime.localBaseUrl}/api/v1/publication?accountId=$accountId',
      ),
    );
    publicationPlaylistRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final publicationPlaylist = await publicationPlaylistRequest.close();
    expect(publicationPlaylist.statusCode, 200);
    final playlistGroups = jsonDecode(
      await publicationPlaylist.transform(utf8.decoder).join(),
    ) as List;
    expect(playlistGroups, hasLength(1));
    expect(playlistGroups.single['name'], 'Runtime News');
    expect(
      playlistGroups.single['channels'].single['id'],
      'provider-runtime-channel',
    );

    final removeCategoryRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/categories/remove'),
    );
    removeCategoryRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    removeCategoryRequest.headers.contentType = ContentType.json;
    removeCategoryRequest.write(
      jsonEncode({
        'accountId': accountId,
        'mode': 'itv',
        'categoryIds': ['1'],
      }),
    );
    final removedCategory = await removeCategoryRequest.close();
    expect(removedCategory.statusCode, 200);
    expect(
      jsonDecode(await removedCategory.transform(utf8.decoder).join()),
      containsPair('removedCategoryCount', 1),
    );

    final legacyAccounts = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/accounts'),
    )).close();
    expect(legacyAccounts.statusCode, 200);
    final legacyAccountRows =
        jsonDecode(await legacyAccounts.transform(utf8.decoder).join()) as List;
    expect(legacyAccountRows, hasLength(2));
    expect(
      legacyAccountRows.map((row) => row['dbId']),
      containsAll([accountId, watchingAccountId]),
    );

    final legacyCategories = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/categories?accountId=404'),
    )).close();
    expect(legacyCategories.statusCode, 200);
    expect(
      jsonDecode(await legacyCategories.transform(utf8.decoder).join()),
      isEmpty,
    );

    final legacyChannels = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/channels?accountId=404'),
    )).close();
    expect(legacyChannels.statusCode, 200);
    expect(
      jsonDecode(await legacyChannels.transform(utf8.decoder).join()),
      isEmpty,
    );

    final missingAccountChannels = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/channels'),
    )).close();
    expect(missingAccountChannels.statusCode, 200);
    expect(
      jsonDecode(await missingAccountChannels.transform(utf8.decoder).join()),
      isEmpty,
    );

    final invalidProxy = await (await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/proxy-stream'),
    )).close();
    expect(invalidProxy.statusCode, HttpStatus.badRequest);
    await invalidProxy.drain<void>();
    final unsupportedProxyMethod = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/proxy-stream'),
    );
    expect(
      (await unsupportedProxyMethod.close()).statusCode,
      HttpStatus.methodNotAllowed,
    );

    final serverStatusRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/settings/server'),
    );
    serverStatusRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final serverStatus = await serverStatusRequest.close();
    expect(serverStatus.statusCode, 200);
    expect(
      jsonDecode(await serverStatus.transform(utf8.decoder).join())['running'],
      isTrue,
    );

    final lanStatusRequest = await client.getUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/settings/lan'),
    );
    lanStatusRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final lanStatus = await lanStatusRequest.close();
    expect(lanStatus.statusCode, 200);
    expect(
      jsonDecode(await lanStatus.transform(utf8.decoder).join())['enabled'],
      isFalse,
    );

    final stopRequest = await client.postUrl(
      Uri.parse('${runtime.localBaseUrl}/api/v1/settings/server'),
    );
    stopRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    stopRequest.headers.contentType = ContentType.json;
    stopRequest.write(jsonEncode({'action': 'stop'}));
    final stoppedResponse = await stopRequest.close();
    expect(stoppedResponse.statusCode, 200);
    expect(
      jsonDecode(
        await stoppedResponse.transform(utf8.decoder).join(),
      )['running'],
      isFalse,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(runtime.server.isRunning, isFalse);

    await runtime.start();
    expect(runtime.server.isRunning, isTrue);

    final api = UiptvApiClient(
      baseUrl: '',
      bearerToken: 'unused-by-direct-service',
      serverControl: runtime.serverControl,
      setLanAccess: runtime.setLanAccessEnabled,
    );
    addTearDown(api.close);
    expect((await api.internalServerStatus())['running'], isTrue);
    expect((await api.setInternalServerRunning(false))['running'], isFalse);
    expect(runtime.server.isRunning, isFalse);
    expect((await api.setInternalServerRunning(true))['running'], isTrue);

    final lanResult = await api.setLanAccessEnabled(true);
    final accessKey = lanResult['accessKey'] as String;
    expect(lanResult['enabled'], isTrue);
    expect(runtime.lanAccess.isAuthorized(accessKey), isTrue);
    expect(runtime.server.httpsPort, greaterThan(0));
    expect(runtime.server.addressing.httpsEnabled, isTrue);
    final certificate = runtime.server.certificateStore.certificateForHosts(
      runtime.server.addressing.bindAddresses,
    );
    final pinnedClient = HttpClient()
      ..badCertificateCallback = (peer, host, _) =>
          certificate.acceptsPeer(peer, host);
    addTearDown(() => pinnedClient.close(force: true));
    final tlsResponse = await (await pinnedClient.getUrl(
      Uri.parse('https://127.0.0.1:${runtime.server.httpsPort}/'),
    )).close();
    expect(tlsResponse.statusCode, 200);
    await tlsResponse.drain<void>();
    final lanDecision = runtime.server.accessPolicy.authorize((
      remoteAddress: '192.168.1.25',
      secure: true,
      path: '/',
      authorization: 'Basic ${base64Encode(utf8.encode('uiptv:$accessKey'))}',
    ));
    expect(lanDecision.allowed, isTrue);
    final httpLanDecision = runtime.server.accessPolicy.authorize((
      remoteAddress: '192.168.1.25',
      secure: false,
      path: '/',
      authorization: 'Basic ${base64Encode(utf8.encode('uiptv:$accessKey'))}',
    ));
    expect(httpLanDecision.allowed, isFalse);
    expect((await api.setLanAccessEnabled(false))['enabled'], isFalse);
    expect(runtime.server.httpsPort, 0);
    expect(runtime.server.addressing.httpsEnabled, isFalse);

    expect(settings.save({'themeMode': 'light'}), 200);
    final exportRequest = await client.getUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/backups/current'),
    );
    exportRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final exportResponse = await exportRequest.close();
    expect(exportResponse.statusCode, HttpStatus.ok);
    expect(exportResponse.headers.contentType?.mimeType, 'application/zip');
    final archiveBytes = await exportResponse.fold<List<int>>(
      <int>[],
      (bytes, chunk) => bytes..addAll(chunk),
    );
    expect(archiveBytes.take(2), [0x50, 0x4b]);

    expect(settings.save({'themeMode': 'dark'}), 200);
    final restoreRequest = await client.postUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/backups/current'),
    );
    restoreRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    restoreRequest.headers.contentType = ContentType('application', 'zip');
    restoreRequest.add(archiveBytes);
    final restoreResponse = await restoreRequest.close();
    expect(restoreResponse.statusCode, HttpStatus.ok);
    final restoreReport =
        jsonDecode(await restoreResponse.transform(utf8.decoder).join()) as Map;
    expect(restoreReport['databaseBytes'], greaterThan(0));
    expect(restoreReport['archiveBytes'], archiveBytes.length);
    expect(
      database!.connection
          .query('SELECT themeMode FROM Configuration ORDER BY id LIMIT 1')
          .single['themeMode'],
      'light',
    );
    expect(settings.save({'themeMode': 'dark'}), 200);
    final directArchive = await directApi.createBackupArchive();
    expect(directArchive.take(2), [0x50, 0x4b]);
    expect(settings.save({'themeMode': 'light'}), 200);
    final directRestoreReport = await directApi.restoreBackupArchive(
      directArchive,
    );
    expect(directRestoreReport['databaseBytes'], greaterThan(0));
    expect(
      database!.connection
          .query('SELECT themeMode FROM Configuration ORDER BY id LIMIT 1')
          .single['themeMode'],
      'dark',
    );

    final importRequest = await client.postUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/accounts/import'),
    );
    importRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    importRequest.headers.contentType = ContentType.json;
    importRequest.write(
      jsonEncode({
        'sourceType': 'm3u',
        'data': 'https://provider.test/get.php?username=user&password=secret&type=m3u',
        'groupAccounts': true,
        'convertM3uToXtreme': false,
      }),
    );
    final importResponse = await importRequest.close();
    final importBody = await importResponse.transform(utf8.decoder).join();
    expect(importResponse.statusCode, HttpStatus.created, reason: importBody);
    final imported = jsonDecode(importBody) as Map;
    expect(imported['count'], 1);
    expect(imported['items'], hasLength(1));
    expect(imported['verificationAccountIds'], hasLength(1));
    final importedJson = jsonEncode(imported);
    expect(importedJson, isNot(contains('username')));
    expect(importedJson, isNot(contains('password')));
    expect(importedJson, isNot(contains('secret')));
    final importedId = '${(imported['items'] as List).single['dbId']}';
    database!.connection.execute('DELETE FROM Account WHERE id = ?', [
      importedId,
    ]);
    final directImported = await directApi.importAccounts(
      sourceType: 'm3u',
      data: 'https://direct.provider.test/playlist.m3u',
      convertM3uToXtreme: false,
    );
    expect(directImported.accounts, hasLength(1));
    expect(directImported.verificationAccountIds, hasLength(1));
    final importedAccountId = directImported.accounts.single.dbId;
    final verifyWrongMethod = await client.getUrl(
      Uri.parse(
        '$runtimeBaseUrl/api/v1/accounts/$importedAccountId/verify-mac',
      ),
    );
    verifyWrongMethod.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    final verifyWrongMethodResponse = await verifyWrongMethod.close();
    expect(verifyWrongMethodResponse.statusCode, HttpStatus.methodNotAllowed);
    expect(verifyWrongMethodResponse.headers.value('allow'), 'POST');
    final verifyM3uAccount = await client.postUrl(
      Uri.parse(
        '$runtimeBaseUrl/api/v1/accounts/$importedAccountId/verify-mac',
      ),
    );
    verifyM3uAccount.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    verifyM3uAccount.headers.contentType = ContentType.json;
    verifyM3uAccount.write(jsonEncode({'macAddress': '00:11:22:33:44:55'}));
    final verifyM3uResponse = await verifyM3uAccount.close();
    expect(verifyM3uResponse.statusCode, HttpStatus.badRequest);
    expect(
      jsonDecode(
        await verifyM3uResponse.transform(utf8.decoder).join(),
      )['error'],
      contains('only supported for Stalker Portal'),
    );
    final stalkerAccountId =
        SqliteDesktopApiAccountStore(database: database.connection).create({
          'accountName': 'runtime-stalker',
          'type': 'STALKER_PORTAL',
          'url': 'http://stalker.runtime.test/',
          'macAddress': '00:11:22:33:44:55',
          'macAddressList': '00:11:22:33:44:55',
        });
    final verifyStalkerRequest = await client.postUrl(
      Uri.parse('$runtimeBaseUrl/api/v1/accounts/$stalkerAccountId/verify-mac'),
    );
    verifyStalkerRequest.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer runtime-test-token',
    );
    verifyStalkerRequest.headers.contentType = ContentType.json;
    verifyStalkerRequest.write(jsonEncode({'macAddress': 'AA:BB:CC:DD:EE:FF'}));
    final verifyStalkerResponse = await verifyStalkerRequest.close();
    expect(verifyStalkerResponse.statusCode, HttpStatus.ok);
    final verifiedStalker = jsonDecode(
      await verifyStalkerResponse.transform(utf8.decoder).join(),
    ) as Map;
    expect(verifiedStalker, {
      'macAddress': 'AA:BB:CC:DD:EE:FF',
      'valid': true,
      'expiryDate': '2027-06-01',
      'status': 'active',
    });
    expect(
      SqliteDesktopApiAccountStore(database: database.connection)
          .details(stalkerAccountId)!['macAddress'],
      '00:11:22:33:44:55',
    );
    final directMacVerification = await directApi.verifyAccountMacAddress(
      accountId: stalkerAccountId,
      macAddress: 'AA:BB:CC:DD:EE:FF',
    );
    expect(directMacVerification['valid'], isTrue);
    expect(directMacVerification['expiryDate'], '2027-06-01');
    database!.connection.execute('DELETE FROM Account WHERE id = ?', [
      importedAccountId,
    ]);
    await directApi.updateWatchingNowAction(
      playbackId: watchingPlaybackId,
      save: false,
    );
    expect(
      database!.connection.query(
        'SELECT id FROM SeriesWatchState WHERE accountId = ? AND seriesId = ?',
        [watchingAccountId, 'show-1'],
      ),
      isEmpty,
    );
    expect(
      database!.connection.query(
        'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND seriesId = ?',
        [watchingAccountId, 'show-1'],
      ),
      isEmpty,
    );
  });
}
