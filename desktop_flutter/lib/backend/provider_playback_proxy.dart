import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf.dart';

import 'http_proxy_stream_server.dart';

/// Holds provider URLs only in process memory and gives players opaque handles.
/// This keeps provider credentials out of JSON responses and request URLs.
class ProviderPlaybackProxy {
  ProviderPlaybackProxy({
    required this.proxy,
    DateTime Function()? clock,
    Random? random,
    this.tokenLifetime = const Duration(hours: 8),
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final HttpProxyStreamServer proxy;
  final DateTime Function() _clock;
  final Random _random;
  final Duration tokenLifetime;
  final Map<String, _ProviderPlaybackTarget> _targets = {};

  String issue(String url) {
    _purgeExpired();
    final token = base64Url.encode(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    ).replaceAll('=', '');
    _targets[token] = _ProviderPlaybackTarget(
      url: url,
      expiresAt: _clock().add(tokenLifetime),
    );
    return token;
  }

  Future<Response> handle(Request request) async {
    if (request.method != 'GET' &&
        request.method != 'HEAD' &&
        request.method != 'OPTIONS') {
      return Response(HttpStatus.methodNotAllowed, headers: const {'Allow': 'GET, HEAD, OPTIONS'});
    }
    final token = request.requestedUri.pathSegments.isEmpty
        ? ''
        : request.requestedUri.pathSegments.last;
    final target = _targets[token];
    if (target == null || !target.expiresAt.isAfter(_clock())) {
      _targets.remove(token);
      return Response.notFound('');
    }
    final upstream = await proxy.handleRequest(
      method: request.method,
      requestUri: Uri(path: '/proxy-stream', queryParameters: {'src': target.url}),
      headers: request.headers,
    );
    return Response(
      upstream.statusCode,
      body: upstream.body,
      headers: upstream.headers,
      context: const {'shelf.io.buffer_output': false},
    );
  }

  void _purgeExpired() {
    final now = _clock();
    _targets.removeWhere((_, value) => !value.expiresAt.isAfter(now));
  }
}

class _ProviderPlaybackTarget {
  const _ProviderPlaybackTarget({required this.url, required this.expiresAt});

  final String url;
  final DateTime expiresAt;
}
