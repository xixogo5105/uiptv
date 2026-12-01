import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/http_proxy_stream_server.dart';
import 'package:desktop_flutter/backend/http_proxy_stream_shelf_handler.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('HttpProxyStreamShelfHandlerTest', () {
    test('streamsGetAndHeadAndHandlesCorsAndHlsRewrite', () async {
      final upstreamMethods = <String>[];
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        upstreamMethods.add(request.method);
        if (request.uri.path == '/index.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          request.response.write('#EXTM3U\nsegment.ts\n');
        } else {
          request.response.headers.contentType = ContentType.binary;
          request.response.write('stream bytes');
        }
        await request.response.close();
      });
      addTearDown(() => upstream.close(force: true));

      final upstreamRoot = 'http://127.0.0.1:${upstream.port}';
      final proxy = HttpProxyStreamServer(
        targetUrlValidator: (url) {
          final uri = Uri.tryParse(url);
          return uri?.host == '127.0.0.1' && uri?.port == upstream.port;
        },
      );
      addTearDown(() => proxy.close(force: true));
      final server = await shelf_io.serve(
        HttpProxyStreamShelfHandler(proxy).call,
        InternetAddress.loopbackIPv4,
        0,
        poweredByHeader: null,
      );
      addTearDown(() => server.close(force: true));
      final client = http.Client();
      addTearDown(client.close);
      final proxyRoot = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
      );

      final get = await client.get(
        proxyRoot.replace(
          path: '/proxy-stream',
          queryParameters: {'src': '$upstreamRoot/stream.ts'},
        ),
      );
      expect(get.statusCode, 200);
      expect(get.body, 'stream bytes');
      expect(get.headers['access-control-allow-origin'], '*');
      expect(get.headers['access-control-allow-methods'], 'GET, HEAD, OPTIONS');
      expect(upstreamMethods, ['GET']);

      final headRequest = http.Request(
        'HEAD',
        proxyRoot.replace(
          path: '/proxy-stream',
          queryParameters: {'src': '$upstreamRoot/stream.ts'},
        ),
      );
      final head = await http.Response.fromStream(
        await client.send(headRequest),
      );
      expect(head.statusCode, 200);
      expect(head.bodyBytes, isEmpty);
      expect(upstreamMethods, ['GET', 'HEAD']);

      final options = await client.send(
        http.Request('OPTIONS', proxyRoot.replace(path: '/proxy-stream')),
      );
      expect(options.statusCode, 204);
      expect(options.headers['allow'], 'GET, HEAD, OPTIONS');
      expect(options.headers['access-control-allow-origin'], '*');
      await options.stream.drain<void>();
      expect(upstreamMethods, ['GET', 'HEAD']);

      final hls = await client.get(
        proxyRoot.replace(
          path: '/proxy-stream',
          queryParameters: {'src': '$upstreamRoot/index.m3u8'},
        ),
      );
      expect(hls.statusCode, 200);
      expect(hls.headers['cache-control'], 'no-cache');
      expect(utf8.decode(hls.bodyBytes), contains('/proxy-stream?src='));

      final blocked = await client.get(
        proxyRoot.replace(
          path: '/proxy-stream',
          queryParameters: {'src': 'http://example.com/live.ts'},
        ),
      );
      expect(blocked.statusCode, 400);
      expect(upstreamMethods, ['GET', 'HEAD', 'GET']);
    });

    test('rejectsUnsupportedMethodsAndMissingSourcesBeforeUpstream', () async {
      var upstreamRequests = 0;
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        upstreamRequests++;
        await request.response.close();
      });
      addTearDown(() => upstream.close(force: true));

      final proxy = HttpProxyStreamServer(
        targetUrlValidator: (_) => true,
      );
      addTearDown(() => proxy.close(force: true));
      final server = await shelf_io.serve(
        HttpProxyStreamShelfHandler(proxy).call,
        InternetAddress.loopbackIPv4,
        0,
        poweredByHeader: null,
      );
      addTearDown(() => server.close(force: true));
      final client = http.Client();
      addTearDown(client.close);
      final root = Uri(scheme: 'http', host: '127.0.0.1', port: server.port);

      final post = await client.post(root.replace(path: '/proxy-stream'));
      expect(post.statusCode, 405);
      expect(post.headers['allow'], 'GET, HEAD, OPTIONS');

      final missing = await client.get(root.replace(path: '/proxy-stream'));
      expect(missing.statusCode, 400);
      expect(upstreamRequests, 0);
    });

    test('returnsNotFoundForOtherPaths', () async {
      final proxy = HttpProxyStreamServer();
      addTearDown(() => proxy.close(force: true));
      final handler = HttpProxyStreamShelfHandler(proxy);
      final response = await handler.call(
        shelf.Request('GET', Uri.parse('http://localhost/not-proxy')),
      );
      expect(response.statusCode, 404);
    });
  });
}
