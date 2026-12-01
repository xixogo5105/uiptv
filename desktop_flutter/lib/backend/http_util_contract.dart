import 'dart:convert';
import 'dart:typed_data';

import 'reload_request_scope.dart';

class HttpUtilRequestOptions {
  const HttpUtilRequestOptions({
    this.followRedirects = true,
    this.readBody = true,
    this.connectTimeoutSeconds,
    this.connectionRequestTimeoutSeconds,
    this.responseTimeoutSeconds,
    this.responseTimeoutDisabled = false,
    this.maxBodyChars = 0,
  });

  final bool followRedirects;
  final bool readBody;
  final int? connectTimeoutSeconds;
  final int? connectionRequestTimeoutSeconds;
  final int? responseTimeoutSeconds;
  final bool responseTimeoutDisabled;
  final int maxBodyChars;

  HttpUtilRequestOptions withMaxBodyChars(int value) => HttpUtilRequestOptions(
    followRedirects: followRedirects,
    readBody: readBody,
    connectTimeoutSeconds: connectTimeoutSeconds,
    connectionRequestTimeoutSeconds: connectionRequestTimeoutSeconds,
    responseTimeoutSeconds: responseTimeoutSeconds,
    responseTimeoutDisabled: responseTimeoutDisabled,
    maxBodyChars: value < 0 ? 0 : value,
  );
  static HttpUtilRequestOptions defaults() =>
      const HttpUtilRequestOptions();
  static HttpUtilRequestOptions streamingProxy() =>
      const HttpUtilRequestOptions(
        followRedirects: false,
        readBody: true,
        responseTimeoutDisabled: true,
      );
}

class HttpUtilResult {
  const HttpUtilResult({
    required this.method,
    required this.finalUri,
    required this.statusCode,
    required this.body,
    required this.requestHeaders,
    required this.responseHeaders,
  });

  final String method;
  final String finalUri;
  final int statusCode;
  final String body;
  final Map<String, List<String>> requestHeaders;
  final Map<String, List<String>> responseHeaders;
}

class HttpUtilRequestConfig {
  const HttpUtilRequestConfig({
    required this.redirectsEnabled,
    required this.connectTimeoutSeconds,
    required this.connectionRequestTimeoutSeconds,
    required this.responseTimeoutSeconds,
    required this.responseTimeoutDisabled,
  });

  final bool redirectsEnabled;
  final int? connectTimeoutSeconds;
  final int? connectionRequestTimeoutSeconds;
  final int? responseTimeoutSeconds;
  final bool responseTimeoutDisabled;
}

class HttpUtilHeader {
  const HttpUtilHeader(this.name, this.value);

  final String name;
  final String value;
}

class HttpUtilRequest {
  const HttpUtilRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
    required this.options,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
  final HttpUtilRequestOptions? options;
}

abstract interface class HttpUtilCancellationDelegate {
  bool cancel(bool mayInterruptIfRunning);
}

class HttpUtilCancellableFuture<T> {
  HttpUtilCancellableFuture();

  HttpUtilCancellationDelegate? _delegate;
  bool _cancelled = false;
  bool _mayInterruptIfRunning = false;

  bool cancel(bool mayInterruptIfRunning) {
    if (_cancelled) return false;
    _cancelled = true;
    _mayInterruptIfRunning = mayInterruptIfRunning;
    _delegate?.cancel(mayInterruptIfRunning);
    return true;
  }

  void setDelegate(HttpUtilCancellationDelegate delegate) {
    _delegate = delegate;
    if (_cancelled) delegate.cancel(_mayInterruptIfRunning);
  }
}

typedef PinnedStreamTransport = Future<HttpUtilResult> Function(
  HttpUtilRequest request,
  List<String> validatedAddresses,
);

class HttpUtilContract {
  const HttpUtilContract();

  Future<HttpUtilResult> openStreamPinned(
    String url, {
    required List<String> validatedAddresses,
    required PinnedStreamTransport transport,
  }) async {
    final uri = toSafeUri(url);
    if (uri.host.isEmpty || validatedAddresses.isEmpty) {
      throw ArgumentError(
        'A host and validated destination address are required',
      );
    }
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return transport(
      HttpUtilRequest(
        method: 'GET',
        uri: uri,
        headers: {'Host': authority},
        body: null,
        options: HttpUtilRequestOptions.streamingProxy(),
      ),
      List.unmodifiable(validatedAddresses),
    );
  }

  String formatHttpLog(
    String requestUrl,
    HttpUtilResult? response,
    Map<String, String> requestParams,
  ) {
    if (response == null) {
      return 'HTTP request log unavailable: response was null';
    }
    final buffer = StringBuffer()
      ..write('HTTP ${nonBlank(response.method, 'GET')} ')
      ..writeln(
        sanitizeUrlForLog(
          nonBlank(response.finalUri, nonBlank(requestUrl, '<unknown>')),
        ),
      )
      ..writeln('Status: ${response.statusCode}');
    if (requestParams.isNotEmpty) {
      final entries = requestParams.entries.toList()
        ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
      buffer
        ..writeln()
        ..writeln('Request Params:');
      for (final entry in entries) {
        final value = isSensitiveQueryKey(entry.key)
            ? '<redacted>'
            : entry.value;
        buffer.writeln('  ${entry.key}=${quote(value)}');
      }
    }
    buffer
      ..writeln()
      ..writeln('Request Headers:');
    _appendHeaders(buffer, response.requestHeaders);
    buffer
      ..writeln()
      ..writeln('Response Headers:');
    _appendHeaders(buffer, response.responseHeaders);
    buffer
      ..writeln()
      ..writeln('Response Body:')
      ..write('  ${abbreviateBody(response.body)}');
    return buffer.toString().trim();
  }

  String sanitizeUrlForLog(String url) {
    if (url.trim().isEmpty) return url;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.hasAuthority && uri.host.isEmpty)) {
      return '<unparseable-url>';
    }
    final result = StringBuffer();
    if (uri.scheme.isNotEmpty) result.write('${uri.scheme}:');
    if (uri.hasAuthority) {
      var authority = uri.authority;
      final at = authority.lastIndexOf('@');
      if (at >= 0) authority = '<redacted>@${authority.substring(at + 1)}';
      result.write('//$authority');
    }
    result.write(uri.path);
    if (uri.hasQuery) result.write('?${_redactQuery(uri.query)}');
    if (uri.hasFragment) result.write('#${uri.fragment}');
    return result.toString();
  }

  HttpUtilRequestConfig buildRequestConfig(HttpUtilRequestOptions options) =>
      HttpUtilRequestConfig(
        redirectsEnabled: options.followRedirects,
        connectTimeoutSeconds: options.connectTimeoutSeconds,
        connectionRequestTimeoutSeconds:
            options.connectionRequestTimeoutSeconds,
        responseTimeoutSeconds: options.responseTimeoutSeconds,
        responseTimeoutDisabled: options.responseTimeoutDisabled,
      );

  String safeMethod(String? value) =>
      value == null || value.trim().isEmpty ? 'GET' : value.trim().toUpperCase();
  Uri toSafeUri(String? value) =>
      _parseSafeUri(value);
  String quote(String? value) => '"${value ?? ''}"';
  String nonBlank(String? value, String fallback) =>
      value == null || value.trim().isEmpty ? fallback : value;
  int resolveTimeoutSeconds(int? value, int fallback) =>
      value != null && value > 0 ? value : fallback;
  HttpUtilRequest buildRequest(
    String url,
    Map<String, String> headers,
    String? method,
    String? body,
    HttpUtilRequestOptions? options,
  ) {
    final normalizedHeaders = <String, String>{};
    for (final entry in headers.entries) {
      normalizedHeaders[entry.key.toLowerCase() == 'content-type'
          ? 'Content-Type'
          : entry.key] = entry.value;
    }
    if (body != null && !normalizedHeaders.containsKey('Content-Type')) {
      normalizedHeaders['Content-Type'] =
          'application/x-www-form-urlencoded';
    }
    return HttpUtilRequest(
      method: safeMethod(method),
      uri: toSafeUri(url),
      headers: normalizedHeaders,
      body: body,
      options: options,
    );
  }
  String readBoundedResponseBody(String body, int maxChars) =>
      body.length <= maxChars
          ? body
          : throw ReloadRequestLimitExceeded(
              'HTTP response body exceeds $maxChars characters',
            );
  String readResponseBody(String? body, HttpUtilRequestOptions options) =>
      !options.readBody || body == null
          ? ''
          : options.maxBodyChars > 0
          ? readBoundedResponseBody(body, options.maxBodyChars)
          : body;
  Map<String, List<String>> headersToMap(List<HttpUtilHeader> headers) =>
      headers.fold(<String, List<String>>{}, (result, header) {
        result.putIfAbsent(header.name, () => <String>[]).add(header.value);
        return result;
      });
  String abbreviateBody(String? body) =>
      _abbreviateBody(body);
  bool isSensitiveHeader(String? name) =>
      name != null && _sensitiveHeaders.contains(name.toLowerCase());
  bool isSensitiveQueryKey(String? name) => name != null &&
      _sensitiveQueryKeys.contains(name.replaceAll('-', '_').toLowerCase());

  static const _sensitiveHeaders = {
    'authorization', 'cookie', 'set-cookie', 'proxy-authorization',
    'x-uiptv-remote-sync-secret',
  };
  static const _sensitiveQueryKeys = {
    'authorization', 'auth', 'cookie', 'key', 'mac', 'pass', 'password',
    'play_token', 'pwd', 'secret', 'session', 'sessionid', 'signature',
    'token', 'user', 'username',
  };

  void _appendHeaders(StringBuffer buffer, Map<String, List<String>> headers) {
    if (headers.isEmpty) {
      buffer.write('  <none>');
      return;
    }
    final entries = headers.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      final rendered = isSensitiveHeader(entry.key)
          ? '<redacted>'
          : entry.value.map(quote).join(', ');
      if (index > 0) buffer.writeln();
      buffer.write('  ${entry.key}: $rendered');
    }
  }

  String _redactQuery(String query) => query.split('&').map((part) {
    final separator = part.indexOf('=');
    final rawKey = separator < 0 ? part : part.substring(0, separator);
    String key;
    try {
      key = Uri.decodeComponent(rawKey.replaceAll('+', ' '));
    } on FormatException {
      key = rawKey;
    }
    return isSensitiveQueryKey(key) ? '$rawKey=<redacted>' : part;
  }).join('&');

  String _abbreviateBody(String? body) {
    if (body == null || body.trim().isEmpty) return '<empty>';
    final normalized = body
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (normalized.codeUnits.any(
      (unit) =>
          (unit < 32 && unit != 9 && unit != 10) ||
          (unit >= 127 && unit <= 159),
    )) {
      return '<binary ${utf8.encode(normalized).length} bytes>';
    }
    if (normalized.length <= 4000) return normalized;
    return '${normalized.substring(0, 4000)}\n... [truncated ${normalized.length - 4000} chars]';
  }
}

Uri _parseSafeUri(String? value) {
  final normalized = value?.trim() ?? '';
  if (normalized.isEmpty) {
    return Uri.parse('http://localhost/empty-url-fallback');
  }
  final uri = Uri.tryParse(normalized);
  if (uri == null) throw FormatException('Invalid URI', normalized);
  if (normalized.contains('|')) {
    return uri.replace(query: uri.query.replaceAll('|', '%7C'));
  }
  return uri;
}

Uint8List httpUtilBytes(String value) => Uint8List.fromList(value.codeUnits);
