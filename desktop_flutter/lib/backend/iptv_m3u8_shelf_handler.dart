import 'dart:io';

import 'package:shelf/shelf.dart';

import 'm3u8_publication_http.dart';

/// Adapts the public Java `/iptv.m3u8` and `/iptv.m3u` routes to Shelf.
///
/// The routes are intentionally limited to GET. The Host header is forwarded
/// unchanged because published playlist entries use it to build their URLs.
class IptvM3u8ShelfHandler {
  const IptvM3u8ShelfHandler({required this.publication});

  final IptvM3u8PublicationHandler publication;

  Response call(Request request) {
    final path = request.requestedUri.path;
    if (path != '/iptv.m3u8' && path != '/iptv.m3u') {
      return Response.notFound('');
    }
    if (request.method != 'GET') {
      return Response(
        HttpStatus.methodNotAllowed,
        headers: const {'Allow': 'GET'},
      );
    }

    final response = publication.handle(
      requestPath: path,
      requestHost: request.headers['host'],
    );
    return Response(
      response.statusCode,
      body: response.body,
      headers: {
        'Content-Type': response.contentType,
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET',
        'Access-Control-Allow-Headers': '*',
      },
    );
  }
}
