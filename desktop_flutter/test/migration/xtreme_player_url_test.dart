import 'package:desktop_flutter/backend/xtreme_player_url.dart';
import 'package:test/test.dart';

void main() {
  const resolver = XtremePlayerUrl();

  test('builds live URL from player API base and encodes credentials', () {
    expect(
      resolver.resolve(
        action: 'itv',
        baseUrl: 'https://provider.test/player_api.php?username=old',
        username: 'user name',
        password: 'p@ss',
        channelId: '42',
        command: 'ffmpeg https://old.test/live/42.ts?token=x',
      ),
      'https://provider.test/live/user%20name/p%40ss/42.ts',
    );
  });

  test('uses movie and series stream paths and default extensions', () {
    expect(
      resolver.resolve(
        action: 'vod',
        baseUrl: 'https://provider.test',
        username: 'u',
        password: 'p',
        channelId: 'movie-1',
        command: '',
      ),
      'https://provider.test/movie/u/p/movie-1.mp4',
    );
    expect(
      resolver.resolve(
        action: 'itv',
        baseUrl: 'https://provider.test/',
        username: 'u',
        password: 'p',
        channelId: 'episode-1',
        command: '',
        parentSeriesId: 'show-1',
      ),
      'https://provider.test/series/u/p/episode-1.mp4',
    );
  });

  test('falls back to command when required account values are missing', () {
    expect(
      resolver.resolve(
        action: 'itv',
        baseUrl: 'https://provider.test',
        username: '',
        password: 'p',
        channelId: '42',
        command: 'https://fallback.test/live.ts',
      ),
      'https://fallback.test/live.ts',
    );
  });
}
