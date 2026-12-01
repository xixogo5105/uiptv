import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';

import 'remote_sync_application_service.dart';
import 'remote_sync_authorization.dart';
import 'remote_sync_client.dart';
import 'remote_sync_http.dart';
import 'remote_sync_keepalive_connection.dart';
import 'remote_sync_model.dart';

/// Adapts the remote-sync HTTP contracts to Shelf requests and responses.
///
/// Pairing and health remain unauthenticated. Session operations require the
/// transfer capability in the session-secret header. Request bodies are
/// bounded while they are read, before they are passed to the domain handlers.
class DesktopRemoteSyncShelfHandler {
  const DesktopRemoteSyncShelfHandler({
    required this.handlers,
    required this.authorization,
    this.keepAliveService,
    this.bodyIdleTimeout = const Duration(minutes: 2),
    this.keepAliveInterval = const Duration(seconds: 30),
  });

  final DesktopRemoteSyncHttpHandlers handlers;
  final RemoteSyncSessionAuthorization authorization;
  final RemoteSyncApplicationService? keepAliveService;
  final Duration bodyIdleTimeout;
  final Duration keepAliveInterval;

  Future<Response> call(Request request) async {
    final uri = request.requestedUri;
    final path = uri.path;
    if (path == '/remote-sync/keepalive') {
      return _handleKeepAlive(request, uri.queryParameters['sessionId']);
    }
    var routedRequest = request;
    var authenticatedSessionId = uri.queryParameters['sessionId'];
    if (path == '/remote-sync/complete' &&
        (authenticatedSessionId == null ||
            authenticatedSessionId.trim().isEmpty)) {
      try {
        final body = await _readBody(
          request,
          DesktopRemoteSyncHttpHandlers.maxRequestBodyBytes,
          transfer: false,
        );
        routedRequest = request.change(body: body);
        try {
          final decoded = jsonDecode(utf8.decode(body));
          if (decoded is Map && decoded['sessionId'] is String) {
            authenticatedSessionId = (decoded['sessionId'] as String).trim();
          }
        } on FormatException {
          // With no query session ID, the authorization check below rejects
          // malformed bodies before they can complete any session.
        }
      } on _RemoteSyncBodyTooLarge catch (error) {
        return _errorResponse(
          HttpStatus.requestEntityTooLarge,
          error.transfer
              ? 'Remote sync transfer is too large.'
              : 'Request body is too large.',
          noStore: true,
        );
      } on TimeoutException {
        return _errorResponse(
          HttpStatus.requestTimeout,
          'Remote sync request body timed out.',
          noStore: true,
        );
      }
    }
    final access = authorization.authorize(
      path: path,
      sessionId: authenticatedSessionId,
      transferSecret: request
          .headers[RemoteSyncHttpClient.sessionSecretHeader.toLowerCase()],
    );
    if (!access.allowed) {
      return Response(
        access.statusCode ?? HttpStatus.unauthorized,
        headers: {if (access.cacheControlNoStore) 'Cache-Control': 'no-store'},
      );
    }

    try {
      final result = await _route(
        routedRequest,
        path,
        uri.toString(),
        authenticatedSessionId: authenticatedSessionId,
      );
      return Response(
        result.statusCode,
        body: result.body,
        headers: {
          ...result.headers,
          if (access.cacheControlNoStore) 'Cache-Control': 'no-store',
        },
      );
    } on _RemoteSyncBodyTooLarge catch (error) {
      return _errorResponse(
        HttpStatus.requestEntityTooLarge,
        error.transfer
            ? 'Remote sync transfer is too large.'
            : 'Request body is too large.',
        noStore: access.cacheControlNoStore,
      );
    } on FormatException {
      return _errorResponse(
        400,
        'Request body is not valid UTF-8.',
        noStore: access.cacheControlNoStore,
      );
    } on TimeoutException {
      return _errorResponse(
        HttpStatus.requestTimeout,
        'Remote sync request body timed out.',
        noStore: access.cacheControlNoStore,
      );
    }
  }

  Response _handleKeepAlive(Request request, String? sessionId) {
    final access = authorization.authorize(
      path: '/remote-sync/keepalive',
      sessionId: sessionId,
      transferSecret: request
          .headers[RemoteSyncHttpClient.sessionSecretHeader.toLowerCase()],
    );
    if (!access.allowed) {
      return Response(
        access.statusCode ?? HttpStatus.unauthorized,
        headers: const {'Cache-Control': 'no-store'},
      );
    }

    final service = keepAliveService;
    if (service == null || sessionId == null || sessionId.trim().isEmpty) {
      return Response.notFound(
        '',
        headers: const {'Cache-Control': 'no-store'},
      );
    }

    RemoteSyncStatus status;
    try {
      status = service.getSessionState(sessionId).status;
    } on ArgumentError {
      return Response.forbidden(
        '',
        headers: const {'Cache-Control': 'no-store'},
      );
    } on StateError {
      return Response.forbidden(
        '',
        headers: const {'Cache-Control': 'no-store'},
      );
    }
    if (!_keepAliveStatuses.contains(status)) {
      return Response.forbidden(
        '',
        headers: const {'Cache-Control': 'no-store'},
      );
    }

    final connectionTokens = request.headers['connection']
        ?.toLowerCase()
        .split(',')
        .map((token) => token.trim())
        .toSet();
    final upgrade = request.headers['upgrade']?.toLowerCase();
    final version = request.headers['sec-websocket-version'];
    final key = request.headers['sec-websocket-key']?.trim();
    final keyBytes = key == null ? null : _decodeWebSocketKey(key);
    if (request.method.toUpperCase() != 'GET' ||
        request.protocolVersion != '1.1' ||
        connectionTokens?.contains('upgrade') != true ||
        upgrade != 'websocket' ||
        version != '13' ||
        keyBytes == null ||
        keyBytes.length != 16) {
      return Response.notFound(
        '',
        headers: const {'Cache-Control': 'no-store'},
      );
    }
    if (!request.canHijack) {
      throw ArgumentError(
        'Remote sync WebSocket upgrades require a server that supports request hijacking.',
      );
    }

    final accept = base64.encode(
      sha1.convert(ascii.encode('$key$_webSocketMagic')).bytes,
    );
    request.hijack((channel) {
      channel.sink.add(
        utf8.encode(
          'HTTP/1.1 101 Switching Protocols\r\n'
          'Upgrade: websocket\r\n'
          'Connection: Upgrade\r\n'
          'Sec-WebSocket-Accept: $accept\r\n'
          'Cache-Control: no-store\r\n'
          '\r\n',
        ),
      );
      if (channel.sink is! Socket) {
        throw ArgumentError('The Shelf server did not provide a socket sink.');
      }

      RemoteSyncKeepAliveConnection(
        channel.sink as Socket,
        keepAliveInterval,
        () => service.recordGuestHeartbeat(sessionId),
      ).start();
    });
  }

  Uint8List? _decodeWebSocketKey(String value) {
    try {
      return Uint8List.fromList(base64.decode(value));
    } on FormatException {
      return null;
    }
  }

  Future<DesktopRemoteSyncHttpResponse> _route(
    Request request,
    String path,
    String requestTarget,
    {String? authenticatedSessionId,}
  ) async {
    switch (path) {
      case '/remote-sync/health':
        return handlers.handleHealth(method: request.method);
      case '/remote-sync/request':
        if (request.method.toUpperCase() != 'POST') {
          return handlers.handleRequest(method: request.method, body: '');
        }
        final body = await _readBody(
          request,
          DesktopRemoteSyncHttpHandlers.maxRequestBodyBytes,
          transfer: false,
        );
        return handlers.handleRequest(
          method: request.method,
          body: utf8.decode(body),
          requesterAddress:
              (request.context['shelf.io.connection_info']
                      as HttpConnectionInfo?)
                  ?.remoteAddress
                  .address ??
              'unknown',
        );
      case '/remote-sync/status':
        return handlers.handleStatus(
          method: request.method,
          requestTarget: requestTarget,
        );
      case '/remote-sync/upload':
        if (request.method.toUpperCase() != 'PUT') {
          return handlers.handleUpload(
            method: request.method,
            requestTarget: requestTarget,
            body: Uint8List(0),
          );
        }
        final contentLength = int.tryParse(
          request.headers[HttpHeaders.contentLengthHeader] ?? '',
        );
        if (contentLength != null &&
            contentLength > DesktopRemoteSyncHttpHandlers.maxTransferBytes) {
          throw const _RemoteSyncBodyTooLarge(transfer: true);
        }
        final result = await handlers.handleUploadStream(
          method: request.method,
          requestTarget: requestTarget,
          body: request.read().timeout(bodyIdleTimeout),
        );
        return (
          statusCode: result.statusCode,
          headers: result.headers,
          body: result.body,
        );
      case '/remote-sync/download':
        return handlers.handleDownload(
          method: request.method,
          requestTarget: requestTarget,
        );
      case '/remote-sync/complete':
        if (request.method.toUpperCase() != 'POST') {
          return handlers.handleComplete(method: request.method, body: '');
        }
        final body = await _readBody(
          request,
          DesktopRemoteSyncHttpHandlers.maxRequestBodyBytes,
          transfer: false,
        );
        return handlers.handleComplete(
          method: request.method,
          body: utf8.decode(body),
          authenticatedSessionId: authenticatedSessionId,
        );
      default:
        return (
          statusCode: HttpStatus.notFound,
          headers: const {'Content-Type': 'text/plain; charset=utf-8'},
          body: Uint8List(0),
        );
    }
  }

  Future<Uint8List> _readBody(
    Request request,
    int maximumBytes, {
    required bool transfer,
  }) async {
    final contentLength = int.tryParse(
      request.headers[HttpHeaders.contentLengthHeader] ?? '',
    );
    if (contentLength != null && contentLength > maximumBytes) {
      throw _RemoteSyncBodyTooLarge(transfer: transfer);
    }

    final body = BytesBuilder(copy: false);
    var totalBytes = 0;
    await for (final chunk in request.read().timeout(bodyIdleTimeout)) {
      if (chunk.length > maximumBytes - totalBytes) {
        throw _RemoteSyncBodyTooLarge(transfer: transfer);
      }
      totalBytes += chunk.length;
      body.add(chunk);
    }
    return body.takeBytes();
  }

  Response _errorResponse(
    int statusCode,
    String message, {
    required bool noStore,
  }) => Response(
    statusCode,
    body: jsonEncode({'message': message}),
    headers: {
      'Access-Control-Allow-Origin': '*',
      if (noStore) 'Cache-Control': 'no-store',
      'Content-Type': 'application/json; charset=UTF-8',
    },
  );
}

class _RemoteSyncBodyTooLarge implements Exception {
  const _RemoteSyncBodyTooLarge({required this.transfer});

  final bool transfer;
}

const _webSocketMagic = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
const _keepAliveStatuses = {
  RemoteSyncStatus.pendingApproval,
  RemoteSyncStatus.approved,
  RemoteSyncStatus.readyForDownload,
};
