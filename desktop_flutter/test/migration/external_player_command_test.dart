import 'dart:io';

import 'package:desktop_flutter/backend/external_player_command.dart';
import 'package:test/test.dart';

void main() {
  test('externalPlayerArgumentsKeepCraftedUrlsInOneArgument', () {
    for (final url in [
      'https://provider.test/live/user/pass/channel name.m3u8?token=a&x=b',
      'https://provider.test/live/"quoted"/index.m3u8',
      'https://provider.test/live/--config=/tmp/evil.m3u8',
      'https://provider.test/live/@name.m3u8',
      'https://user:secret@provider.test/live/channel.m3u8?password=secret',
    ]) {
      final command = ExternalPlayerCommand.forPlayback(
        r'''"C:\Program Files\mpv\mpv.exe" --title "My Player"''',
        url,
      );
      expect(command.arguments, [
        r'C:\Program Files\mpv\mpv.exe',
        '--title',
        'My Player',
        '--',
        url,
      ]);
    }
  });

  test('externalPlayerArgumentsOnlyAddEndOfOptionsForKnownPlayers', () {
    expect(
      ExternalPlayerCommand.forPlayback(
        'open -a /Applications/Kodi.app/Contents/MacOS/Kodi --args',
        'https://provider.test/live/--title',
      ).arguments,
      [
        'open',
        '-a',
        '/Applications/Kodi.app/Contents/MacOS/Kodi',
        '--args',
        'https://provider.test/live/--title',
      ],
    );
  });

  test('externalPlayerCommandRejectsUnsupportedOrMalformedSchemes', () {
    expect(
      () => ExternalPlayerCommand.forPlayback('mpv', '--profile=evil'),
      throwsArgumentError,
    );
    expect(
      () => ExternalPlayerCommand.forPlayback('mpv', 'javascript:alert(1)'),
      throwsArgumentError,
    );
  });

  test('createProcessBuilderDiscardsChildOutputAndMergesEnvironment', () {
    const runner = ExternalPlayerProcessRunner();
    final plan = runner.createLaunchPlan(
      ['player', 'http://example.test/stream'],
      const {'UIPTV_TEST_ENV': '1'},
    );

    expect(plan.arguments, ['player', 'http://example.test/stream']);
    expect(plan.environment['UIPTV_TEST_ENV'], '1');
    expect(plan.stdoutPolicy, ProcessOutputPolicy.discard);
    expect(plan.stderrPolicy, ProcessOutputPolicy.discard);
  });

  test(
    'processWithHeavyStdoutAndStderrCompletesWithoutPipeDrainersBlocking',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'uiptv-noisy-child',
      );
      try {
        final source = File(
          '${tempDir.path}${Platform.pathSeparator}noisy_child.dart',
        );
        await source.writeAsString('''
import 'dart:io';
void main() {
  for (var i = 0; i < 20000; i++) {
    stdout.writeln('stdout padding padding padding padding ' + i.toString() + '');
    stderr.writeln('stderr padding padding padding padding ' + i.toString() + '');
  }
}
''');

        final result = await const ExternalPlayerProcessRunner()
            .runAndWait(
              executable: _dartVmExecutable(),
              arguments: [source.path],
            )
            .timeout(const Duration(seconds: 10));
        expect(result, 0);
      } finally {
        await tempDir.delete(recursive: true);
      }
    },
  );
}

String _dartVmExecutable() {
  final resolved = Platform.resolvedExecutable;
  if (!resolved.toLowerCase().contains('flutter_tester')) return resolved;

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.trim().isNotEmpty) {
    final candidate = _joinPath([
      flutterRoot,
      'bin',
      'cache',
      'dart-sdk',
      'bin',
      Platform.isWindows ? 'dart.exe' : 'dart',
    ]);
    if (File(candidate).existsSync()) return candidate;
  }

  var directory = File(resolved).parent;
  for (var level = 0; level < 5; level++) {
    directory = directory.parent;
  }
  final candidate = _joinPath([
    directory.path,
    'bin',
    'cache',
    'dart-sdk',
    'bin',
    Platform.isWindows ? 'dart.exe' : 'dart',
  ]);
  if (File(candidate).existsSync()) return candidate;
  throw StateError('Could not locate the Dart VM next to flutter_tester');
}

String _joinPath(List<String> parts) => parts.join(Platform.pathSeparator);
