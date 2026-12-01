import 'dart:io';
import 'dart:convert';

import 'package:desktop_flutter/backend/m3u8_publication_http.dart';
import 'package:desktop_flutter/backend/iptv_m3u8_shelf_handler.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('IptvM3u8ShelfHandlerTest', () {
    test('servesM3u8AndM3uUsingRequestHost', () async {
      final requestedHosts = <String?>[];
      final handler = IptvM3u8ShelfHandler(
        publication: IptvM3u8PublicationHandler(
          getPublishedPlaylist: (host) {
            requestedHosts.add(host);
            return '#EXTM3U\nhttp://$host/bookmarkEntry.ts?bookmarkId=bookmark-1\n';
          },
        ),
      );

      final m3u8 = handler.call(
        Request(
          'GET',
          Uri.parse('http://media.example:8888/iptv.m3u8'),
          headers: {'host': 'media.example:8888'},
        ),
      );
      final m3u = handler.call(
        Request(
          'GET',
          Uri.parse('http://media.example:8888/iptv.m3u'),
          headers: {'host': 'media.example:8888'},
        ),
      );

      expect(m3u8.statusCode, 200);
      expect(m3u8.headers['content-type'], 'vnd.apple.mpegurl');
      expect(m3u8.headers['access-control-allow-origin'], '*');
      expect(await _readUtf8Body(m3u8), contains('media.example:8888'));
      expect(m3u.statusCode, 200);
      expect(m3u.headers['content-type'], 'vnd.apple.mpegurl');
      expect(requestedHosts, ['media.example:8888', 'media.example:8888']);
    });

    test('allowsOnlyGetForPublishedPlaylists', () async {
      final handler = IptvM3u8ShelfHandler(
        publication: IptvM3u8PublicationHandler(
          getPublishedPlaylist: (_) => '#EXTM3U\n',
        ),
      );

      for (final method in ['POST', 'HEAD', 'OPTIONS', 'get']) {
        final response = handler.call(
          Request(method, Uri.parse('http://localhost/iptv.m3u8')),
        );

        expect(response.statusCode, 405, reason: 'method=$method');
        expect(response.headers['allow'], 'GET', reason: 'method=$method');
        expect(await response.readAsString(), isEmpty, reason: 'method=$method');
      }
    });

    test('servesTheRouteThroughShelfHttpTransport', () async {
      final handler = IptvM3u8ShelfHandler(
        publication: IptvM3u8PublicationHandler(
          getPublishedPlaylist: (host) =>
              '#EXTM3U\n#HOST:$host\nhttp://stream.example/live.ts\n',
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
        Uri(scheme: 'http', host: '127.0.0.1', port: server.port)
            .replace(path: '/iptv.m3u8'),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(response.headers['access-control-allow-methods'], 'GET');
      expect(response.headers['access-control-allow-headers'], '*');
      final body = utf8.decode(response.bodyBytes);
      expect(body, contains('#HOST:127.0.0.1:${server.port}'));
      expect(body, contains('http://stream.example/live.ts'));
    });

    test('returnsNotFoundForUnregisteredPaths', () {
      final handler = IptvM3u8ShelfHandler(
        publication: IptvM3u8PublicationHandler(
          getPublishedPlaylist: (_) => '#EXTM3U\n',
        ),
      );

      final response = handler.call(
        Request('GET', Uri.parse('http://localhost/other.m3u')),
      );

      expect(response.statusCode, 404);
    });
  });
}

Future<String> _readUtf8Body(Response response) async => utf8.decode(
  await response.read().expand((chunk) => chunk).toList(),
);
