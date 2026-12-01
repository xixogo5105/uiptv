import 'package:desktop_flutter/backend/hls_playlist_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('HlsPlaylistResolverTest', () {
    test(
      'resolveHlsPlaylistChain_followsHighestBandwidthVariantAndPreservesQuery',
      () async {
        final calls = <String>[];
        Future<HlsTextResponse> fetch(String uri) async {
          calls.add(uri);
          if (uri == 'http://cdn.test/master.m3u8?token=abc') {
            return const HlsTextResponse(
              requestUri: 'http://cdn.test/path/master.m3u8?token=abc',
              statusCode: 200,
              body: '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1000
low/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000
high/index.m3u8
''',
            );
          }
          return const HlsTextResponse(
            requestUri: 'http://cdn.test/path/high/index.m3u8?token=abc',
            statusCode: 200,
            body: '#EXTM3U\n#EXTINF:1,\nsegment.ts',
          );
        }

        final resolved = await HlsPlaylistResolver.resolveHlsPlaylistChain(
          'http://cdn.test/master.m3u8?token=abc',
          headers: const {'User-Agent': 'test'},
          maxDepth: 4,
          fetch: fetch,
        );

        expect(resolved, 'http://cdn.test/path/high/index.m3u8?token=abc');
        expect(calls, [
          'http://cdn.test/master.m3u8?token=abc',
          'http://cdn.test/path/high/index.m3u8?token=abc',
        ]);
      },
    );

    test('resolveHlsPlaylistChain_returnsOriginalForTerminalInvalidOrLoopingInputs', () async {
      Future<HlsTextResponse> failedFetch(String uri) async =>
          HlsTextResponse(requestUri: uri, statusCode: 500, body: '');

      expect(
        await HlsPlaylistResolver.resolveHlsPlaylistChain(
          null,
          headers: const {},
          maxDepth: 2,
          fetch: failedFetch,
        ),
        isNull,
      );
      expect(
        await HlsPlaylistResolver.resolveHlsPlaylistChain(
          '   ',
          headers: const {},
          maxDepth: 2,
          fetch: failedFetch,
        ),
        '   ',
      );
      expect(
        await HlsPlaylistResolver.resolveHlsPlaylistChain(
          'http://cdn.test/video.mp4',
          headers: const {},
          maxDepth: 2,
          fetch: failedFetch,
        ),
        'http://cdn.test/video.mp4',
      );
      expect(
        await HlsPlaylistResolver.resolveHlsPlaylistChain(
          'http://cdn.test/live',
          headers: const {},
          maxDepth: 2,
          fetch: failedFetch,
        ),
        'http://cdn.test/live',
      );
    });
  });
}
