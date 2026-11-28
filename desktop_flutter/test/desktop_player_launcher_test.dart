import 'dart:convert';

import 'package:desktop_flutter/player/desktop_player_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DesktopPlayerLauncher', () {
    test('parses configured executable and quoted arguments like JavaFX', () {
      expect(
        DesktopPlayerLauncher.configuredPlayerArguments(
          '"/Applications/VLC Player.app/Contents/MacOS/VLC" --fullscreen "--title=My Player"',
          'http://127.0.0.1/live/stream.m3u8?token=abc',
        ),
        [
          '/Applications/VLC Player.app/Contents/MacOS/VLC',
          '--fullscreen',
          '--title=My Player',
          'http://127.0.0.1/live/stream.m3u8?token=abc',
        ],
      );
    });

    test('preserves JavaFX tokenization for unquoted command values', () {
      expect(
        DesktopPlayerLauncher.configuredPlayerArguments(
          'mpv --profile high-quality',
          'https://media.example/stream.m3u8',
        ),
        [
          'mpv',
          '--profile',
          'high-quality',
          'https://media.example/stream.m3u8',
        ],
      );
    });

    test('builds the JavaFX launch payload on the configured public port', () {
      final uri = DesktopPlayerLauncher.channelBrowserUri(
        serverPort: 8899,
        accountId: 'account-db-id',
        categoryId: 'category-db-id',
        channelDbId: '',
        channelReference: 'opaque-playback-reference',
        channelName: 'Example channel',
        channelLogo: 'https://logo.example/channel.png',
        mode: 'ITV',
      );
      final launch = uri.queryParameters['launch']!;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(launch))),
      ) as Map<String, dynamic>;

      expect(uri.origin, 'http://127.0.0.1:8899');
      expect(uri.path, '/index.html');
      expect(uri.queryParameters['playerOnly'], '1');
      expect(uri.queryParameters['v'], DesktopPlayerLauncher.webPlayerVersion);
      expect(payload['mode'], 'itv');
      expect(payload['accountId'], 'account-db-id');
      expect(payload['categoryId'], 'category-db-id');
      expect((payload['channel'] as Map)['dbId'], '');
      expect(
        (payload['channel'] as Map)['channelId'],
        'opaque-playback-reference',
      );
    });

    test('uses the existing browser bookmark query route', () {
      final uri = DesktopPlayerLauncher.bookmarkBrowserUri(
        serverPort: 8888,
        bookmarkId: 'bookmark-db-id',
        mode: 'series',
      );

      expect(uri.origin, 'http://127.0.0.1:8888');
      expect(uri.queryParameters['bookmarkId'], 'bookmark-db-id');
      expect(uri.queryParameters['mode'], 'series');
      expect(uri.queryParameters['playerOnly'], '1');
    });
  });
}
