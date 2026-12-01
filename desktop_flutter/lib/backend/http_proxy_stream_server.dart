import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'http_proxy_safety_helpers.dart';

class ProxyUpstreamRequestOptions {
  const ProxyUpstreamRequestOptions({this.responseTimeout});

  /// A null timeout lets long running IPTV streams remain open while idle.
  final Duration? responseTimeout;
}

class ProxyRequestValidation {
  const ProxyRequestValidation({
    required this.statusCode,
    required this.allowHeader,
    required this.contactUpstream,
  });

  final int statusCode;
  final String allowHeader;
  final bool contactUpstream;
}

class ProxyStreamHttpResponse {
  const ProxyStreamHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

/// HTTP proxy request handling shared by embedded and standalone Dart servers.
class HttpProxyStreamServer {
  HttpProxyStreamServer({
    HttpProxySafetyHelpers? helpers,
    this.targetUrlValidator,
    HttpClient? client,
    this.requestOptions = const ProxyUpstreamRequestOptions(),
  }) : helpers = helpers ?? const HttpProxySafetyHelpers(),
       _client = client ?? HttpClient();

  static const maxSourceUrlLength = 8192;
  static const maxPlaylistBytes = 4 * 1024 * 1024;
  static const maxRedirects = 10;

  final HttpProxySafetyHelpers helpers;
  final bool Function(String url)? targetUrlValidator;
  final ProxyUpstreamRequestOptions requestOptions;
  final HttpClient _client;

  ProxyRequestValidation validateRequest({
    required String method,
    required String? source,
  }) {
    final normalizedMethod = method.toUpperCase();
    if (normalizedMethod == 'OPTIONS') {
      return const ProxyRequestValidation(
        statusCode: HttpStatus.noContent,
        allowHeader: 'GET, HEAD, OPTIONS',
        contactUpstream: false,
      );
    }
    if (normalizedMethod != 'GET' && normalizedMethod != 'HEAD') {
      return const ProxyRequestValidation(
        statusCode: HttpStatus.methodNotAllowed,
        allowHeader: 'GET, HEAD, OPTIONS',
        contactUpstream: false,
      );
    }
    if (source == null || source.trim().isEmpty) {
      return const ProxyRequestValidation(
        statusCode: HttpStatus.badRequest,
        allowHeader: 'GET, HEAD, OPTIONS',
        contactUpstream: false,
      );
    }
    final normalizedSource = source.trim();
    if (normalizedSource.length > maxSourceUrlLength ||
        !_isAllowedTarget(normalizedSource)) {
      return const ProxyRequestValidation(
        statusCode: HttpStatus.badRequest,
        allowHeader: 'GET, HEAD, OPTIONS',
        contactUpstream: false,
      );
    }
    return const ProxyRequestValidation(
      statusCode: HttpStatus.ok,
      allowHeader: 'GET, HEAD, OPTIONS',
      contactUpstream: true,
    );
  }

  Future<void> handle(HttpRequest request) async {
    final requestHeaders = <String, String>{};
    request.headers.forEach((name, values) {
      if (values.isNotEmpty) requestHeaders[name.toLowerCase()] = values.first;
    });
    final result = await handleRequest(
      method: request.method,
      requestUri: request.uri,
      headers: requestHeaders,
    );
    request.response.statusCode = result.statusCode;
    result.headers.forEach(request.response.headers.set);
    try {
      await result.body.pipe(request.response);
    } on Object {
      try {
        await request.response.close();
      } on Object {
        // The client may have disconnected while the upstream response failed.
      }
    }
  }

  Future<ProxyStreamHttpResponse> handleRequest({
    required String method,
    required Uri requestUri,
    required Map<String, String> headers,
  }) async {
    final source = requestUri.queryParameters['src'];
    final validation = validateRequest(method: method, source: source);
    final responseHeaders = _corsHeaders();
    if (method.toUpperCase() == 'OPTIONS') {
      responseHeaders['Allow'] = validation.allowHeader;
      return ProxyStreamHttpResponse(
        statusCode: validation.statusCode,
        headers: responseHeaders,
        body: const Stream<List<int>>.empty(),
      );
    }
    if (!validation.contactUpstream) {
      if (validation.statusCode == HttpStatus.methodNotAllowed) {
        responseHeaders['Allow'] = validation.allowHeader;
      }
      return ProxyStreamHttpResponse(
        statusCode: validation.statusCode,
        headers: responseHeaders,
        body: const Stream<List<int>>.empty(),
      );
    }

    try {
      return await _proxyRequest(
        method: method,
        headers: headers,
        source: source!.trim(),
      );
    } on _PlaylistTooLarge {
      return ProxyStreamHttpResponse(
        statusCode: HttpStatus.requestEntityTooLarge,
        headers: responseHeaders,
        body: const Stream<List<int>>.empty(),
      );
    } on Object {
      return ProxyStreamHttpResponse(
        statusCode: HttpStatus.badGateway,
        headers: responseHeaders,
        body: const Stream<List<int>>.empty(),
      );
    }
  }

  Future<void> close({bool force = false}) async {
    _client.close(force: force);
  }

  Future<ProxyStreamHttpResponse> _proxyRequest({
    required String method,
    required Map<String, String> headers,
    required String source,
  }) async {
    final originalAuthority = helpers.authorityOf(source);
    final cookies = helpers.createCookieJar();
    var currentUrl = source;
    HttpClientResponse? upstream;

    for (var redirect = 0; redirect <= maxRedirects; redirect++) {
      if (!_isAllowedTarget(currentUrl)) {
        throw const HttpException('Proxy target rejected');
      }
      final currentUri = Uri.parse(currentUrl);
      cookies.scopeTo('${currentUri.scheme}://${helpers.authorityOf(currentUrl)}');
      final forwardedHeaders = <String, String?>{
        'Accept': headers[HttpHeaders.acceptHeader],
        'Range': headers[HttpHeaders.rangeHeader],
        'Origin': headers['origin'],
        'Referer': headers[HttpHeaders.refererHeader],
      };
      final upstreamHeaders = helpers.buildUpstreamHeaders(
        currentUrl: currentUrl,
        cookies: cookies,
        forwardedHeaders: forwardedHeaders,
      );
      final upstreamRequest = await _client.openUrl(method.toUpperCase(), currentUri);
      upstreamRequest.followRedirects = false;
      for (final entry in upstreamHeaders.entries) {
        upstreamRequest.headers.set(entry.key, entry.value);
      }
      final preservedHost = helpers.redirectHostHeader(
        originalAuthority,
        currentUrl,
      );
      if (preservedHost.isNotEmpty) {
        upstreamRequest.headers.set(HttpHeaders.hostHeader, preservedHost);
      }
      final upstreamResponse = upstreamRequest.close();
      upstream = requestOptions.responseTimeout == null
          ? await upstreamResponse
          : await upstreamResponse.timeout(requestOptions.responseTimeout!);
      helpers.collectCookies(_responseHeaders(upstream.headers), cookies);

      final location = upstream.headers.value(HttpHeaders.locationHeader);
      if (upstream.statusCode >= 300 &&
          upstream.statusCode <= 399 &&
          location != null) {
        final nextUrl = helpers.resolveRedirect(
          currentUrl,
          location,
          targetUrlValidator: targetUrlValidator,
        );
        if (nextUrl == null || !_isAllowedTarget(nextUrl)) {
          throw const HttpException('Unsafe proxy redirect');
        }
        currentUrl = nextUrl;
        continue;
      }
      break;
    }

    if (upstream == null) {
      throw const HttpException('Missing upstream response');
    }
    if (upstream.statusCode >= 300 && upstream.statusCode <= 399) {
      throw const HttpException('Too many proxy redirects');
    }

    final isPlaylist = helpers.shouldRewriteHlsPlaylist(
      requestUrl: currentUrl,
      contentType: upstream.headers.contentType?.mimeType,
      statusCode: upstream.statusCode,
    );
    if (isPlaylist && method.toUpperCase() != 'HEAD') {
      final body = await _readPlaylistBody(upstream);
      final rewritten = helpers.rewriteHlsPlaylist(
        utf8.decode(body, allowMalformed: true),
        currentUrl,
      );
      final bytes = utf8.encode(rewritten ?? utf8.decode(body, allowMalformed: true));
      final responseHeaders = _copyResponseHeaders(upstream.headers)
        ..[HttpHeaders.cacheControlHeader] = 'no-cache'
        ..[HttpHeaders.pragmaHeader] = 'no-cache'
        ..[HttpHeaders.contentLengthHeader] = '${bytes.length}'
        ..addAll(_corsHeaders());
      return ProxyStreamHttpResponse(
        statusCode: upstream.statusCode,
        headers: responseHeaders,
        body: Stream<List<int>>.value(bytes),
      );
    }

    final responseHeaders = _copyResponseHeaders(upstream.headers)
      ..addAll(_corsHeaders());
    if (method.toUpperCase() == 'HEAD') {
      await upstream.drain<void>();
      return ProxyStreamHttpResponse(
        statusCode: upstream.statusCode,
        headers: responseHeaders,
        body: const Stream<List<int>>.empty(),
      );
    }
    return ProxyStreamHttpResponse(
      statusCode: upstream.statusCode,
      headers: responseHeaders,
      body: _bodyStream(upstream),
    );
  }

  Future<List<int>> _readPlaylistBody(HttpClientResponse response) async {
    final body = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in _bodyStream(response)) {
      length += chunk.length;
      if (length > maxPlaylistBytes) {
        throw const _PlaylistTooLarge();
      }
      body.add(chunk);
    }
    return body.takeBytes();
  }

  Stream<List<int>> _bodyStream(HttpClientResponse response) {
    final timeout = requestOptions.responseTimeout;
    return timeout == null ? response : response.timeout(timeout);
  }

  bool _isAllowedTarget(String url) =>
      targetUrlValidator?.call(url) ?? helpers.isAllowedTargetUrl(url);

  Map<String, List<String>?> _responseHeaders(HttpHeaders headers) {
    final result = <String, List<String>?>{};
    headers.forEach((name, values) => result[name] = values);
    return result;
  }

  Map<String, String> _copyResponseHeaders(HttpHeaders source) {
    final result = <String, String>{};
    for (final name in const [
      HttpHeaders.acceptRangesHeader,
      HttpHeaders.cacheControlHeader,
      'content-disposition',
      HttpHeaders.contentLengthHeader,
      HttpHeaders.contentRangeHeader,
      HttpHeaders.contentTypeHeader,
      HttpHeaders.etagHeader,
      HttpHeaders.lastModifiedHeader,
    ]) {
      final values = source[name];
      if (values != null && values.isNotEmpty) {
        result[name] = values.join(', ');
      }
    }
    return result;
  }

  Map<String, String> _corsHeaders() => {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
    'Access-Control-Allow-Headers': 'Range, Origin, Accept',
    'Access-Control-Expose-Headers':
        'Accept-Ranges, Content-Length, Content-Range, Content-Type',
  };
}

class _PlaylistTooLarge implements Exception {
  const _PlaylistTooLarge();
}
