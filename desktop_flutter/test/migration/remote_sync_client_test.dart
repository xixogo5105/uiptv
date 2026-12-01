import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/remote_sync_client.dart';
import 'package:desktop_flutter/backend/remote_sync_model.dart';
import 'package:test/test.dart';

const _transferSecret = 'AAAAAAAAAAAAAAAAAAAAAA';

void main() {
  group('RemoteSyncHttpClientTest', () {
    test('remoteSyncRejectsInsecureNonLoopbackTransport', () async {
      expect(
        RemoteSyncHttpClient.isSecureBaseUrl('http://192.168.1.20:8888'),
        isFalse,
      );
      expect(
        RemoteSyncHttpClient.isSecureBaseUrl('http://sync.example.test:8888'),
        isFalse,
      );
      expect(
        RemoteSyncHttpClient.isSecureBaseUrl('https://sync.example.test:8443'),
        isTrue,
      );
      expect(
        RemoteSyncHttpClient.isSecureBaseUrl('http://127.0.0.1:8888'),
        isTrue,
      );
      await expectLater(
        const RemoteSyncHttpClient(transport: _unusedTransport)
            .checkHealth('http://192.168.1.20:8888'),
        throwsA(isA<IOException>()),
      );
    });

    test('remoteSyncImportKeepAliveAnswersHostPingFrames', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final keepAliveHttpClient = HttpClient();
      final handshake = Completer<void>();
      final serverSockets = <WebSocket>[];
      server.listen((request) async {
        try {
          expect(request.uri.path, '/remote-sync/keepalive');
          expect(request.uri.queryParameters['sessionId'], 'session-keepalive');
          expect(
            request.headers.value(RemoteSyncHttpClient.sessionSecretHeader),
            _transferSecret,
          );
          final socket = await WebSocketTransformer.upgrade(request);
          serverSockets.add(socket);
          socket.pingInterval = const Duration(milliseconds: 100);
          socket.listen((_) {}, onError: (Object error, StackTrace stack) {
            if (!handshake.isCompleted) handshake.completeError(error, stack);
          });
          await Future<void>.delayed(const Duration(milliseconds: 400));
          expect(socket.closeCode, isNull);
          if (!handshake.isCompleted) handshake.complete();
        } on Object catch (error, stack) {
          if (!handshake.isCompleted) handshake.completeError(error, stack);
        }
      });
      addTearDown(() async {
        keepAliveHttpClient.close(force: true);
        for (final socket in serverSockets) {
          await socket.close();
        }
        await server.close(force: true);
      });

      final client = RemoteSyncHttpClient(
        transport: _unusedTransport,
        keepAliveHttpClient: keepAliveHttpClient,
      );
      final guest = await client.openKeepAlive(
        'http://127.0.0.1:${server.port}',
        'session-keepalive',
        _transferSecret,
      );
      expect(guest, isNotNull);
      await handshake.future.timeout(const Duration(seconds: 3));
      await guest!.close();
    });

    test('remoteSyncHttpClient_handlesJsonUploadAndDownloadRequests', () async {
      final directory = await Directory.systemTemp.createTemp(
        'remote-sync-http-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/download.db');
      await source.writeAsString('snapshot-content');
      final calls = <RemoteSyncHttpRequest>[];
      var uploadedBytes = 0;
      var completionCalled = false;

      final client = RemoteSyncHttpClient(
        transport: (request) async {
          calls.add(request);
          final path = request.uri.path;
          if (path == '/remote-sync/health') {
            return _jsonResponse({'status': 'ok'});
          }
          if (path == '/remote-sync/request') {
            return _jsonResponse(_sessionJson('PENDING_APPROVAL', 'pending'));
          }
          if (path == '/remote-sync/status') {
            return _jsonResponse(_sessionJson('APPROVED', 'approved'));
          }
          if (path == '/remote-sync/upload') {
            uploadedBytes = request.body.length;
            return _jsonResponse({'message': 'uploaded'});
          }
          if (path == '/remote-sync/download') {
            return RemoteSyncHttpResponse(
              statusCode: 200,
              headers: const {'Content-Type': 'application/octet-stream'},
              body: Uint8List.fromList(await source.readAsBytes()),
            );
          }
          if (path == '/remote-sync/complete') {
            completionCalled = true;
            return _jsonResponse({});
          }
          return _jsonResponse({'error': 'missing'}, statusCode: 404);
        },
      );

      const baseUrl = 'http://127.0.0.1:8888';
      await client.checkHealth(baseUrl);
      final created = await client.createSession(
        baseUrl,
        const RemoteSyncRequest(
          direction: RemoteSyncDirection.exportToRemote,
          verificationCode: '1234',
          requesterName: 'machine-a',
          options: RemoteSyncOptions(
            syncConfiguration: true,
            syncExternalPlayerPaths: false,
            configurationProfile: ConfigurationSyncProfile.desktopFull,
            archiveTransfer: false,
            encryptedTransfer: false,
          ),
        ),
      );
      expect(created.sessionId, 'session-1');
      expect(created.verificationCode, '');

      final state = await client.getSessionState(
        baseUrl,
        'session-1',
        _transferSecret,
      );
      expect(state.status, RemoteSyncStatus.approved);
      expect(state.verificationCode, '');

      final uploadSource = File('${directory.path}/upload.db');
      await uploadSource.writeAsString('upload-me');
      final upload = await client.uploadSnapshot(
        baseUrl,
        'session-1',
        _transferSecret,
        uploadSource,
      );
      expect(upload.message, 'uploaded');
      expect(uploadedBytes, greaterThan(0));

      final downloaded = await client.downloadSnapshot(
        baseUrl,
        'session-1',
        _transferSecret,
        destinationDirectory: directory,
      );
      expect(await downloaded.readAsString(), 'snapshot-content');

      await client.completeSession(
        baseUrl,
        'session-1',
        _transferSecret,
        success: true,
        message: 'done',
      );
      expect(completionCalled, isTrue);

      final protected = calls.where(
        (request) =>
            request.uri.path == '/remote-sync/status' ||
            request.uri.path == '/remote-sync/upload' ||
            request.uri.path == '/remote-sync/download' ||
            request.uri.path == '/remote-sync/complete',
      );
      expect(protected, hasLength(4));
      expect(
        protected.every(
          (request) =>
              request.headers[RemoteSyncHttpClient.sessionSecretHeader] ==
              _transferSecret,
        ),
        isTrue,
      );
      expect(
        protected.every(
          (request) => request.uri.queryParameters['sessionId'] == 'session-1',
        ),
        isTrue,
      );
      expect(
        calls.where((request) => request.uri.path == '/remote-sync/request'),
        hasLength(1),
      );
    });
  });
}

Future<RemoteSyncHttpResponse> _unusedTransport(
  RemoteSyncHttpRequest request,
) async =>
    throw StateError('The insecure URL must be rejected before transport.');

RemoteSyncHttpResponse _jsonResponse(
  Map<String, Object?> value, {
  int statusCode = 200,
}) => RemoteSyncHttpResponse(
  statusCode: statusCode,
  headers: const {'Content-Type': 'application/json; charset=utf-8'},
  body: Uint8List.fromList(utf8.encode(jsonEncode(value))),
);

Map<String, Object?> _sessionJson(String status, String message) => {
  'sessionId': 'session-1',
  'direction': 'EXPORT_TO_REMOTE',
  'status': status,
  'requesterName': 'machine-a',
  'requesterAddress': '127.0.0.1',
  'options': {
    'syncConfiguration': true,
    'syncExternalPlayerPaths': false,
    'configurationProfile': 'DESKTOP_FULL',
    'archiveTransfer': false,
    'encryptedTransfer': false,
  },
  'message': message,
};
