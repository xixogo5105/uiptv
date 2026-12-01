import 'package:desktop_flutter/backend/binge_watch_http.dart';
import 'package:desktop_flutter/backend/binge_watch_shelf_handler.dart';
import 'package:desktop_flutter/backend/bookmark_m3u8_http.dart';
import 'package:desktop_flutter/backend/external_playback_shelf_router.dart';
import 'package:desktop_flutter/backend/http_proxy_stream_server.dart';
import 'package:desktop_flutter/backend/http_proxy_stream_shelf_handler.dart';
import 'package:desktop_flutter/backend/iptv_m3u8_shelf_handler.dart';
import 'package:desktop_flutter/backend/m3u8_playlist_shelf_handler.dart';
import 'package:desktop_flutter/backend/m3u8_publication_http.dart';
import 'package:desktop_flutter/backend/playback_playlist_application_contract.dart';
import 'package:desktop_flutter/backend/published_m3u8_shelf_handler.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('ExternalPlaybackShelfRouterTest', () {
    test('dispatchesEveryMigratedExternalPlaybackRoute', () async {
      final proxy = HttpProxyStreamServer();
      addTearDown(() => proxy.close(force: true));
      final router = _router(proxy);

      final iptv = await router.call(
        Request('GET', Uri.parse('http://localhost/iptv.m3u8')),
      );
      final binge = await router.call(
        Request('GET', Uri.parse('http://localhost/bingewatch.m3u8?token=t-1')),
      );
      final bookmarks = await router.call(
        Request(
          'GET',
          Uri.parse('http://localhost/bookmarks.m3u8'),
          headers: {'host': 'localhost'},
        ),
      );
      final bookmarkEntry = await router.call(
        Request(
          'GET',
          Uri.parse('http://localhost/bookmarkEntry.ts?bookmarkId=b-1'),
        ),
      );
      final playlist = await router.call(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/playlist.m3u8?accountId=a&categoryId=c&channelId=h',
          ),
        ),
      );
      final proxyMissingSource = await router.call(
        Request('GET', Uri.parse('http://localhost/proxy-stream')),
      );
      final remoteSync = await router.call(
        Request('GET', Uri.parse('http://localhost/remote-sync/health')),
      );
      final missing = await router.call(
        Request('GET', Uri.parse('http://localhost/not-a-route')),
      );

      expect(iptv.statusCode, 200);
      expect(binge.statusCode, 200);
      expect(bookmarks.statusCode, 200);
      expect(bookmarkEntry.statusCode, 307);
      expect(playlist.statusCode, 200);
      expect(proxyMissingSource.statusCode, 400);
      expect(remoteSync.statusCode, 200);
      expect(missing.statusCode, 404);
    });
  });
}

ExternalPlaybackShelfRouter _router(HttpProxyStreamServer proxy) =>
    ExternalPlaybackShelfRouter(
      iptvM3u8: IptvM3u8ShelfHandler(
        publication: IptvM3u8PublicationHandler(
          getPublishedPlaylist: (_) => '#EXTM3U\n',
        ),
      ),
      bingeWatch: BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(
          renderPlaylist: (_) => '#EXTM3U\n',
        ),
        entry: DesktopBingeWatchEntryHandler(
          resolveEpisode: (_, _) => 'http://stream.example/ep.m3u8',
        ),
      ),
      publishedM3u8: PublishedM3u8ShelfHandler(
        bookmarkPlaylist: const BookmarkM3u8HttpHandler(),
        getCategories: () => const [],
        getBookmarks: () => const [
          BookmarkM3u8Item(
            databaseId: 'b-1',
            categoryId: null,
            categoryName: '',
            channelName: 'Episode One',
          ),
        ],
        bookmarkEntry: PublishedM3u8BookmarkEntryHandler(
          findBookmark: (id) =>
              id == 'b-1'
                  ? const PublishedM3u8Bookmark(
                      databaseId: 'b-1',
                      accountId: 'a-1',
                      accountName: 'Account One',
                      categoryTitle: '',
                      channelName: 'Episode One',
                      storedCommand: 'http://stream.example/ep.ts',
                    )
                  : null,
          globalResolutionEnabled: (_) => false,
          resolveMasterPlaylist: (_) => null,
        ),
      ),
      playlist: M3u8PlaylistShelfHandler(
        buildPlaylist: (_, _, _) => const PlaybackPlaylistResultContract(
          filename: 'playlist.m3u8',
          body: '#EXTM3U\n',
        ),
      ),
      proxy: HttpProxyStreamShelfHandler(proxy),
      remoteSync: (_) => Response.ok('health'),
    );
