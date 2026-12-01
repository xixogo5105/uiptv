import 'dart:io';
import 'dart:convert';

import 'package:desktop_flutter/backend/binge_watch_http.dart';
import 'package:desktop_flutter/backend/binge_watch_shelf_handler.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('BingeWatchShelfHandlerTest', () {
    test('servesThePlaylistRouteWithJavaHeaders', () async {
      String? receivedToken;
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(
          renderPlaylist: (token) {
            receivedToken = token;
            return '#EXTM3U\n#EXTINF:-1,Episode One\nhttp://stream/ep.ts\n';
          },
        ),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request('GET', Uri.parse('http://localhost/bingewatch.m3u8?token=t-1')),
      );

      expect(response.statusCode, 200);
      expect(receivedToken, 't-1');
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(response.headers['access-control-allow-origin'], '*');
      expect(response.headers['access-control-allow-methods'], 'GET');
      expect(response.headers['access-control-allow-headers'], '*');
      expect(await _readUtf8Body(response), contains('Episode One'));
    });

    test('returns404ForMissingPlaylistTokenBeforeMethodCheck', () {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/bingewatch.m3u8')),
      );

      expect(response.statusCode, 404);
      expect(response.headers['access-control-allow-origin'], isNull);
    });

    test('rejectsNonGetForAnExistingPlaylist', () {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(
          renderPlaylist: (_) => '#EXTM3U\n',
        ),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/bingewatch.m3u8?token=t-1')),
      );

      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET');
      expect(response.headers['access-control-allow-origin'], isNull);
    });

    test('redirectsGetAndHeadEntryRequests', () {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(
          resolveEpisode: (_, _) => 'http://stream.example/episode.m3u8',
        ),
      );

      for (final method in ['GET', 'HEAD']) {
        final response = handler.call(
          Request(
            method,
            Uri.parse(
              'http://localhost/bingwatch?token=t-1&episodeId=ep-1',
            ),
          ),
        );

        expect(response.statusCode, 307, reason: 'method=$method');
        expect(
          response.headers['location'],
          'http://stream.example/episode.m3u8',
          reason: 'method=$method',
        );
      }
    });

    test('rejectsOtherEntryMethodsAndIncludesAllowedMethods', () {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/bingwatch')),
      );

      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET, HEAD');
    });

    test('returnsErrorBodiesWithTextCorsHeaders', () async {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request(
          'GET',
          Uri.parse('http://localhost/bingwatch?token=t-1&episodeId=ep-1'),
        ),
      );

      expect(response.statusCode, 404);
      expect(response.headers['content-type'], 'text/plain; charset=utf-8');
      expect(response.headers['access-control-allow-origin'], '*');
      expect(await response.readAsString(), 'Binge watch item not found.');
    });

    test('servesBingeEntryThroughLoopbackHttp', () async {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(
          resolveEpisode: (token, episodeId) =>
              'http://stream.example/$token/$episodeId.m3u8',
        ),
      );
      final server = await shelf_io.serve(
        handler.call,
        InternetAddress.loopbackIPv4,
        0,
        poweredByHeader: null,
      );
      addTearDown(() => server.close(force: true));
      final client = http.Client();
      addTearDown(client.close);

      final request = http.Request(
        'GET',
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
        ).replace(
          path: '/bingwatch',
          queryParameters: {'token': 't-1', 'episodeId': 'ep-1'},
        ),
      )..followRedirects = false;
      final response = await http.Response.fromStream(await client.send(request));

      expect(response.statusCode, 307);
      expect(response.headers['location'], 'http://stream.example/t-1/ep-1.m3u8');
      expect(response.bodyBytes, isEmpty);
    });

    test('returnsNotFoundForUnregisteredPaths', () {
      final handler = BingeWatchShelfHandler(
        playlist: DesktopBingeWatchPlaylistHandler(renderPlaylist: (_) => ''),
        entry: DesktopBingeWatchEntryHandler(resolveEpisode: (_, _) => null),
      );

      final response = handler.call(
        Request('GET', Uri.parse('http://localhost/bingewatch')),
      );

      expect(response.statusCode, 404);
    });
  });
}

Future<String> _readUtf8Body(Response response) async => utf8.decode(
  await response.read().expand((chunk) => chunk).toList(),
);
