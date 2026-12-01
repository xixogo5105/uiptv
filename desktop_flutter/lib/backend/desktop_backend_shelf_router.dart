import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'external_playback_shelf_router.dart';
import 'static_asset_http.dart';

/// Top-level Shelf routing corresponding to UIptvServer's Java servlet map.
///
/// Domain handlers are injected so this router cannot accidentally fabricate
/// application responses when a route has not been connected to a service.
class DesktopBackendShelfRouter {
  static const legacyJsonPaths = <String>{
    '/accounts',
    '/categories',
    '/channels',
    '/seriesEpisodes',
    '/seriesDetails',
    '/bingeWatchSession',
    '/watchingNow',
    '/liveGuide',
    '/playerEpg',
    '/watchingNowSeriesEpisodes',
    '/watchingNowSeriesAction',
    '/watchingNowVod',
    '/watchingNowVodAction',
    '/vodDetails',
    '/player',
    '/bookmarks',
    '/config',
  };

  const DesktopBackendShelfRouter({
    this.playback,
    this.playbackRoutes = const {},
    required this.desktopApiGateway,
    required this.legacyRoutes,
    required this.assets,
  });

  final ExternalPlaybackShelfRouter? playback;
  final Map<String, Handler> playbackRoutes;
  final Handler desktopApiGateway;
  final Map<String, Handler> legacyRoutes;
  final StaticAssetHttpServer assets;

  FutureOr<Response> call(Request request) {
    final path = request.requestedUri.path;
    if (_isPlaybackPath(path)) {
      final route = _playbackRoute(path);
      if (route != null) return route(request);
      final handler = playback;
      if (handler != null) return handler.call(request);
      return Response(
        HttpStatus.notImplemented,
        body: 'Playback route is not connected to a backend handler.',
        headers: const {'Content-Type': 'text/plain; charset=utf-8'},
      );
    }
    if (path.startsWith('/api/v1/')) return desktopApiGateway(request);

    final legacy = _legacyRoute(path);
    if (legacy != null) return legacy(request);
    if (_isLegacyPath(path)) {
      return Response(
        HttpStatus.notImplemented,
        body: 'Legacy route is not connected to a backend handler.',
        headers: const {'Content-Type': 'text/plain; charset=utf-8'},
      );
    }

    final assetKind = _assetKind(path);
    if (assetKind != null) return _serveAsset(request, assetKind);

    // Java mounts the SPA at /* after all API and static servlet mappings.
    return _serveAsset(
      request,
      StaticAssetServerKind.spaHtml,
      requestPath: '/index.html',
    );
  }

  Handler? _playbackRoute(String path) {
    final exact = playbackRoutes[path];
    if (exact != null) return exact;
    for (final entry in playbackRoutes.entries) {
      final pattern = entry.key;
      if (pattern.endsWith('*') &&
          path.startsWith(pattern.substring(0, pattern.length - 1))) {
        return entry.value;
      }
    }
    return null;
  }

  Handler? _legacyRoute(String path) {
    final exact = legacyRoutes[path];
    if (exact != null) return exact;
    if (path.startsWith('/player/')) {
      return legacyRoutes['/player/'] ?? legacyRoutes['/player/*'];
    }
    return null;
  }

  bool _isLegacyPath(String path) =>
      legacyJsonPaths.contains(path) || path.startsWith('/player/');

  StaticAssetServerKind? _assetKind(String path) {
    if (path == '/' || path == '/index.html' || path == '/drm.html') {
      return StaticAssetServerKind.spaHtml;
    }
    if (path == '/manifest.json' || path == '/epg-labels.json') {
      return StaticAssetServerKind.manifest;
    }
    if (path == '/sw.js' ||
        path.startsWith('/javascript/') ||
        path.startsWith('/js/')) {
      return StaticAssetServerKind.javascript;
    }
    if (path.startsWith('/css/')) return StaticAssetServerKind.css;
    if (path.startsWith('/images/')) return StaticAssetServerKind.image;
    if (path == '/icon.ico' ||
        path == '/icon.png' ||
        path == '/icon-192.png' ||
        path == '/icon-512.png' ||
        path == '/icon-maskable-512.png') {
      return StaticAssetServerKind.icon;
    }
    return null;
  }

  Future<Response> _serveAsset(
    Request request,
    StaticAssetServerKind kind, {
    String? requestPath,
  }) async {
    final result = await assets.handle(
      server: kind,
      requestPath:
          requestPath ??
          (kind == StaticAssetServerKind.spaHtml
              ? '/index.html'
              : request.requestedUri.path),
      method: request.method,
    );
    return Response(
      result.statusCode,
      body: result.body,
      headers: {
        if (result.contentType != null) 'Content-Type': result.contentType!,
        if (result.allow != null) 'Allow': result.allow!,
      },
    );
  }

  bool _isPlaybackPath(String path) =>
      path == '/iptv.m3u8' ||
      path == '/iptv.m3u' ||
      path == '/bingewatch.m3u8' ||
      path == '/bingwatch' ||
      path.startsWith('/bingwatch/') ||
      path == '/bookmarks.m3u8' ||
      path == '/bookmarkEntry.ts' ||
      path == '/playlist.m3u8' ||
      path == '/proxy-stream' ||
      path.startsWith('/proxy-stream/') ||
      path.startsWith('/provider-playback/') ||
      path.startsWith('/remote-sync/');
}
