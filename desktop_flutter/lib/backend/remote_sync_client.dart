import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'remote_sync_model.dart';

String buildRemoteSyncBaseUrl(String? host, int port) {
  final value = host?.trim() ?? '';
  if (value.isEmpty) return 'http://localhost:$port';

  final normalized = value.toLowerCase();
  final scheme = normalized.startsWith('https://') ? 'https' : 'http';
  final schemeLength = normalized.startsWith('https://')
      ? 'https://'.length
      : normalized.startsWith('http://')
      ? 'http://'.length
      : 0;
  final authority = normalized.substring(schemeLength).split('/').first;
  final hostPart = _remoteSyncHostPart(authority);
  if (hostPart.isEmpty)
    throw FormatException('Invalid remote sync host: $host');
  return '$scheme://$hostPart:$port';
}

String _remoteSyncHostPart(String authority) {
  if (authority.startsWith('[')) {
    final close = authority.indexOf(']');
    if (close >= 0) return authority.substring(0, close + 1);
  }
  final portSeparator = authority.indexOf(':');
  return portSeparator < 0 ? authority : authority.substring(0, portSeparator);
}

class RemoteSyncHttpRequest {
  const RemoteSyncHttpRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Uint8List body;
}

class RemoteSyncHttpResponse {
  const RemoteSyncHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Uint8List body;
}

class RemoteSyncExecutionResult {
  const RemoteSyncExecutionResult({required this.message, this.report});

  final String message;
  final Map<String, Object?>? report;
}

typedef RemoteSyncTransport = Future<RemoteSyncHttpResponse> Function(
  RemoteSyncHttpRequest request,
);

/// HTTP client contract for remote-sync session and snapshot transfer.
class RemoteSyncHttpClient {
  const RemoteSyncHttpClient({
    required this.transport,
    this.keepAliveHttpClient,
  });

  static const sessionSecretHeader = 'X-UIPTV-Remote-Sync-Secret';
  static const int _maxTransferBytes = 256 * 1024 * 1024;

  final RemoteSyncTransport transport;
  final HttpClient? keepAliveHttpClient;

  static bool isSecureBaseUrl(String baseUrl) {
    try {
      _requireSecureBaseUrl(baseUrl);
      return true;
    } on IOException {
      return false;
    }
  }

  Future<void> checkHealth(String baseUrl) async {
    final root = _requireSecureBaseUrl(baseUrl);
    final uri = Uri.parse('$root/remote-sync/health');
    final response = await transport(
      RemoteSyncHttpRequest(
        method: 'GET',
        uri: uri,
        headers: const {},
        body: Uint8List(0),
      ),
    );
    if (response.statusCode >= 300) {
      throw HttpException(
        'Remote sync request failed with status ${response.statusCode}',
        uri: uri,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.body));
      if (decoded is Map &&
          '${decoded['status'] ?? ''}'.toLowerCase() == 'ok') {
        return;
      }
    } on FormatException catch (error) {
      throw HttpException(
        'Invalid remote sync health response: $error',
        uri: uri,
      );
    }
    throw HttpException(
      'Remote sync server did not respond with OK status',
      uri: uri,
    );
  }

  static String _requireSecureBaseUrl(String baseUrl) {
    final raw = baseUrl.trim();
    final uri = Uri.tryParse(raw);
    if (raw.isEmpty ||
        uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const HttpException('Remote sync host URL is invalid');
    }

    final scheme = uri.scheme.toLowerCase();
    final loopback =
        uri.host.toLowerCase() == 'localhost' ||
        (InternetAddress.tryParse(uri.host)?.isLoopback ?? false);
    if (scheme != 'https' && !(scheme == 'http' && loopback)) {
      throw const HttpException(
        'Remote sync requires HTTPS for non-loopback hosts',
      );
    }

    return uri
        .replace(scheme: scheme, path: '')
        .toString()
        .replaceFirst(RegExp(r'/$'), '');
  }

  Future<RemoteSyncSessionState> createSession(
    String baseUrl,
    RemoteSyncRequest request,
  ) async {
    final json = await _sendJson(
      baseUrl,
      '/remote-sync/request',
      method: 'POST',
      jsonBody: RemoteSyncJson.toRequest(request),
    );
    return RemoteSyncJson.parseSessionState(json);
  }

  Future<RemoteSyncSessionState> getSessionState(
    String baseUrl,
    String sessionId,
    String transferSecret,
  ) async {
    final json = await _sendJson(
      baseUrl,
      '/remote-sync/status',
      query: {'sessionId': sessionId},
      headers: _authenticatedHeaders(transferSecret),
    );
    return RemoteSyncJson.parseSessionState(json);
  }

  Future<WebSocket?> openKeepAlive(
    String baseUrl,
    String sessionId,
    String transferSecret,
  ) async {
    final httpClient = keepAliveHttpClient;
    if (httpClient == null) return null;
    final root = Uri.parse(_requireSecureBaseUrl(baseUrl));
    final uri = root.replace(
      scheme: root.scheme == 'https' ? 'wss' : 'ws',
      path: '/remote-sync/keepalive',
      queryParameters: {'sessionId': sessionId},
    );
    final socket = await WebSocket.connect(
      uri.toString(),
      headers: _authenticatedHeaders(transferSecret),
      customClient: httpClient,
    );
    socket.listen((_) {}, onError: (Object _) {});
    return socket;
  }

  Future<RemoteSyncExecutionResult> uploadSnapshot(
    String baseUrl,
    String sessionId,
    String transferSecret,
    File snapshot,
  ) async {
    if (await snapshot.length() > _maxTransferBytes) {
      throw const HttpException(
        'Remote sync upload exceeds the transfer limit',
      );
    }
    final bytes = await snapshot.readAsBytes();
    if (bytes.length > _maxTransferBytes) {
      throw const HttpException(
        'Remote sync upload exceeds the transfer limit',
      );
    }
    final uri = _requestUri(baseUrl, '/remote-sync/upload', sessionId);
    final response = await transport(
      RemoteSyncHttpRequest(
        method: 'PUT',
        uri: uri,
        headers: _authenticatedHeaders(transferSecret),
        body: bytes,
      ),
    );
    final json = _decodeJsonResponse(response, uri);
    return RemoteSyncExecutionResult(
      message: json['message'] is String ? json['message']! as String : '',
      report: json['report'] is Map
          ? Map<String, Object?>.from(json['report']! as Map)
          : null,
    );
  }

  Future<File> downloadSnapshot(
    String baseUrl,
    String sessionId,
    String transferSecret, {
    required Directory destinationDirectory,
  }) async {
    final uri = _requestUri(baseUrl, '/remote-sync/download', sessionId);
    final response = await transport(
      RemoteSyncHttpRequest(
        method: 'GET',
        uri: uri,
        headers: _authenticatedHeaders(transferSecret),
        body: Uint8List(0),
      ),
    );
    if (response.statusCode >= 300) {
      throw HttpException(
        _responseError(response, 'Remote sync download failed'),
        uri: uri,
      );
    }
    if (response.body.length > _maxTransferBytes) {
      throw const HttpException(
        'Remote sync download exceeds the transfer limit',
      );
    }
    final directory = await destinationDirectory.createTemp(
      'uiptv-remote-download-',
    );
    final file = File('${directory.path}/snapshot.db');
    await file.writeAsBytes(response.body, flush: true);
    return file;
  }

  Future<void> completeSession(
    String baseUrl,
    String sessionId,
    String transferSecret, {
    required bool success,
    required String message,
  }) async {
    await _sendJson(
      baseUrl,
      '/remote-sync/complete',
      method: 'POST',
      query: {'sessionId': sessionId},
      headers: _authenticatedHeaders(transferSecret),
      jsonBody: {
        'sessionId': sessionId,
        'success': success,
        'message': message,
      },
    );
  }

  Future<Map<String, Object?>> _sendJson(
    String baseUrl,
    String path, {
    String method = 'GET',
    Map<String, String> query = const {},
    Map<String, String> headers = const {},
    Map<String, Object?>? jsonBody,
  }) async {
    final root = _requireSecureBaseUrl(baseUrl);
    final uri = Uri.parse('$root$path')
        .replace(queryParameters: query.isEmpty ? null : query);
    final mergedHeaders = <String, String>{...headers};
    var body = Uint8List(0);
    if (jsonBody != null) {
      mergedHeaders['Content-Type'] = 'application/json';
      body = Uint8List.fromList(utf8.encode(jsonEncode(jsonBody)));
    }
    final response = await transport(
      RemoteSyncHttpRequest(
        method: method,
        uri: uri,
        headers: mergedHeaders,
        body: body,
      ),
    );
    return _decodeJsonResponse(response, uri);
  }

  Uri _requestUri(String baseUrl, String path, String sessionId) {
    final root = _requireSecureBaseUrl(baseUrl);
    return Uri.parse('$root$path')
        .replace(queryParameters: {'sessionId': sessionId});
  }

  Map<String, String> _authenticatedHeaders(String transferSecret) {
    if (transferSecret.trim().isEmpty) {
      throw ArgumentError.value(
        transferSecret,
        'transferSecret',
        'is required',
      );
    }
    return {sessionSecretHeader: transferSecret};
  }

  Map<String, Object?> _decodeJsonResponse(
    RemoteSyncHttpResponse response,
    Uri uri,
  ) {
    if (response.statusCode >= 300) {
      throw HttpException(
        _responseError(response, 'Remote sync request failed'),
        uri: uri,
      );
    }
    if (response.body.isEmpty) return const {};
    final decoded = jsonDecode(utf8.decode(response.body));
    if (decoded is! Map) {
      throw const FormatException('Remote sync response must be a JSON object');
    }
    return Map<String, Object?>.from(decoded);
  }

  String _responseError(RemoteSyncHttpResponse response, String fallback) {
    final body = utf8.decode(response.body, allowMalformed: true).trim();
    return body.isNotEmpty
        ? body
        : '$fallback with status ${response.statusCode}';
  }
}
