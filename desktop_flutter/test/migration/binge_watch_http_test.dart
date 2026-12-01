import 'package:desktop_flutter/backend/binge_watch_http.dart';
import 'package:test/test.dart';

void main() {
  group('BingeWatchServerEdgeCaseTest', () {
    test('playlistServer_returns404WhenMissingToken', () {
      final handler = DesktopBingeWatchPlaylistHandler(
        renderPlaylist: (_) => '',
      );

      final response = handler.handle('/bingewatch.m3u8');
      expect(response.statusCode, 404);
    });

    test('entryServer_rejectsUnsupportedMethod_andMissingParams', () {
      final handler = DesktopBingeWatchEntryHandler(
        resolveEpisode: (_, _) => null,
      );

      final post = handler.handle(requestTarget: '/bingwatch', method: 'POST');
      expect(post.statusCode, 405);

      final missing = handler.handle(
        requestTarget: '/bingwatch?token=tok',
        method: 'GET',
      );
      expect(missing.statusCode, 404);
    });

    test('entryServer_handlesResolveFailures', () {
      var calls = 0;
      final handler = DesktopBingeWatchEntryHandler(
        resolveEpisode: (token, episodeId) {
          expect(token, 'tok');
          expect(episodeId, 'ep');
          calls++;
          if (calls == 1) return null;
          throw StateError('boom');
        },
      );

      final notFound = handler.handle(
        requestTarget: '/bingwatch?token=tok&episodeId=ep',
        method: 'GET',
      );
      expect(notFound.statusCode, 404);
      expect(notFound.body, 'Binge watch item not found.');

      final error = handler.handle(
        requestTarget: '/bingwatch?token=tok&episodeId=ep',
        method: 'GET',
      );
      expect(error.statusCode, 502);
      expect(error.body, 'Unable to resolve binge watch episode: boom');
    });

    test('entryServer_redirectsToResolvedPlaybackUrl', () {
      final handler = DesktopBingeWatchEntryHandler(
        resolveEpisode: (token, episodeId) {
          expect(token, 'tok');
          expect(episodeId, 'ep');
          return 'http://stream.example/episode.m3u8';
        },
      );

      final response = handler.handle(
        requestTarget: '/bingwatch?token=tok&episodeId=ep',
        method: 'GET',
      );

      expect(response.statusCode, 307);
      expect(response.location, 'http://stream.example/episode.m3u8');
      expect(response.body, isEmpty);
    });

    test('entryServer_acceptsHeadAndCaseInsensitiveMethods', () {
      final handler = DesktopBingeWatchEntryHandler(
        resolveEpisode: (_, _) => 'http://stream.example/episode.m3u8',
      );

      final head = handler.handle(
        requestTarget: '/bingwatch?token=tok&episodeId=ep',
        method: 'HEAD',
      );
      final lowerCaseGet = handler.handle(
        requestTarget: '/bingwatch?token=tok&episodeId=ep',
        method: 'get',
      );

      expect(head.statusCode, 307);
      expect(head.location, 'http://stream.example/episode.m3u8');
      expect(lowerCaseGet.statusCode, 307);
    });
  });
}
