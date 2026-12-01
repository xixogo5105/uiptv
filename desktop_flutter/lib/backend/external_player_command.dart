import 'dart:io';

enum ProcessOutputPolicy { discard, inherit }

/// Splits configured process commands using the rules used by the Java backend.
class CmdLineRunner {
  const CmdLineRunner._();

  static List<String> parse(String command) {
    if (command.trim().isEmpty) {
      throw ArgumentError('Command cannot be null or empty');
    }

    final result = <String>[];
    final token = StringBuffer();
    var quote = '';
    var tokenStarted = false;

    for (var i = 0; i < command.length; i++) {
      final current = command[i];
      if (quote.isEmpty && current.trim().isEmpty) {
        if (tokenStarted) {
          result.add(token.toString());
          token.clear();
          tokenStarted = false;
        }
        continue;
      }

      if (current == r'\' && i + 1 < command.length) {
        final next = command[i + 1];
        if (next == quote || (quote.isEmpty && (next == "'" || next == '"'))) {
          token.write(next);
          i++;
          tokenStarted = true;
          continue;
        }
      }

      if (current == "'" || current == '"') {
        if (quote.isEmpty) {
          quote = current;
          tokenStarted = true;
          continue;
        }
        if (quote == current) {
          quote = '';
          tokenStarted = true;
          continue;
        }
      }

      token.write(current);
      tokenStarted = true;
    }

    if (quote.isNotEmpty) {
      throw ArgumentError('Command contains an unmatched quote');
    }
    if (tokenStarted) result.add(token.toString());
    return List.unmodifiable(result);
  }
}

class ExternalPlayerCommand {
  const ExternalPlayerCommand({required this.arguments});

  final List<String> arguments;

  static final RegExp _uriScheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*):');
  static final RegExp _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');
  static const Set<String> _supportedSchemes = {
    'http',
    'https',
    'rtsp',
    'rtsps',
    'rtmp',
    'rtmps',
    'udp',
    'rtp',
    'mms',
    'mmsh',
    'ftp',
    'file',
    'srt',
  };

  static ExternalPlayerCommand forPlayback(
    String configuredCommand,
    String mediaUrl,
  ) {
    final command = CmdLineRunner.parse(configuredCommand);
    _validateMediaUrl(mediaUrl);

    final arguments = <String>[...command];
    if (_supportsEndOfOptions(command.first)) arguments.add('--');
    arguments.add(mediaUrl);
    return ExternalPlayerCommand(arguments: List.unmodifiable(arguments));
  }

  static void _validateMediaUrl(String mediaUrl) {
    if (mediaUrl.trim().isEmpty || _controlCharacters.hasMatch(mediaUrl)) {
      throw ArgumentError('Media URL is missing or invalid');
    }
    final match = _uriScheme.firstMatch(mediaUrl);
    if (match == null ||
        !_supportedSchemes.contains(match.group(1)!.toLowerCase())) {
      throw ArgumentError('Media URL scheme is not supported');
    }
  }

  static bool _supportsEndOfOptions(String executable) {
    final normalized = executable.replaceAll(r'\', '/').toLowerCase();
    final name = normalized.substring(normalized.lastIndexOf('/') + 1);
    return const {
      'mpv',
      'mpv.exe',
      'vlc',
      'vlc.exe',
      'cvlc',
      'cvlc.exe',
    }.contains(name);
  }
}

class ExternalPlayerLaunchPlan {
  const ExternalPlayerLaunchPlan({
    required this.arguments,
    required this.environment,
    required this.stdoutPolicy,
    required this.stderrPolicy,
  });

  final List<String> arguments;
  final Map<String, String> environment;
  final ProcessOutputPolicy stdoutPolicy;
  final ProcessOutputPolicy stderrPolicy;
}

class ExternalPlayerProcessRunner {
  const ExternalPlayerProcessRunner();

  ExternalPlayerLaunchPlan createLaunchPlan(
    List<String> command,
    Map<String, String> environment,
  ) {
    if (command.isEmpty || command.first.isEmpty) {
      throw ArgumentError('Player command cannot be empty');
    }
    return ExternalPlayerLaunchPlan(
      arguments: List.unmodifiable(command),
      environment: Map.unmodifiable({...Platform.environment, ...environment}),
      stdoutPolicy: ProcessOutputPolicy.discard,
      stderrPolicy: ProcessOutputPolicy.discard,
    );
  }

  Future<int> runAndWait({
    required String executable,
    required List<String> arguments,
    Map<String, String> environment = const {},
  }) async {
    final plan = createLaunchPlan([executable, ...arguments], environment);
    final process = await Process.start(
      executable,
      arguments,
      environment: plan.environment,
      includeParentEnvironment: false,
      runInShell: false,
    );
    final stdoutDrain = process.stdout.listen((_) {});
    final stderrDrain = process.stderr.listen((_) {});
    try {
      await process.stdin.close();
      return await process.exitCode;
    } finally {
      await stdoutDrain.cancel();
      await stderrDrain.cancel();
    }
  }
}
