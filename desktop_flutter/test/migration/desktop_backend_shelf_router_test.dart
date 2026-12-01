import 'package:desktop_flutter/backend/desktop_backend_shelf_router.dart';
import 'package:desktop_flutter/backend/bookmark_m3u8_http.dart';
import 'package:desktop_flutter/backend/binge_watch_http.dart';
import 'package:desktop_flutter/backend/binge_watch_shelf_handler.dart';
import 'package:desktop_flutter/backend/external_playback_shelf_router.dart';
import 'package:desktop_flutter/backend/http_proxy_stream_server.dart';
import 'package:desktop_flutter/backend/http_proxy_stream_shelf_handler.dart';
import 'package:desktop_flutter/backend/iptv_m3u8_shelf_handler.dart';
import 'package:desktop_flutter/backend/m3u8_playlist_shelf_handler.dart';
import 'package:desktop_flutter/backend/m3u8_publication_http.dart';
import 'package:desktop_flutter/backend/playback_playlist_application_contract.dart';
import 'package:desktop_flutter/backend/published_m3u8_shelf_handler.dart';
import 'package:desktop_flutter/backend/static_asset_http.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('DesktopBackendShelfRouter', () {
    test('dispatches Java legacy routes and desktop API gateway', () async {
      final router = _router();
      for (final path in [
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
        '/player/live',
        '/player/vod',
        '/player/series',
        '/bookmarks',
        '/config',
      ]) {
        final response = await router(
          Request('GET', Uri.parse('http://localhost$path')),
        );
        expect(response.statusCode, 218, reason: path);
      }
      final api = await router(
        Request('GET', Uri.parse('http://localhost/api/v1/settings')),
      );
      expect(api.statusCode, 219);
    });

    test('does not disguise an unmounted Java API as the SPA page', () async {
      final router = _router()..legacyRoutes.clear();
      final response = await router(
        Request('GET', Uri.parse('http://localhost/channels')),
      );
      expect(response.statusCode, 501);
    });

    test(
      'serves Java static paths and falls back to SPA for client routes',
      () async {
        final router = _router();
        for (final path in [
          '/',
          '/index.html',
          '/drm.html',
          '/manifest.json',
          '/epg-labels.json',
          '/sw.js',
          '/icon.ico',
          '/icon.png',
          '/icon-192.png',
          '/icon-512.png',
          '/icon-maskable-512.png',
          '/javascript/spa.js',
          '/css/uiptv.css',
          '/images/broadcast-on.svg',
        ]) {
          final response = await router(
            Request('GET', Uri.parse('http://localhost$path')),
          );
          expect(response.statusCode, 200, reason: path);
        }
        final legacyAlias = await router(
          Request('GET', Uri.parse('http://localhost/js/spa.js')),
        );
        expect(legacyAlias.statusCode, 404);
        final fallback = await router(
          Request('GET', Uri.parse('http://localhost/watch')),
        );
        expect(fallback.statusCode, 200);
      },
    );
  });
}

ExternalPlaybackShelfRouter _playback() => ExternalPlaybackShelfRouter(
  iptvM3u8: IptvM3u8ShelfHandler(
    publication: IptvM3u8PublicationHandler(getPublishedPlaylist: (_) => ''),
  ),
  bingeWatch: BingeWatchShelfHandler(
    playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
    entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
  ),
  publishedM3u8: PublishedM3u8ShelfHandler(
    bookmarkPlaylist: const BookmarkM3u8HttpHandler(),
    getCategories: () => const [],
    getBookmarks: () => const [],
    bookmarkEntry: const PublishedM3u8BookmarkEntryHandler(
      findBookmark: _noBookmark,
      resolveMasterPlaylist: _noPlaylist,
      globalResolutionEnabled: _resolutionDisabled,
    ),
  ),
  playlist: M3u8PlaylistShelfHandler(
    buildPlaylist: (_, _, _) => const PlaybackPlaylistResultContract(
      filename: 'empty.m3u8',
      body: '#EXTM3U',
    ),
  ),
  proxy: HttpProxyStreamShelfHandler(HttpProxyStreamServer()),
  remoteSync: (_) => Response.notFound(''),
);

PublishedM3u8Bookmark? _noBookmark(String _) => null;
String? _noPlaylist(String _) => null;
bool _resolutionDisabled(PublishedM3u8Bookmark _) => false;

DesktopBackendShelfRouter _router() {
  final routePaths = <String>[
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
    '/bookmarks',
    '/config',
  ];
  return DesktopBackendShelfRouter(
    playback: _playback(),
    desktopApiGateway: (_) => Response(219),
    legacyRoutes: {
      for (final path in routePaths) path: (_) => Response(218),
      '/player/': (_) => Response(218),
      '/player': (_) => Response(218),
    },
    assets: StaticAssetHttpServer(webRootPath: () => 'assets/web'),
  );
}
