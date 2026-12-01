import 'package:desktop_flutter/player/desktop_player_launcher.dart';
import 'package:test/test.dart';

void main() {
  const streamUrl = 'https://provider.test/live/channel.m3u8';

  test('testParseCommand', () {
    expect(
      DesktopPlayerLauncher.configuredPlayerArguments(
        'open -a /Applications/Kodi.app/Contents/MacOS/Kodi --args',
        streamUrl,
      ),
      [
        'open',
        '-a',
        '/Applications/Kodi.app/Contents/MacOS/Kodi',
        '--args',
        streamUrl,
      ],
    );
  });

  test('testParseInvalidCommand', () {
    expect(
      () => DesktopPlayerLauncher.configuredPlayerArguments(' ', streamUrl),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message,
          'message',
          'Command cannot be null or empty',
        ),
      ),
    );
  });

  test('testParseCommandWithQuotedPath', () {
    expect(
      DesktopPlayerLauncher.configuredPlayerArguments(
        r'"C:\Program Files\Software\foo.exe" -arg1 -arg2',
        streamUrl,
      ),
      [r'C:\Program Files\Software\foo.exe', '-arg1', '-arg2', streamUrl],
    );
  });

  test('parseCommand_preservesQuotedArgumentsAndEscapedQuotes', () {
    expect(
      DesktopPlayerLauncher.configuredPlayerArguments(
        r'''"/Applications/My Player/player" --title 'A title with spaces' "a\"b"''',
        streamUrl,
      ),
      [
        '/Applications/My Player/player',
        '--title',
        'A title with spaces',
        'a"b',
        streamUrl,
      ],
    );
  });
}
