import 'package:shelf/shelf.dart';

import 'http_proxy_stream_server.dart';

/// Adapts the streaming proxy to the Dart application's Shelf transport.
class HttpProxyStreamShelfHandler {
  const HttpProxyStreamShelfHandler(this.proxy);

  final HttpProxyStreamServer proxy;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    if (path != '/proxy-stream' && !path.startsWith('/proxy-stream/')) {
      return Response.notFound('');
    }
    final result = await proxy.handleRequest(
      method: request.method,
      requestUri: request.requestedUri,
      headers: request.headers,
    );
    return Response(
      result.statusCode,
      body: result.body,
      headers: result.headers,
      context: const {'shelf.io.buffer_output': false},
    );
  }
}
