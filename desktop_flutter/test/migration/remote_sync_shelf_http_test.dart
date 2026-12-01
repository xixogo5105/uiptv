import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/remote_sync_authorization.dart';
import 'package:desktop_flutter/backend/remote_sync_application_service.dart';
import 'package:desktop_flutter/backend/remote_sync_client.dart';
import 'package:desktop_flutter/backend/remote_sync_http.dart';
import 'package:desktop_flutter/backend/remote_sync_model.dart';
import 'package:desktop_flutter/backend/remote_sync_shelf_handler.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('RemoteSyncShelfHttpTest', () {
    test('healthAndPairingRequestArePublicNoStoreJsonRoutes', () async {
      final app = _app();
      final server = await _serve(app.call);
      final client = http.Client();
      addTearDown(client.close);

      final health = await client.get(server.resolve('/remote-sync/health'));
      expect(health.statusCode, 200);
      expect(health.headers['cache-control'], 'no-store');
      expect(health.headers['access-control-allow-origin'], '*');
      expect(jsonDecode(health.body), {'status': 'ok'});

      final request = await client.post(
        server.resolve('/remote-sync/request'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'requesterName': 'Laptop'}),
      );
      expect(request.statusCode, 200);
      expect(jsonDecode(request.body), {
        'sessionId': 'session-1',
        'status': 'PENDING_APPROVAL',
      });
    });

    test(
      'requiresTheSessionSecretForProtectedStatusAndTransferRoutes',
      () async {
        var statusReads = 0;
        final app = _app(
          readStatus: (sessionId) {
            statusReads++;
            return {'sessionId': sessionId, 'status': 'READY_FOR_DOWNLOAD'};
          },
        );
        final server = await _serve(app.call);
        final client = http.Client();
        addTearDown(client.close);

        final response = await client.get(
          server.resolve('/remote-sync/status?sessionId=session-1'),
        );
        expect(response.statusCode, 401);
        expect(response.headers['cache-control'], 'no-store');
        expect(statusReads, 0);
      },
    );

    test('requiresTheSessionSecretForKeepAliveUpgrade', () async {
      final app = _app();
      final server = await _serve(app.call);
      final client = http.Client();
      addTearDown(client.close);

      final response = await client.get(
        server.resolve('/remote-sync/keepalive?sessionId=session-1'),
      );

      expect(response.statusCode, 401);
      expect(response.headers['cache-control'], 'no-store');
    });

    test('servesAuthorizedStatusUploadDownloadAndCompletion', () async {
      var completed = false;
      final app = _app(
        completeImport: (sessionId, success, message) {
          completed =
              sessionId == 'session-1' && success && message == 'finished';
        },
      );
      final server = await _serve(app.call);
      final client = http.Client();
      addTearDown(client.close);
      final headers = {RemoteSyncHttpClient.sessionSecretHeader: 'secret-1'};

      final status = await client.get(
        server.resolve('/remote-sync/status?sessionId=session-1'),
        headers: headers,
      );
      expect(status.statusCode, 200);
      expect(jsonDecode(status.body), {
        'sessionId': 'session-1',
        'status': 'READY_FOR_DOWNLOAD',
      });

      final upload = await client.put(
        server.resolve('/remote-sync/upload?sessionId=session-1'),
        headers: {...headers, 'Content-Type': 'application/octet-stream'},
        body: Uint8List.fromList([1, 2, 3]),
      );
      expect(upload.statusCode, 200);
      expect(jsonDecode(upload.body), {'message': 'imported'});

      final download = await client.get(
        server.resolve('/remote-sync/download?sessionId=session-1'),
        headers: headers,
      );
      expect(download.statusCode, 200);
      expect(download.bodyBytes, [7, 8, 9]);
      expect(download.headers['cache-control'], 'no-store');

      final completion = await client.post(
        server.resolve('/remote-sync/complete?sessionId=session-1'),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'sessionId': 'session-1',
          'success': true,
          'message': 'finished',
        }),
      );
      expect(completion.statusCode, 200);
      expect(completed, isTrue);
    });

    test('upgradesAnAuthenticatedActiveKeepAliveSession', () async {
      final sessions = _FakeRemoteSyncSessions(RemoteSyncStatus.approved);
      final app = _app(
        keepAliveService: RemoteSyncApplicationService(sessions: sessions),
        keepAliveInterval: const Duration(milliseconds: 20),
      );
      final server = await _serve(app.call);
      final socket = await WebSocket.connect(
        server
            .replace(scheme: 'ws', path: '/remote-sync/keepalive')
            .replace(queryParameters: {'sessionId': 'session-1'})
            .toString(),
        headers: {RemoteSyncHttpClient.sessionSecretHeader: 'secret-1'},
      );
      final subscription = socket.listen((_) {}, onError: (Object _) {});
      try {
        expect(socket.readyState, WebSocket.open);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(sessions.heartbeatCount, greaterThanOrEqualTo(1));
      } finally {
        await subscription.cancel();
        await socket.close();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });

    test('doesNotUpgradeTerminalKeepAliveSessions', () async {
      final sessions = _FakeRemoteSyncSessions(RemoteSyncStatus.completed);
      final handler = _app(
        keepAliveService: RemoteSyncApplicationService(sessions: sessions),
      );
      final response = await handler.call(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/remote-sync/keepalive?sessionId=session-1',
          ),
          headers: {RemoteSyncHttpClient.sessionSecretHeader: 'secret-1'},
        ),
      );

      expect(response.statusCode, 403);
      expect(response.headers['cache-control'], 'no-store');
      expect(sessions.heartbeatCount, 0);
    });

    test('doesNotRenewLeaseForMismatchedEightBytePongPayloads', () async {
      final sessions = _FakeRemoteSyncSessions(
        RemoteSyncStatus.readyForDownload,
      );
      final app = _app(
        keepAliveService: RemoteSyncApplicationService(sessions: sessions),
        keepAliveInterval: const Duration(milliseconds: 40),
      );
      final server = await _serve(app.call);
      final ioClient = HttpClient();
      addTearDown(() => ioClient.close(force: true));
      final request = await ioClient.getUrl(
        server
            .replace(scheme: 'http', path: '/remote-sync/keepalive')
            .replace(queryParameters: {'sessionId': 'session-1'}),
      );
      request.headers
        ..set(HttpHeaders.connectionHeader, 'Upgrade')
        ..set(HttpHeaders.upgradeHeader, 'websocket')
        ..set('Sec-WebSocket-Version', '13')
        ..set('Sec-WebSocket-Key', 'dGhlIHNhbXBsZSBub25jZQ==')
        ..set(RemoteSyncHttpClient.sessionSecretHeader, 'secret-1');
      final handshake = await request.close();
      expect(handshake.statusCode, 101);
      expect(handshake.headers.value('cache-control'), 'no-store');
      final socket = await handshake.detachSocket();
      final received = BytesBuilder(copy: false);
      final serverCloseCode = Completer<int>();
      final subscription = socket.listen((chunk) {
        received.add(chunk);
        final responseBytes = received.toBytes();
        var frameOffset = 0;
        while (responseBytes.length - frameOffset >= 2) {
          final opcode = responseBytes[frameOffset] & 0x0f;
          final frameLength = responseBytes[frameOffset + 1] & 0x7f;
          final frameEnd = frameOffset + 2 + frameLength;
          if (responseBytes.length < frameEnd) break;
          if (opcode == 0x8) {
            if (frameLength >= 2 && !serverCloseCode.isCompleted) {
              serverCloseCode.complete(
                (responseBytes[frameOffset + 2] << 8) |
                    responseBytes[frameOffset + 3],
              );
            }
          }
          frameOffset = frameEnd;
        }
      }, onError: (Object error, StackTrace stackTrace) {
        if (!serverCloseCode.isCompleted) {
          serverCloseCode.completeError(error, stackTrace);
        }
      });
      addTearDown(() async {
        await subscription.cancel();
        socket.destroy();
      });
      final healthClient = http.Client();
      final health = await healthClient.get(
        server.resolve('/remote-sync/health'),
      );
      expect(health.statusCode, 200);
      healthClient.close();

      final wrongPong = _maskedWebSocketControlFrame(
        0xA,
        List<int>.filled(8, 0),
      );
      socket.add(wrongPong);
      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(sessions.heartbeatCount, 0);
      expect(
        await serverCloseCode.future.timeout(const Duration(seconds: 1)),
        1011,
      );
    });

    test('boundsJsonAndBinaryRequestBodiesBeforeBufferingThem', () async {
      final handler = _app();
      final jsonTooLarge = await handler.call(
        Request(
          'POST',
          Uri.parse('http://localhost/remote-sync/request'),
          headers: {
            'Content-Length':
                '${DesktopRemoteSyncHttpHandlers.maxRequestBodyBytes + 1}',
          },
          body: Stream<List<int>>.empty(),
        ),
      );
      expect(jsonTooLarge.statusCode, 413);
      expect(jsonDecode(await jsonTooLarge.readAsString()), {
        'message': 'Request body is too large.',
      });

      final uploadTooLarge = await handler.call(
        Request(
          'PUT',
          Uri.parse('http://localhost/remote-sync/upload?sessionId=session-1'),
          headers: {
            'Content-Length':
                '${DesktopRemoteSyncHttpHandlers.maxTransferBytes + 1}',
            RemoteSyncHttpClient.sessionSecretHeader: 'secret-1',
          },
          body: Stream<List<int>>.empty(),
        ),
      );
      expect(uploadTooLarge.statusCode, 413);
      expect(jsonDecode(await uploadTooLarge.readAsString()), {
        'message': 'Remote sync transfer is too large.',
      });
    });

    test('returnsRequestTimeoutWhenAClientStallsDuringBodyUpload', () async {
      final handler = _app(bodyIdleTimeout: const Duration(milliseconds: 10));
      final response = await handler.call(
        Request(
          'POST',
          Uri.parse('http://localhost/remote-sync/request'),
          body: Stream<List<int>>.multi((_) {}),
        ),
      );

      expect(response.statusCode, 408);
      expect(jsonDecode(await response.readAsString()), {
        'message': 'Remote sync request body timed out.',
      });
    });
  });
}

List<int> _maskedWebSocketControlFrame(int opcode, List<int> payload) {
  final mask = [0x11, 0x22, 0x33, 0x44];
  return [
    0x80 | opcode,
    0x80 | payload.length,
    ...mask,
    for (var index = 0; index < payload.length; index++)
      payload[index] ^ mask[index % mask.length],
  ];
}

DesktopRemoteSyncShelfHandler _app({
  Duration bodyIdleTimeout = const Duration(minutes: 2),
  Map<String, Object?> Function(Map<String, dynamic> request)? createSession,
  void Function(String sessionId, bool success, String message)? completeImport,
  String Function(String sessionId, Uint8List payload)? acceptUpload,
  Map<String, Object?> Function(String sessionId)? readStatus,
  Uint8List Function(String sessionId)? readSnapshot,
  RemoteSyncApplicationService? keepAliveService,
  Duration keepAliveInterval = const Duration(seconds: 30),
}) {
  final handlers = DesktopRemoteSyncHttpHandlers(
    createSession:
        createSession ??
        (_) => {'sessionId': 'session-1', 'status': 'PENDING_APPROVAL'},
    completeImport: completeImport ?? (_, _, _) {},
    acceptUpload: acceptUpload ?? (_, _) => 'imported',
    readStatus:
        readStatus ??
        (sessionId) => {'sessionId': sessionId, 'status': 'READY_FOR_DOWNLOAD'},
    readSnapshot: readSnapshot ?? (_) => Uint8List.fromList([7, 8, 9]),
  );
  final authorization = RemoteSyncSessionAuthorization(
    isSessionSecretValid: (sessionId, secret) =>
        sessionId == 'session-1' && secret == 'secret-1',
  );
  return DesktopRemoteSyncShelfHandler(
    handlers: handlers,
    authorization: authorization,
    keepAliveService: keepAliveService,
    bodyIdleTimeout: bodyIdleTimeout,
    keepAliveInterval: keepAliveInterval,
  );
}

class _FakeRemoteSyncSessions implements RemoteSyncSessionDelegate {
  _FakeRemoteSyncSessions(this.status);

  RemoteSyncStatus status;
  int heartbeatCount = 0;

  RemoteSyncSessionState _state(String sessionId) => RemoteSyncSessionState(
    sessionId: sessionId,
    direction: RemoteSyncDirection.importFromRemote,
    status: status,
    verificationCode: 'secret-1',
    requesterName: 'Guest',
    requesterAddress: '127.0.0.1',
    options: const RemoteSyncOptions(
      syncConfiguration: true,
      syncExternalPlayerPaths: false,
      configurationProfile: ConfigurationSyncProfile.androidPortable,
      archiveTransfer: false,
      encryptedTransfer: true,
    ),
    message: '',
  );

  @override
  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  ) => _state('session-1');

  @override
  RemoteSyncSessionState getSessionState(String sessionId) => _state(sessionId);

  @override
  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) {
    if (status != RemoteSyncStatus.pendingApproval &&
        status != RemoteSyncStatus.approved &&
        status != RemoteSyncStatus.readyForDownload) {
      throw StateError('Remote sync session is not active');
    }
    heartbeatCount++;
    return _state(sessionId);
  }

  @override
  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body) =>
      const RemoteSyncExecutionResult(message: '');

  @override
  File getDownloadSnapshot(String sessionId) =>
      throw UnsupportedError('unused');

  @override
  void completeImport(String sessionId, bool success, String message) {}
}

Future<Uri> _serve(Handler handler) async {
  final server = await shelf_io.serve(
    handler,
    InternetAddress.loopbackIPv4,
    0,
    poweredByHeader: null,
  );
  addTearDown(() async {
    await server.close(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });
  return Uri(scheme: 'http', host: '127.0.0.1', port: server.port);
}
