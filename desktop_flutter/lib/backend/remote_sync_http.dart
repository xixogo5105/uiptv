import 'dart:convert';
import 'dart:typed_data';

import 'remote_sync_session_registry.dart';

typedef DesktopRemoteSyncHttpResponse = ({
  int statusCode,
  Map<String, String> headers,
  Uint8List body,
});
typedef DesktopRemoteSyncCreateSession = Map<String, Object?> Function(
  Map<String, dynamic> request,
);
typedef DesktopRemoteSyncCreateSessionWithPeer = Map<String, Object?> Function(
  Map<String, dynamic> request,
  String requesterAddress,
);
typedef DesktopRemoteSyncCompleteImport = void Function(
  String sessionId,
  bool success,
  String message,
);
typedef DesktopRemoteSyncAcceptUpload = String Function(
  String sessionId,
  Uint8List payload,
);
typedef DesktopRemoteSyncAcceptUploadStream = Future<String> Function(
  String sessionId,
  Stream<List<int>> payload,
  int maximumBytes,
);
typedef DesktopRemoteSyncAcceptUploadResultStream =
    Future<Map<String, Object?>> Function(
      String sessionId,
      Stream<List<int>> payload,
      int maximumBytes,
    );
typedef DesktopRemoteSyncReadStatus = Map<String, Object?> Function(
  String sessionId,
);
typedef DesktopRemoteSyncReadSnapshot = Uint8List Function(String sessionId);

class DesktopRemoteSyncDatabaseException implements Exception {
  const DesktopRemoteSyncDatabaseException(this.message);

  final String message;
}

class DesktopRemoteSyncTransferTooLargeException implements Exception {
  const DesktopRemoteSyncTransferTooLargeException();
}

/// Implements the local HTTP endpoints used by remote database sync.
class DesktopRemoteSyncHttpHandlers {
  const DesktopRemoteSyncHttpHandlers({
    required this.createSession,
    required this.completeImport,
    required this.acceptUpload,
    required this.readStatus,
    required this.readSnapshot,
    this.createSessionWithPeer,
    this.acceptUploadStream,
    this.acceptUploadResultStream,
  });

  static const int maxRequestBodyBytes = 8 * 1024 * 1024;
  static const int maxTransferBytes = 256 * 1024 * 1024;

  final DesktopRemoteSyncCreateSession createSession;
  final DesktopRemoteSyncCompleteImport completeImport;
  final DesktopRemoteSyncAcceptUpload acceptUpload;
  final DesktopRemoteSyncReadStatus readStatus;
  final DesktopRemoteSyncReadSnapshot readSnapshot;
  final DesktopRemoteSyncCreateSessionWithPeer? createSessionWithPeer;
  final DesktopRemoteSyncAcceptUploadStream? acceptUploadStream;
  final DesktopRemoteSyncAcceptUploadResultStream? acceptUploadResultStream;

  DesktopRemoteSyncHttpResponse handleRequest({
    required String method,
    required String body,
    String requesterAddress = 'unknown',
  }) {
    if (method.toUpperCase() != 'POST') return _methodNotAllowed('POST');
    try {
      final request = _decodeObject(body);
      return _jsonResponse(
        200,
        createSessionWithPeer?.call(request, requesterAddress) ??
            createSession(request),
      );
    } on _RequestBodyTooLarge {
      return _errorResponse(413, 'Request body is too large.');
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    }
  }

  Future<DesktopRemoteSyncHttpResponse> handleUploadStream({
    required String method,
    required String requestTarget,
    required Stream<List<int>> body,
  }) async {
    if (method.toUpperCase() != 'PUT') return _methodNotAllowed('PUT');
    final acceptStream = acceptUploadResultStream ?? acceptUploadStream;
    if (acceptStream == null) {
      final bytes = BytesBuilder(copy: false);
      var size = 0;
      try {
        await for (final chunk in body) {
          if (chunk.length > maxTransferBytes - size) {
            return _errorResponse(413, 'Remote sync transfer is too large.');
          }
          size += chunk.length;
          bytes.add(chunk);
        }
      } on RemoteSyncTransferTooLargeException {
        return _errorResponse(413, 'Remote sync transfer is too large.');
      }
      return handleUpload(
        method: method,
        requestTarget: requestTarget,
        body: bytes.takeBytes(),
      );
    }
    try {
      final result = await acceptStream(
        _sessionId(requestTarget),
        body,
        maxTransferBytes,
      );
      return _jsonResponse(
        200,
        result is Map<String, Object?> ? result : {'message': result},
      );
    } on DesktopRemoteSyncTransferTooLargeException {
      return _errorResponse(413, 'Remote sync transfer is too large.');
    } on DesktopRemoteSyncDatabaseException {
      return _errorResponse(500, 'Remote database sync failed.');
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    } on StateError catch (error) {
      return _errorResponse(400, error.message);
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    }
  }

  DesktopRemoteSyncHttpResponse handleComplete({
    required String method,
    required String body,
    String? authenticatedSessionId,
  }) {
    if (method.toUpperCase() != 'POST') return _methodNotAllowed('POST');
    try {
      final request = _decodeObject(body);
      final suppliedSessionId = _stringValue(request['sessionId']);
      if (authenticatedSessionId != null &&
          suppliedSessionId != authenticatedSessionId) {
        return _errorResponse(
          400,
          'Session id does not match the authenticated remote sync session.',
        );
      }
      completeImport(
        authenticatedSessionId ?? suppliedSessionId,
        request['success'] is bool ? request['success']! as bool : false,
        _stringValue(request['message']),
      );
      return _jsonResponse(200, {'status': 'ok'});
    } on _RequestBodyTooLarge {
      return _errorResponse(413, 'Request body is too large.');
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    } on StateError catch (error) {
      return _errorResponse(400, error.message);
    }
  }

  DesktopRemoteSyncHttpResponse handleUpload({
    required String method,
    required String requestTarget,
    required Uint8List body,
  }) {
    if (method.toUpperCase() != 'PUT') return _methodNotAllowed('PUT');
    if (body.length > maxTransferBytes) {
      return _errorResponse(413, 'Remote sync transfer is too large.');
    }
    try {
      final result = acceptUpload(_sessionId(requestTarget), body);
      return _jsonResponse(200, {'message': result});
    } on DesktopRemoteSyncTransferTooLargeException {
      return _errorResponse(413, 'Remote sync transfer is too large.');
    } on DesktopRemoteSyncDatabaseException {
      return _errorResponse(500, 'Remote database sync failed.');
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    } on StateError catch (error) {
      return _errorResponse(400, error.message);
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    }
  }

  DesktopRemoteSyncHttpResponse handleStatus({
    required String method,
    required String requestTarget,
  }) {
    if (method.toUpperCase() != 'GET') return _methodNotAllowed('GET');
    try {
      return _jsonResponse(200, readStatus(_sessionId(requestTarget)));
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    } on StateError catch (error) {
      return _errorResponse(400, error.message);
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    }
  }

  DesktopRemoteSyncHttpResponse handleDownload({
    required String method,
    required String requestTarget,
  }) {
    if (method.toUpperCase() != 'GET') return _methodNotAllowed('GET');
    try {
      final sessionId = _sessionId(requestTarget);
      return (
        statusCode: 200,
        headers: const {
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'no-store',
          'Content-Type': 'application/octet-stream',
        },
        body: readSnapshot(sessionId),
      );
    } on ArgumentError catch (error) {
      return _errorResponse(400, _message(error));
    } on StateError catch (error) {
      return _errorResponse(400, error.message);
    } on FormatException catch (error) {
      return _errorResponse(400, error.message);
    }
  }

  DesktopRemoteSyncHttpResponse handleHealth({required String method}) {
    if (method.toUpperCase() != 'GET') return _methodNotAllowed('GET');
    return _jsonResponse(200, {'status': 'ok'});
  }

  Map<String, dynamic> _decodeObject(String body) {
    if (utf8.encode(body).length > maxRequestBodyBytes) {
      throw const _RequestBodyTooLarge();
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Request body must be a JSON object.');
    }
    return decoded;
  }

  String _sessionId(String requestTarget) =>
      Uri.parse(requestTarget).queryParameters['sessionId'] ?? '';

  String _stringValue(Object? value) => value is String ? value : '';

  String _message(ArgumentError error) => error.message?.toString() ?? '';

  DesktopRemoteSyncHttpResponse _methodNotAllowed(String allowedMethod) => (
    statusCode: 405,
    headers: {'Allow': allowedMethod, 'Cache-Control': 'no-store'},
    body: Uint8List(0),
  );

  DesktopRemoteSyncHttpResponse _errorResponse(int status, String message) =>
      _jsonResponse(status, {'message': message});

  DesktopRemoteSyncHttpResponse _jsonResponse(int status, Object? value) => (
    statusCode: status,
    headers: const {
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': 'no-store',
      'Content-Type': 'application/json; charset=UTF-8',
    },
    body: Uint8List.fromList(utf8.encode(jsonEncode(value))),
  );
}

class _RequestBodyTooLarge implements Exception {
  const _RequestBodyTooLarge();
}
