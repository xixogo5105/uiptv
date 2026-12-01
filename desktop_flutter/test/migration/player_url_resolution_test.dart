import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/player_url_resolution.dart';
import 'package:test/test.dart';

void main() {
  const resolution = PlayerUrlResolution();

  Account stalkerAccount(String portal) => Account(
    accountName: 'Fixture',
    dbId: null,
    token: null,
    portalUrl: portal,
    action: AccountAction.itv,
    cacheEnabled: true,
    providerSettings: const {'type': 'STALKER_PORTAL'},
  );

  test(
    'extractPlayableUrl_stripsKnownFfmpegPrefixes_andFallsBackToLastToken',
    () {
      const fixtures = {
        'ffmpeg https://stream.test/a.m3u8': 'https://stream.test/a.m3u8',
        'ffmpeg+https://stream.test/b.m3u8': 'https://stream.test/b.m3u8',
        'ffmpeg%20https://stream.test/c.m3u8': 'https://stream.test/c.m3u8',
        'cmd --flag https://stream.test/d.m3u8': 'https://stream.test/d.m3u8',
      };
      for (final fixture in fixtures.entries) {
        expect(resolution.extractPlayableUrl(fixture.key), fixture.value);
      }
    },
  );

  test(
    'normalizeStreamUrl_rewritesRelativeAndPortalScopedUrls_forStalkerAccounts',
    () {
      final account = stalkerAccount('http://portal.example:8080/c/');
      const fixtures = {
        'https://cdn.example/live/play/1': 'http://cdn.example/live/play/1',
        '/stream/path.m3u8': 'http://portal.example:8080/stream/path.m3u8',
        '//portal.example:8080/live/2': 'http://portal.example:8080/live/2',
        'portal.example:9000/live/3': 'http://portal.example:9000/live/3',
        'stream-token': 'stream-token',
      };
      for (final fixture in fixtures.entries) {
        expect(
          resolution.normalizeStreamUrl(account, fixture.key),
          fixture.value,
        );
      }
    },
  );

  test(
    'resolveBestChannelCmd_prefersFirstUsableLiveCmd_forStalkerLiveChannels',
    () {
      final account = stalkerAccount('http://portal.example/c/');
      const commands = (
        primary: 'ffmpeg http://portal.example/live/stream=&token=bad',
        first: 'ffmpeg http://portal.example/live/12345.ts',
        second: 'http://portal.example/live/67890.ts',
      );

      expect(
        resolution.resolveBestChannelCommand(account, commands),
        'ffmpeg http://portal.example/live/12345.ts',
      );
    },
  );

  test('isUsableLiveCmd_rejectsEmptyStreamParameter', () {
    expect(
      resolution.isUsableLiveCommand(
        'ffmpeg http://portal.example/live/stream=&token=x',
      ),
      isFalse,
    );
    expect(
      resolution.isUsableLiveCommand(
        'ffmpeg http://portal.example/live/stream=1&token=x',
      ),
      isTrue,
    );
  });

  test('isLikelyOnDemandPlaybackUrl_detectsStalkerMoviePlaybackUrls', () {
    expect(
      resolution.isLikelyOnDemandPlaybackUrl(
        'http://portal.test:80/play/movie.php?mac=02%3A00%3A00%3A00%3A00%3A01'
        '&stream=1877383.ts&play_token=fixture&type=series',
      ),
      isTrue,
    );
    expect(
      resolution.isLikelyOnDemandPlaybackUrl(
        'ffmpeg http://portal.example/play/movie.php?stream=123.mkv&type=movie',
      ),
      isTrue,
    );
    expect(
      resolution.isLikelyOnDemandPlaybackUrl(
        'http://portal.example/live/play/12345',
      ),
      isFalse,
    );
  });
}
