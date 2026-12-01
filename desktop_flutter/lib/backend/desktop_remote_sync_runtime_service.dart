import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'desktop_remote_sync_approval_queue.dart';
import 'remote_sync_application_service.dart';
import 'remote_sync_authorization.dart';
import 'remote_sync_client.dart';
import 'remote_sync_client_workflow.dart';
import 'remote_sync_http.dart';
import 'remote_sync_model.dart';
import 'remote_sync_session_registry.dart';
import 'remote_sync_shelf_handler.dart';
import 'remote_sync_transfer_cipher.dart';
import 'secure_temp_file_support.dart';
import 'sqlite_database.dart';
import 'sqlite_database_sync_service.dart';
import 'sqlite_remote_sync_snapshot_service.dart';
import 'local_https_certificate_store.dart';
import 'remote_sync_certificate_pin_store.dart';

/// Production Remote Sync host composition. Requests remain pending until the
/// desktop UI explicitly decides them; uploads stream to owner-only temp files
/// and restore through the app's existing SQLite handle.
class DesktopRemoteSyncRuntimeService {
  DesktopRemoteSyncRuntimeService({
    required this.databaseFile,
    required this.database,
    SecureTempFileSupport? secureFiles,
    RemoteSyncCertificatePinStore? certificatePins,
  }) : secureFiles = secureFiles ?? SecureTempFileSupport() {
    this.certificatePins = certificatePins ?? RemoteSyncCertificatePinStore();
    _outboundHttp.badCertificateCallback = (certificate, host, port) {
      final fingerprint = LocalHttpsCertificate.peerFingerprintForHost(
        certificate,
        host,
      );
      if (fingerprint == null) return false;
      final key = _pinKey(host, port);
      _pendingCertificatePins[key] = fingerprint;
      return this.certificatePins.isPinned(host, port, fingerprint);
    };
    snapshots = SqliteRemoteSyncSnapshotService(secureFiles: this.secureFiles);
    registry = RemoteSyncSessionRegistry(
      secureFiles: this.secureFiles,
      onSessionCreated: _queueApproval,
      onSuccess: (message) => _setNotification(message, success: true),
      onFailure: (message) => _setNotification(message, success: false),
    );
    final sessions = _RegistryDelegate(this);
    application = RemoteSyncApplicationService(sessions: sessions);
    httpHandler = DesktopRemoteSyncShelfHandler(
      handlers: _buildHttpHandlers(),
      authorization: RemoteSyncSessionAuthorization(
        isSessionSecretValid: registry.isSessionSecretValid,
      ),
      keepAliveService: application,
    );
    this.secureFiles.ensureApplicationTempDirectory();
    _remoteClient = RemoteSyncHttpClient(
      transport: _sendRemoteRequest,
      keepAliveHttpClient: _outboundHttp,
    );
    _outgoingWorkflow = RemoteSyncClientWorkflow(
      client: _remoteClient,
      snapshots: snapshots,
      databaseSync: _databaseSync,
      liveDatabase: database,
      tempDirectory: this.secureFiles.applicationTempDirectory,
      pollDelay: const Duration(seconds: 1),
    );
  }

  final File databaseFile;
  final SqliteDatabase database;
  final SecureTempFileSupport secureFiles;
  late final RemoteSyncCertificatePinStore certificatePins;
  final DesktopRemoteSyncApprovalQueue approvals =
      DesktopRemoteSyncApprovalQueue();
  late final SqliteRemoteSyncSnapshotService snapshots;
  late final RemoteSyncSessionRegistry registry;
  late final RemoteSyncApplicationService application;
  late final DesktopRemoteSyncShelfHandler httpHandler;
  late final RemoteSyncHttpClient _remoteClient;
  late final RemoteSyncClientWorkflow _outgoingWorkflow;
  final HttpClient _outboundHttp = HttpClient();
  final SqliteDatabaseSyncService _databaseSync =
      const SqliteDatabaseSyncService();
  int _notificationSequence = 0;
  Map<String, Object?> _notification = const {};
  Map<String, Object?> _operation = const {};
  bool _operationRunning = false;
  String _activeVerificationCode = '';
  String _activeRequesterName = 'Desktop';
  final Map<String, String> _pendingCertificatePins = {};

  Map<String, Object?> incoming() {
    for (final sessionId in approvals.pendingSessionIds) {
      try {
        if (registry.getSessionState(sessionId).status !=
            RemoteSyncStatus.pendingApproval) {
          approvals.remove(sessionId);
        }
      } on ArgumentError {
        approvals.remove(sessionId);
      } on StateError {
        approvals.remove(sessionId);
      }
    }
    return {
      'notification': Map<String, Object?>.from(_notification),
      if (approvals.incoming()['approval'] != null)
        'approval': approvals.incoming()['approval'],
    };
  }

  Map<String, Object?> status({bool showIncoming = false}) =>
      showIncoming
          ? incoming()
          : {
              ..._operation,
              if (_pendingCertificatePins.isNotEmpty)
                'untrustedCertificates': Map<String, String>.unmodifiable(
                  _pendingCertificatePins,
                ),
            };

  bool trustRemoteCertificate({
    required String host,
    required int port,
    required String fingerprint,
  }) {
    final key = _pinKey(host, port);
    final candidate = _pendingCertificatePins[key];
    if (candidate == null ||
        candidate != RemoteSyncCertificatePinStore.normalizeFingerprint(
          fingerprint,
        )) {
      return false;
    }
    certificatePins.pin(host, port, candidate);
    _pendingCertificatePins.remove(key);
    return true;
  }

  bool removeRemoteCertificatePin({required String host, required int port}) =>
      certificatePins.remove(host, port);

  String _pinKey(String host, int port) {
    var normalized = host.trim().toLowerCase().replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    return '$normalized:$port';
  }

  Future<Map<String, Object?>> performAction(Map<String, dynamic> body) async {
    final request = Request(
      'POST',
      Uri.parse('http://localhost/api/v1/remote-sync'),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode(body),
    );
    final response = await gateway(request);
    final decoded = jsonDecode(await response.readAsString());
    final result = decoded is Map
        ? Map<String, Object?>.from(decoded)
        : <String, Object?>{};
    if (response.statusCode >= 300) {
      throw HttpException('${result['error'] ?? 'Remote sync request failed'}');
    }
    return result;
  }

  bool decide({required String sessionId, required bool approved}) =>
      approvals.decide(sessionId: sessionId, approved: approved);

  Future<Response> gateway(Request request) async {
    final method = request.method.toUpperCase();
    if (method == 'GET') {
      return _jsonResponse(
        status(
          showIncoming:
              request.requestedUri.queryParameters['view'] == 'incoming',
        ),
      );
    }
    if (method != 'POST') {
      return Response(405, headers: const {'Allow': 'GET,POST'});
    }
    final body = await _readGatewayBody(request);
    if (body == null) {
      return _jsonResponse({
        'error': 'A valid JSON object is required',
      }, status: HttpStatus.badRequest);
    }
    final action = '${body['action'] ?? ''}'.trim();
    if (action == 'remove-certificate-pin') {
      final host = '${body['host'] ?? ''}'.trim();
      final port = _integer(body['port']);
      if (!_validHost(host) || port == null || port < 1 || port > 65535) {
        return _jsonResponse({'error': 'A valid remote host and port are required'}, status: 400);
      }
      return _jsonResponse({
        'removed': removeRemoteCertificatePin(host: host, port: port),
      });
    }
    if (action == 'trust-certificate') {
      final host = '${body['host'] ?? ''}'.trim();
      final port = _integer(body['port']);
      final fingerprint = '${body['fingerprint'] ?? ''}';
      if (!_validHost(host) || port == null || port < 1 || port > 65535) {
        return _jsonResponse({'error': 'A valid remote host and port are required'}, status: 400);
      }
      if (!trustRemoteCertificate(host: host, port: port, fingerprint: fingerprint)) {
        return _jsonResponse({
          'error': 'Certificate fingerprint does not match a recently observed valid peer',
        }, status: HttpStatus.conflict);
      }
      return _jsonResponse({'trusted': true, 'host': host, 'port': port});
    }
    if (action == 'decision') {
      final changed = decide(
        sessionId: '${body['sessionId'] ?? ''}',
        approved: body['approved'] == true,
      );
      return changed
          ? _jsonResponse({})
          : _jsonResponse({
              'error': 'Approval request is no longer pending',
            }, status: HttpStatus.notFound);
    }
    final host = '${body['host'] ?? ''}'.trim();
    final port = _integer(body['port']);
    if (!_validHost(host) || port == null || port < 1 || port > 65535) {
      return _jsonResponse({
        'error': 'A valid remote host and port are required',
      }, status: HttpStatus.badRequest);
    }
    final baseUrl = buildRemoteSyncBaseUrl(host, port);
    if (action == 'check') {
      try {
        await _remoteClient.checkHealth(baseUrl);
        return _jsonResponse({});
      } on Object catch (error) {
        return _jsonResponse({
          'error': _errorMessage(error),
        }, status: HttpStatus.badGateway);
      }
    }
    if (action != 'import' && action != 'export') {
      return _jsonResponse({
        'error': 'Invalid remote sync action',
      }, status: 400);
    }
    if (_operationRunning) {
      return _jsonResponse({
        'error': 'A remote sync operation is already running',
      }, status: HttpStatus.conflict);
    }
    final syncConfiguration = body['syncConfiguration'] == true;
    final options = RemoteSyncOptions(
      syncConfiguration: syncConfiguration,
      syncExternalPlayerPaths:
          syncConfiguration && body['syncExternalPlayerPaths'] == true,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: true,
      encryptedTransfer: true,
    );
    _operationRunning = true;
    _activeVerificationCode = _createVerificationCode();
    _activeRequesterName = '${body['requesterName'] ?? 'Desktop'}';
    _operation = {'done': false, 'step': 'CONNECTING'};
    unawaited(_runOutgoing(action: action, baseUrl: baseUrl, options: options));
    return _jsonResponse(_operation, status: HttpStatus.accepted);
  }

  void dispose() => _outboundHttp.close(force: true);

  Future<void> _runOutgoing({
    required String action,
    required String baseUrl,
    required RemoteSyncOptions options,
  }) async {
    try {
      final result = action == 'export'
          ? await _outgoingWorkflow.exportToRemote(
              baseUrl: baseUrl,
              verificationCode: _activeVerificationCode,
              requesterName: _activeRequesterName,
              localDatabasePath: databaseFile.path,
              options: options,
              onProgress: _recordProgress,
            )
          : await _outgoingWorkflow.importFromRemote(
              baseUrl: baseUrl,
              verificationCode: _activeVerificationCode,
              requesterName: _activeRequesterName,
              localDatabasePath: databaseFile.path,
              options: options,
              onProgress: _recordProgress,
            );
      _operation = {
        'done': true,
        'step': 'FINISHED',
        'success': true,
        'message': result.message,
        if (result.report != null) 'report': result.report,
        if (result.sessionId != null) 'sessionId': result.sessionId,
      };
    } on Object catch (error) {
      _operation = {
        'done': true,
        'step': 'FINISHED',
        'success': false,
        'message': _errorMessage(error),
      };
    } finally {
      _operationRunning = false;
    }
  }

  Future<RemoteSyncHttpResponse> _sendRemoteRequest(
    RemoteSyncHttpRequest request,
  ) async {
    final uri = request.uri;
    final outgoing = await _outboundHttp.openUrl(request.method, uri);
    request.headers.forEach(outgoing.headers.set);
    if (request.body.isNotEmpty) outgoing.add(request.body);
    final incoming = await outgoing.close();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in incoming) {
      bytes.add(chunk);
    }
    final responseHeaders = <String, String>{};
    incoming.headers.forEach((name, values) {
      responseHeaders[name] = values.join(', ');
    });
    return RemoteSyncHttpResponse(
      statusCode: incoming.statusCode,
      headers: responseHeaders,
      body: bytes.takeBytes(),
    );
  }

  void _recordProgress(String progress) {
    const steps = {
      'connecting': 'CONNECTING',
      'waitingForApproval': 'WAITING_FOR_APPROVAL',
      'creatingSnapshot': 'CREATING_SNAPSHOT',
      'uploading': 'UPLOADING',
      'downloading': 'DOWNLOADING',
      'applyingSync': 'APPLYING_SYNC',
      'completingRemote': 'COMPLETING_REMOTE',
      'finished': 'FINISHED',
    };
    _operation = {
      ..._operation,
      'done': false,
      'step': steps[progress] ?? progress,
    };
  }

  Future<Map<String, Object?>?> _readGatewayBody(Request request) async {
    try {
      final bytes = await request.read().fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (builder, chunk) {
          if (builder.length + chunk.length >
              DesktopRemoteSyncHttpHandlers.maxRequestBodyBytes) {
            throw const FormatException('request too large');
          }
          builder.add(chunk);
          return builder;
        },
      );
      final value = jsonDecode(utf8.decode(bytes.takeBytes()));
      return value is Map ? Map<String, Object?>.from(value) : null;
    } on Object {
      return null;
    }
  }

  Response _jsonResponse(Map<String, Object?> value, {int status = 200}) =>
      Response(
        status,
        body: jsonEncode(value),
        headers: const {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      );

  bool _validHost(String host) {
    final candidate = host.replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    if (candidate.contains('/') ||
        candidate.contains('?') ||
        candidate.contains('#')) {
      return false;
    }
    final authority = candidate;
    if (authority.startsWith('[')) {
      final end = authority.indexOf(']');
      return end == authority.length - 1 &&
          end > 1 &&
          InternetAddress.tryParse(authority.substring(1, end)) != null;
    }
    return authority.isNotEmpty &&
        authority.length <= 253 &&
        RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(authority) &&
        !authority.startsWith('.') &&
        !authority.endsWith('.');
  }

  int? _integer(Object? value) => value is int ? value : int.tryParse('$value');

  String _errorMessage(Object error) {
    final value = error.toString().trim();
    return value.isEmpty ? 'Remote sync failed.' : value;
  }

  String _createVerificationCode() => base64Url
      .encode(List<int>.generate(16, (_) => math.Random.secure().nextInt(256)))
      .replaceAll('=', '');

  DesktopRemoteSyncHttpHandlers _buildHttpHandlers() =>
      DesktopRemoteSyncHttpHandlers(
        createSession: _createSession,
        createSessionWithPeer: _createSessionFromPeer,
        acceptUpload: (_, _) => 'Remote Sync uploads require streaming.',
        readSnapshot: (sessionId) =>
            registry.getDownloadSnapshot(sessionId).readAsBytesSync(),
        completeImport: (sessionId, success, message) =>
            application.completeImport(sessionId, success, message),
        acceptUploadResultStream: _acceptUpload,
        readStatus: (sessionId) =>
            RemoteSyncJson.toSessionState(registry.getSessionState(sessionId)),
      );

  Map<String, Object?> _createSession(Map<String, dynamic> body) =>
      _createSessionFromPeer(body, 'unknown');

  Map<String, Object?> _createSessionFromPeer(
    Map<String, dynamic> body,
    String requesterAddress,
  ) => RemoteSyncJson.toSessionState(
    registry.createSession(
      RemoteSyncJson.parseRequest(Map<String, Object?>.from(body)),
      requesterAddress,
    ),
  );

  void _queueApproval(RemoteSyncSessionState state) {
    approvals.requestApproval(
      DesktopRemoteSyncApprovalRequest(
        sessionId: state.sessionId,
        direction: state.direction,
        verificationCode: state.verificationCode,
        requesterName: state.requesterName,
        requesterAddress: state.requesterAddress,
        options: state.options,
      ),
      (approved) {
        if (!approved) {
          registry.reject(state.sessionId);
          return;
        }
        if (state.direction == RemoteSyncDirection.importFromRemote) {
          unawaited(
            registry.approveAndPrepareImport(
              state.sessionId,
              () => _prepareImportSnapshot(state),
            ),
          );
        } else {
          registry.approve(state.sessionId);
        }
      },
    );
  }

  Future<File> _prepareImportSnapshot(RemoteSyncSessionState state) async {
    final payload = snapshots.createSnapshot(
      databaseFile.path,
      archiveTransfer: state.options.archiveTransfer,
    );
    if (!state.options.encryptedTransfer) return payload;

    final encrypted = secureFiles.createTempFile(
      'uiptv-remote-download-',
      '.bin',
    );
    try {
      await RemoteSyncTransferCipher.encrypt(
        source: payload,
        encrypted: encrypted,
        transferSecret: state.verificationCode,
        sessionId: state.sessionId,
        randomBytes: _secureRandomBytes,
      );
      return encrypted;
    } on Object {
      if (encrypted.existsSync()) encrypted.deleteSync();
      rethrow;
    } finally {
      if (payload.existsSync()) payload.deleteSync();
    }
  }

  Uint8List _secureRandomBytes(int length) {
    final random = math.Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  Future<Map<String, Object?>> _acceptUpload(
    String sessionId,
    Stream<List<int>> body,
    int maximumBytes,
  ) async {
    SqliteDatabaseSyncReport? report;
    try {
      await registry.acceptUpload(sessionId, body, (transfer) async {
        File? decrypted;
        File? snapshot;
        try {
          final state = registry.getSessionState(sessionId);
          var payload = transfer;
          if (state.options.encryptedTransfer) {
            decrypted = secureFiles.createTempFile(
              'uiptv-remote-decrypted-',
              '.bin',
            );
            await RemoteSyncTransferCipher.decrypt(
              encrypted: transfer,
              decrypted: decrypted,
              transferSecret: state.verificationCode,
              sessionId: sessionId,
            );
            payload = decrypted;
          }
          snapshot = snapshots.extractSnapshot(
            payload,
            archiveTransfer: state.options.archiveTransfer,
          );
          report = _databaseSync.syncDatabaseInto(
            sourcePath: snapshot.path,
            target: database,
            syncConfiguration: state.options.syncConfiguration,
            syncExternalPlayerPaths: state.options.syncExternalPlayerPaths,
          );
        } finally {
          if (snapshot != null && snapshot.existsSync()) {
            snapshot.deleteSync();
          }
          if (decrypted != null && decrypted.existsSync()) {
            decrypted.deleteSync();
          }
        }
      }, maxBytes: maximumBytes);
    } on DesktopRemoteSyncTransferTooLargeException {
      rethrow;
    } on ArgumentError {
      rethrow;
    } on StateError {
      rethrow;
    } on FormatException {
      rethrow;
    } on Object {
      throw const DesktopRemoteSyncDatabaseException(
        'Remote database sync failed.',
      );
    }
    final completed = report;
    return {
      'message': 'Remote database sync completed.',
      if (completed != null)
        'report': {
          'configurationRequested': completed.configurationRequested,
          'configurationCopied': completed.configurationCopied,
          'externalPlayerPathsIncluded': completed.externalPlayerPathsIncluded,
          'tableResults': [
            for (final row in completed.tableRowCounts.entries)
              {'tableName': row.key, 'rowCount': row.value},
          ],
        },
    };
  }

  void _setNotification(String message, {required bool success}) {
    _notification = {
      'sequence': ++_notificationSequence,
      'message': message,
      'success': success,
    };
  }
}

class _RegistryDelegate implements RemoteSyncSessionDelegate {
  const _RegistryDelegate(this.owner);

  final DesktopRemoteSyncRuntimeService owner;

  @override
  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  ) => owner.registry.createSession(request, requesterAddress);

  @override
  RemoteSyncSessionState getSessionState(String sessionId) =>
      owner.registry.getSessionState(sessionId);

  @override
  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) =>
      owner.registry.recordGuestHeartbeat(sessionId);

  @override
  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body) =>
      throw StateError(
        'Remote Sync uploads must use the bounded streaming route',
      );

  @override
  File getDownloadSnapshot(String sessionId) =>
      owner.registry.getDownloadSnapshot(sessionId);

  @override
  void completeImport(String sessionId, bool success, String message) =>
      owner.registry.complete(sessionId, success, message);
}
