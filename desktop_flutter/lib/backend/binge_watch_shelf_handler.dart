import 'package:shelf/shelf.dart';

import 'binge_watch_http.dart';

/// Exposes the public binge-watch playlist and episode redirect routes.
class BingeWatchShelfHandler {
  const BingeWatchShelfHandler({
    required this.playlist,
    required this.entry,
  });

  final DesktopBingeWatchPlaylistHandler playlist;
  final DesktopBingeWatchEntryHandler entry;

  Response call(Request request) {
    final uri = request.requestedUri;
    final path = uri.path;
    if (path == '/bingewatch.m3u8') {
      return _handlePlaylist(request, uri.toString());
    }
    if (path == '/bingwatch' || path.startsWith('/bingwatch/')) {
      return _handleEntry(request, uri.toString());
    }
    return Response.notFound('');
  }

  Response _handlePlaylist(Request request, String requestTarget) {
    final result = playlist.handle(requestTarget);
    if (result.statusCode != 200) return Response(result.statusCode);
    if (request.method != 'GET') {
      return Response(
        405,
        headers: const {'Allow': 'GET'},
      );
    }
    return Response(
      200,
      body: result.body,
      headers: const {
        'Content-Type': 'vnd.apple.mpegurl',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET',
        'Access-Control-Allow-Headers': '*',
      },
    );
  }

  Response _handleEntry(Request request, String requestTarget) {
    final result = entry.handle(
      requestTarget: requestTarget,
      method: request.method,
    );
    if (result.statusCode == 405) {
      return Response(
        405,
        headers: const {'Allow': 'GET, HEAD'},
      );
    }
    if (result.location != null) {
      return Response(
        result.statusCode,
        headers: {'Location': result.location!},
      );
    }
    if (result.body.isEmpty) return Response(result.statusCode);
    return Response(
      result.statusCode,
      body: result.body,
      headers: const {
        'Content-Type': 'text/plain; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
      },
    );
  }
}
