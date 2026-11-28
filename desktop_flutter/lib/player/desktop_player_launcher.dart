import 'dart:convert';

/// Builds the process arguments and local web-player URLs used by JavaFX
/// PlaybackUIService / CmdLineRunner.
class DesktopPlayerLauncher {
  DesktopPlayerLauncher._();

  static const int defaultWebServerPort = 8888;
  static const String webPlayerVersion = '20260523d';

  // Mirrors CmdLineRunner.CMD_PATTERN: "([^"]*)"|\S+
  static final RegExp _commandTokenPattern = RegExp(r'"([^"]*)"|\S+');

  /// Mirrors JavaFX Platform.executeCommand(command, url): append the URL to
  /// the configured command, then tokenize the combined string.
  static List<String> configuredPlayerArguments(String command, String url) {
    final combined = '${command.trim()} $url';
    return _commandTokenPattern
        .allMatches(combined)
        .map((match) => match.group(1) ?? match.group(0)!)
        .toList(growable: false);
  }

  /// Builds the same `index.html?launch=...&playerOnly=1&v=...` handoff used
  /// by JavaFX for account/channel playback. Cached channel IDs remain local
  /// row IDs; uncached channels use the existing opaque playback reference.
  static Uri channelBrowserUri({
    required int serverPort,
    required String accountId,
    required String categoryId,
    required String channelDbId,
    required String channelReference,
    required String channelName,
    required String channelLogo,
    required String mode,
  }) {
    final payload = <String, Object?>{
      'mode': _normalizeMode(mode),
      'accountId': accountId,
      'categoryId': categoryId,
      'seriesParentId': '',
      'seriesCategoryId': '',
      'channel': <String, String>{
        'dbId': channelDbId,
        'channelId': channelReference,
        'name': channelName,
        'logo': channelLogo,
        'cmd': '',
        'cmd_1': '',
        'cmd_2': '',
        'cmd_3': '',
        'drmType': '',
        'drmLicenseUrl': '',
        'clearKeysJson': '',
        'inputstreamaddon': '',
        'manifestType': '',
        'extraJson': '',
        'season': '',
        'episodeNum': '',
      },
    };
    final launch = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return _indexUri(serverPort).replace(
      queryParameters: {
        'launch': launch,
        'playerOnly': '1',
        'v': webPlayerVersion,
      },
    );
  }

  /// The web SPA accepts bookmarkId in its initial playback query and resolves
  /// the bookmark to its account and channel on the Java side.
  static Uri bookmarkBrowserUri({
    required int serverPort,
    required String bookmarkId,
    required String mode,
  }) {
    return _indexUri(serverPort).replace(
      queryParameters: {
        'bookmarkId': bookmarkId,
        'mode': _normalizeMode(mode),
        'playerOnly': '1',
        'v': webPlayerVersion,
      },
    );
  }

  static Uri _indexUri(int serverPort) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: serverPort > 0 ? serverPort : defaultWebServerPort,
    path: '/index.html',
  );

  static String _normalizeMode(String mode) {
    final normalized = mode.trim().toLowerCase();
    return const {'itv', 'vod', 'series'}.contains(normalized)
        ? normalized
        : 'itv';
  }
}
