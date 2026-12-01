import 'package:desktop_flutter/backend/m3u8_playlist_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpM3u8PlayListServerTest', () {
    test('handle_buildsPlaylistAndRestoresCommand', () {
      const storedCommand = 'http%3A%2F%2Forigin%2Fstream.ts';
      final response = const M3u8PlaylistHttpHandler().handle(
        const M3u8PlaylistRequest(
          accountId: 'acc-1',
          categoryId: 'cat-1',
          channelId: 'ch-1',
          accountName: 'Account "Name"',
          channelName: 'Channel "One"',
          storedCommand: storedCommand,
          playbackCommand: 'http://origin/stream.ts',
        ),
      );

      expect(response.statusCode, 200);
      expect(response.body, contains('#EXTM3U'));
      expect(response.body, contains('http://origin/stream.ts'));
      expect(response.body, contains('tvg-name="Channel \'One\'"'));
      expect(response.body, contains('group-title="Account \'Name\'"'));
      expect(response.restoredCommand, storedCommand);
    });
  });
}
