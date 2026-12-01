import 'dart:io';

import 'package:desktop_flutter/backend/web_activity_log.dart';
import 'package:test/test.dart';

void main() {
  late Directory temporaryDirectory;
  late DesktopWebActivityLog log;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'uiptv-web-log-',
    );
    log = DesktopWebActivityLog(
      logFilePath: () => '${temporaryDirectory.path}/activity.log',
    );
  });

  tearDown(() async {
    log.clear();
    await temporaryDirectory.delete(recursive: true);
  });

  String resultFor(int status) {
    log.recordRequest('GET', '/', '', '127.0.0.1', status, 0);
    final result = log.readAllText().trimRight().split('\n').last;
    final start = result.indexOf('Result:');
    final end = result.indexOf(' | ', start);
    return result.substring(start, end);
  }

  group('WebActivityLogTest', () {
    test('recordRequest_writesFriendlyPlaybackEntryWithIp', () {
      log.recordRequest(
        'GET',
        '/player/live',
        'mode=itv&name=BBC+One',
        '192.168.1.25',
        200,
        12,
      );

      final text = log.readAllText();
      expect(text, contains('IP 192.168.1.25'));
      expect(text, contains('Played live channel "BBC One" in the web player'));
      expect(text, contains('Result: completed'));
    });

    test('describeRequest_identifiesPublishedM3uAccess', () {
      final description = log.describeRequest('GET', '/iptv.m3u', '');
      expect(description, contains('published M3U playlist'));
      expect(description, contains('iptv.m3u'));
    });

    test('recordRequest_usesResolvedActivityDescriptionWhenProvided', () {
      log.recordRequest(
        'GET',
        '/bingwatch',
        'token=t&episodeId=ep-2',
        '127.0.0.1',
        307,
        3,
        log.describeBingeWatchEpisode('Episode Two', '1', '2'),
      );

      final text = log.readAllText();
      expect(
        text,
        contains(
          'Played binge-watch episode "Episode Two" (Season 1, Episode 2)',
        ),
      );
      expect(text, contains('Result: redirected'));
    });

    test('activityDescriptionHelpers_includeBingeAndPublishedM3uMetadata', () {
      expect(
        log.describeBingeWatchPlaylist('Pilot', '1', '1', 4),
        'Downloaded a binge-watch playlist starting with "Pilot" (Season 1, Episode 1) containing 4 episodes',
      );
      expect(
        log.describePublishedM3uEntry('News One', 'Provider', 'News'),
        'Played published M3U entry "News One" from account "Provider" in category "News"',
      );
    });

    test('clear_removesTemporaryEntries', () {
      log.recordRequest(
        'GET',
        '/playlist.m3u8',
        'accountId=1',
        '127.0.0.1',
        200,
        1,
      );
      log.clear();
      expect(log.readAllText().trim(), isEmpty);
    });

    test('listener_receivesNewEntries', () {
      String? received;
      void listener(String value) => received = value;
      log.registerListener(listener);
      try {
        log.recordRequest('GET', '/bookmarks.m3u8', '', '127.0.0.1', 200, 1);
      } finally {
        log.unregisterListener(listener);
      }
      expect(received, contains('bookmarks M3U playlist'));
    });

    test('describeRequest_coversWebRoutesAndQueryScopes', () {
      expect(log.describeRequest(null, '', null), 'Opened the UIPTV web app');
      expect(
        log.describeRequest('GET', 'drm.html', ''),
        'Opened the UIPTV web app',
      );
      expect(log.describeRequest('GET', '/javascript/app.js', ''), '');
      expect(
        log.describeRequest('GET', '/playlist.m3u8', 'channelId=channel-1'),
        'Downloaded a playlist file: playlist.m3u8 for one channel',
      );
      expect(
        log.describeRequest('GET', '/playlist.m3u8', 'categoryId=category-1'),
        'Downloaded a playlist file: playlist.m3u8 for one category',
      );
      expect(
        log.describeRequest('GET', '/playlist.m3u8', 'accountId=account-1'),
        'Downloaded a playlist file: playlist.m3u8 for one account',
      );
      expect(
        log.describeRequest('GET', '/player/vod', 'name=Film'),
        'Played movie or video "Film" in the web player',
      );
      expect(
        log.describeRequest('GET', '/player/series', 'name=Episode'),
        'Played series episode "Episode" in the web player',
      );
      expect(
        log.describeRequest('GET', '/player', 'bookmarkId=bookmark-1'),
        'Played a bookmarked item in the web player',
      );
      expect(
        log.describeRequest('GET', '/player', 'name=Unknown'),
        'Started web playback "Unknown"',
      );
      expect(
        log.describeRequest(
          'GET',
          '/proxy-stream',
          'src=https%3A%2F%2Fmedia.test%2Fmovie.mp4',
        ),
        'Streamed media through the web player from media.test/movie.mp4',
      );
      expect(
        log.describeRequest(
          'GET',
          '/proxy-stream',
          'src=https%3A%2F%2Fmedia.test',
        ),
        'Streamed media through the web player from media.test',
      );
      expect(
        log.describeRequest('GET', '/proxy-stream', 'src=not-a-uri'),
        'Streamed media through the web player from not-a-uri',
      );
    });

    test('describeRequest_coversRemoteAndCatalogRoutes', () {
      expect(
        log.describeRequest('GET', '/remote-sync/download', ''),
        'Downloaded a remote sync database snapshot',
      );
      expect(
        log.describeRequest('GET', '/remote-sync/upload', ''),
        'Uploaded a remote sync database snapshot',
      );
      expect(
        log.describeRequest('GET', '/remote-sync/request', ''),
        'Requested remote sync access',
      );
      expect(
        log.describeRequest('GET', '/remote-sync/status', ''),
        'Checked remote sync status',
      );
      expect(
        log.describeRequest('GET', '/remote-sync/complete', ''),
        'Completed a remote sync session',
      );
      expect(
        log.describeRequest('GET', '/accounts', ''),
        'Loaded accounts in the web app',
      );
      expect(
        log.describeRequest('GET', '/categories', ''),
        'Loaded categories in the web app',
      );
      expect(
        log.describeRequest('GET', '/channels', ''),
        'Loaded channels in the web app',
      );
      expect(
        log.describeRequest('GET', '/seriesEpisodes', ''),
        'Loaded series episodes in the web app',
      );
      expect(
        log.describeRequest('GET', '/seriesDetails', ''),
        'Loaded series details in the web app',
      );
      expect(
        log.describeRequest('GET', '/vodDetails', ''),
        'Loaded movie details in the web app',
      );
      expect(
        log.describeRequest('GET', '/watchingNow', ''),
        'Updated the watching-now list in the web app',
      );
      expect(
        log.describeRequest('GET', '/bookmarks', ''),
        'Used bookmarks in the web app',
      );
      expect(
        log.describeRequest('GET', '/config', ''),
        'Loaded web app configuration',
      );
      expect(
        log.describeRequest('POST', '/unknown', ''),
        'POST request - Opened /unknown',
      );
    });

    test('descriptionsAndResults_handleOptionalValuesAndStatusRanges', () {
      expect(
        log.describeBingeWatchPlaylist('', '', '', 0),
        'Downloaded a binge-watch playlist',
      );
      expect(
        log.describeBingeWatchPlaylist('', '', '', 1),
        'Downloaded a binge-watch playlist containing 1 episode',
      );
      expect(
        log.describeBingeWatchEpisode('', '2', '3'),
        'Played binge-watch episode Season 2, Episode 3',
      );
      expect(
        log.describePublishedM3uEntry('', '', ''),
        'Played published M3U entry',
      );
      expect(resultFor(200), 'Result: completed');
      expect(resultFor(302), 'Result: redirected');
      expect(resultFor(404), 'Result: not found');
      expect(resultFor(401), 'Result: rejected (401)');
      expect(resultFor(503), 'Result: failed (503)');
      expect(resultFor(199), 'Result: unknown');
      log.clear();
      log.recordRequest('GET', '/icon.ico', '', '', 200, -1);
      expect(log.readAllText().trim(), isEmpty);
    });

    test('listenersThatFailDoNotPreventLoggingAndFileEntriesCanBeRead', () {
      void failing(String _) => throw StateError('listener failure');
      log.registerListener(failing);
      try {
        log.recordRequest('GET', '/', '', null, 200, 1);
        expect(log.readAllText(), contains('Opened the UIPTV web app'));
      } finally {
        log.unregisterListener(failing);
      }

      log.clear();
      File(log.logFilePath()).writeAsStringSync('persisted entry\n');
      expect(log.readAllText(), 'persisted entry\n');
    });
  });
}
