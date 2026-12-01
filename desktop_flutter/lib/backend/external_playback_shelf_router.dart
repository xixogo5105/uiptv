import 'dart:async';

import 'package:shelf/shelf.dart';

import 'binge_watch_shelf_handler.dart';
import 'http_proxy_stream_shelf_handler.dart';
import 'iptv_m3u8_shelf_handler.dart';
import 'm3u8_playlist_shelf_handler.dart';
import 'published_m3u8_shelf_handler.dart';

/// Composes the migrated public playback, proxy and remote-sync Shelf routes.
class ExternalPlaybackShelfRouter {
  const ExternalPlaybackShelfRouter({
    required this.iptvM3u8,
    required this.bingeWatch,
    required this.publishedM3u8,
    required this.playlist,
    required this.proxy,
    required this.remoteSync,
  });

  final IptvM3u8ShelfHandler iptvM3u8;
  final BingeWatchShelfHandler bingeWatch;
  final PublishedM3u8ShelfHandler publishedM3u8;
  final M3u8PlaylistShelfHandler playlist;
  final HttpProxyStreamShelfHandler proxy;
  final Handler remoteSync;

  FutureOr<Response> call(Request request) {
    final path = request.requestedUri.path;
    if (path == '/iptv.m3u8' || path == '/iptv.m3u') {
      return iptvM3u8.call(request);
    }
    if (path == '/bingewatch.m3u8' ||
        path == '/bingwatch' ||
        path.startsWith('/bingwatch/')) {
      return bingeWatch.call(request);
    }
    if (path == '/bookmarks.m3u8' || path == '/bookmarkEntry.ts') {
      return publishedM3u8.call(request);
    }
    if (path == '/playlist.m3u8') return playlist.call(request);
    if (path == '/proxy-stream' || path.startsWith('/proxy-stream/')) {
      return proxy.call(request);
    }
    if (path.startsWith('/remote-sync/')) return remoteSync(request);
    return Response.notFound('');
  }
}
