import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/remote_sync_http.dart';
import 'package:test/test.dart';

void main() {
  DesktopRemoteSyncHttpHandlers createHandlers({
    Uint8List Function(String sessionId)? readSnapshot,
  }) => DesktopRemoteSyncHttpHandlers(
    createSession: (_) => {
      'sessionId': 'session-1',
      'status': 'PENDING_APPROVAL',
    },
    completeImport: (sessionId, _, _) {
      if (sessionId == 'bad') throw StateError('bad session');
    },
    acceptUpload: (sessionId, _) {
      if (sessionId == 'bad') throw ArgumentError('bad upload');
      if (sessionId == 'sql') {
        throw const DesktopRemoteSyncDatabaseException('database failed');
      }
      return 'imported';
    },
    readStatus: (sessionId) {
      if (sessionId == 'bad') throw ArgumentError('missing status');
      return {'sessionId': sessionId, 'status': 'READY_FOR_DOWNLOAD'};
    },
    readSnapshot: readSnapshot ?? (_) => Uint8List.fromList([1, 2, 3]),
  );

  Map<String, dynamic> jsonBody(DesktopRemoteSyncHttpResponse response) =>
      jsonDecode(utf8.decode(response.body)) as Map<String, dynamic>;

  group('HttpRemoteSyncServersTest', () {
    test('requestServer_acceptsPostAndRejectsOtherMethods', () {
      final body = jsonEncode({
        'direction': 'IMPORT_FROM_REMOTE',
        'verificationCode': '123456',
        'requesterName': 'Laptop',
        'syncConfiguration': true,
      });
      final handlers = createHandlers();
      final post = handlers.handleRequest(method: 'POST', body: body);
      expect(post.statusCode, 200);
      expect(jsonBody(post)['sessionId'], 'session-1');
      expect(jsonBody(post)['status'], 'PENDING_APPROVAL');

      final get = handlers.handleRequest(method: 'GET', body: '');
      expect(get.statusCode, 405);
      expect(get.headers['Allow'], 'POST');
    });

    test('completeServer_handlesSuccessAndBadRequests', () {
      final handlers = createHandlers();
      final ok = handlers.handleComplete(
        method: 'POST',
        body: jsonEncode({
          'sessionId': 'ok',
          'success': true,
          'message': 'done',
        }),
      );
      expect(ok.statusCode, 200);
      expect(jsonBody(ok)['status'], 'ok');

      final bad = handlers.handleComplete(
        method: 'POST',
        body: jsonEncode({'sessionId': 'bad'}),
      );
      expect(bad.statusCode, 400);
      expect(jsonBody(bad)['message'], contains('bad session'));

      final get = handlers.handleComplete(method: 'GET', body: '');
      expect(get.statusCode, 405);
    });

    test('uploadServer_writesExecutionResultAndMapsErrors', () {
      final handlers = createHandlers();
      final payload = Uint8List.fromList(utf8.encode('payload'));
      final ok = handlers.handleUpload(
        method: 'PUT',
        requestTarget: '/remote-sync/upload?sessionId=ok',
        body: payload,
      );
      expect(ok.statusCode, 200);
      expect(jsonBody(ok)['message'], 'imported');

      final bad = handlers.handleUpload(
        method: 'PUT',
        requestTarget: '/remote-sync/upload?sessionId=bad',
        body: payload,
      );
      expect(bad.statusCode, 400);

      final sql = handlers.handleUpload(
        method: 'PUT',
        requestTarget: '/remote-sync/upload?sessionId=sql',
        body: payload,
      );
      expect(sql.statusCode, 500);
      expect(jsonBody(sql)['message'], 'Remote database sync failed.');

      final post = handlers.handleUpload(
        method: 'POST',
        requestTarget: '/remote-sync/upload',
        body: Uint8List(0),
      );
      expect(post.statusCode, 405);
      expect(post.headers['Allow'], 'PUT');
    });

    test(
      'statusDownloadAndHealthServers_handleMethodsSuccessAndBadRequests',
      () {
        final directory = Directory.systemTemp.createTempSync(
          'remote-sync-download-',
        );
        final snapshot = File('${directory.path}/snapshot.db');
        snapshot.writeAsBytesSync([1, 2, 3]);
        try {
          final handlers = createHandlers(
            readSnapshot: (sessionId) {
              if (sessionId == 'bad') throw StateError('missing download');
              return Uint8List.fromList(snapshot.readAsBytesSync());
            },
          );
          final statusOk = handlers.handleStatus(
            method: 'GET',
            requestTarget: '/remote-sync/status?sessionId=ready',
          );
          expect(statusOk.statusCode, 200);
          expect(jsonBody(statusOk)['sessionId'], 'ready');

          final statusBad = handlers.handleStatus(
            method: 'GET',
            requestTarget: '/remote-sync/status?sessionId=bad',
          );
          expect(statusBad.statusCode, 400);
          expect(jsonBody(statusBad)['message'], contains('missing status'));

          final statusPost = handlers.handleStatus(
            method: 'POST',
            requestTarget: '/remote-sync/status',
          );
          expect(statusPost.statusCode, 405);
          expect(statusPost.headers['Allow'], 'GET');

          final downloadOk = handlers.handleDownload(
            method: 'GET',
            requestTarget: '/remote-sync/download?sessionId=ready',
          );
          expect(downloadOk.statusCode, 200);
          expect(downloadOk.body, [1, 2, 3]);
          expect(
            downloadOk.headers['Content-Type'],
            'application/octet-stream',
          );

          final downloadBad = handlers.handleDownload(
            method: 'GET',
            requestTarget: '/remote-sync/download?sessionId=bad',
          );
          expect(downloadBad.statusCode, 400);
          expect(
            jsonBody(downloadBad)['message'],
            contains('missing download'),
          );

          final downloadPost = handlers.handleDownload(
            method: 'POST',
            requestTarget: '/remote-sync/download',
          );
          expect(downloadPost.statusCode, 405);
          expect(downloadPost.headers['Allow'], 'GET');
        } finally {
          directory.deleteSync(recursive: true);
        }

        final handlers = createHandlers();
        final healthOk = handlers.handleHealth(method: 'GET');
        expect(healthOk.statusCode, 200);
        expect(jsonBody(healthOk)['status'], 'ok');

        final healthPost = handlers.handleHealth(method: 'POST');
        expect(healthPost.statusCode, 405);
        expect(healthPost.headers['Allow'], 'GET');
      },
    );
  });
}
