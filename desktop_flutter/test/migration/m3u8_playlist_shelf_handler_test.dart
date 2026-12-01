import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/m3u8_playlist_shelf_handler.dart';
import 'package:desktop_flutter/backend/playback_playlist_application_contract.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('M3u8PlaylistShelfHandlerTest', () {
    test('buildsPlaylistFromDecodedQueryAndReturnsJavaHeaders', () async {
      final received = <String?>[];
      final handler = M3u8PlaylistShelfHandler(
        buildPlaylist: (accountId, categoryId, channelId) {
          received
            ..add(accountId)
            ..add(categoryId)
            ..add(channelId);
          return const PlaybackPlaylistResultContract(
            filename: 'account-category-channel.m3u8',
            body: '#EXTM3U\n#EXTINF:-1,Channel One\nhttp://stream/live.ts\n',
          );
        },
      );

      final response = handler.call(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/playlist.m3u8?accountId=acc+one&categoryId=cat%2Bone&channelId=ch-1',
          ),
        ),
      );

      expect(received, ['acc one', 'cat+one', 'ch-1']);
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(response.headers['access-control-allow-origin'], '*');
      expect(response.headers['access-control-allow-methods'], 'GET');
      expect(response.headers['access-control-allow-headers'], '*');
      expect(await _readUtf8Body(response), contains('Channel One'));
    });

    test('passesMissingQueryValuesToBuilderBeforeMethodCheck', () {
      var received = <String?>[];
      final handler = M3u8PlaylistShelfHandler(
        buildPlaylist: (accountId, categoryId, channelId) {
          received = [accountId, categoryId, channelId];
          return const PlaybackPlaylistResultContract(filename: '', body: '');
        },
      );

      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/playlist.m3u8')),
      );

      expect(received, [null, null, null]);
      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET');
      expect(response.headers['access-control-allow-origin'], isNull);
    });

    test('returnsNotFoundForOtherPaths', () {
      var called = false;
      final handler = M3u8PlaylistShelfHandler(
        buildPlaylist: (_, _, _) {
          called = true;
          return const PlaybackPlaylistResultContract(filename: '', body: '');
        },
      );

      final response = handler.call(
        Request('GET', Uri.parse('http://localhost/other.m3u8')),
      );

      expect(response.statusCode, 404);
      expect(called, isFalse);
    });

    test('servesPlaylistThroughLoopbackHttp', () async {
      final handler = M3u8PlaylistShelfHandler(
        buildPlaylist: (accountId, categoryId, channelId) =>
            PlaybackPlaylistResultContract(
              filename: '$accountId-$categoryId-$channelId.m3u8',
              body: '#EXTM3U\n#IDS:$accountId/$categoryId/$channelId\n',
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

      final response = await client.get(
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
        ).replace(
          path: '/playlist.m3u8',
          queryParameters: {
            'accountId': 'acc-1',
            'categoryId': 'cat-1',
            'channelId': 'ch-1',
          },
        ),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(utf8.decode(response.bodyBytes), contains('#IDS:acc-1/cat-1/ch-1'));
    });
  });
}

Future<String> _readUtf8Body(Response response) async => utf8.decode(
  await response.read().expand((chunk) => chunk).toList(),
);
