import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/static_asset_http.dart';
import 'package:test/test.dart';

void main() {
  final server = StaticAssetHttpServer(webRootPath: () => 'assets/web');

  group('StaticAssetHttpServersTest', () {
    test('bundledAssetReaderServesAssetsWithoutFilesystemRoot', () async {
      final assets = <String, List<int>>{
        'assets/web/javascript/spa.js': [0x00, 0xff, 0x41],
      };
      final bundled = StaticAssetHttpServer.bundled(
        readAsset: (path) async {
          final bytes = assets[path];
          if (bytes == null) throw StateError('Missing asset');
          return ByteData.sublistView(Uint8List.fromList(bytes));
        },
      );
      final response = await bundled.handle(
        server: StaticAssetServerKind.javascript,
        requestPath: '/javascript/spa.js',
        method: 'GET',
      );
      expect(response.statusCode, 200);
      expect(response.body, [0x00, 0xff, 0x41]);
    });

    test('cssServerServesWoff2AsBinaryFontInsteadOfCssText', () async {
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'uiptv-css-font-',
      );
      try {
        final fontFile = File(
          '${temporaryDirectory.path}/css/vendor/fonts/bootstrap-icons.woff2',
        );
        await fontFile.parent.create(recursive: true);
        final fontBytes = [0x77, 0x4f, 0x46, 0x32, 0, 1, 2, 3];
        await fontFile.writeAsBytes(fontBytes);

        final cssServer = StaticAssetHttpServer(
          webRootPath: () => temporaryDirectory.path,
        );
        final response = await cssServer.handle(
          server: StaticAssetServerKind.css,
          requestPath: '/css/vendor/fonts/bootstrap-icons.woff2',
          method: 'GET',
        );

        expect(response.statusCode, 200);
        expect(response.contentType, 'font/woff2');
        expect(response.body, fontBytes);
      } finally {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('cssJavascriptManifestHandlers_returnContent', () async {
      final css = await server.handle(
        server: StaticAssetServerKind.css,
        requestPath: '/css/uiptv.css',
        method: 'GET',
      );
      expect(css.statusCode, 200);
      expect(css.contentType, contains('text/css'));
      expect(utf8.decode(css.body), isNotEmpty);

      final javascript = await server.handle(
        server: StaticAssetServerKind.javascript,
        requestPath: '/javascript/spa.js',
        method: 'GET',
      );
      expect(javascript.statusCode, 200);
      expect(javascript.contentType, contains('text/javascript'));
      expect(utf8.decode(javascript.body), isNotEmpty);

      final manifest = await server.handle(
        server: StaticAssetServerKind.manifest,
        requestPath: '/manifest.json',
        method: 'GET',
      );
      expect(manifest.statusCode, 200);
      expect(manifest.contentType, contains('application/json'));
      expect(utf8.decode(manifest.body), contains('name'));

      final image = await server.handle(
        server: StaticAssetServerKind.image,
        requestPath: '/images/broadcast-off.svg',
        method: 'GET',
      );
      expect(image.statusCode, 200);
      expect(image.contentType, contains('image/svg+xml'));
    });

    test('staticHandlers_return404ForMissingFiles', () async {
      final requests = [
        (StaticAssetServerKind.css, '/css/missing.css'),
        (StaticAssetServerKind.javascript, '/javascript/missing.js'),
        (StaticAssetServerKind.manifest, '/manifest-missing.json'),
        (StaticAssetServerKind.image, '/images/missing.png'),
      ];
      for (final (kind, path) in requests) {
        final result = await server.handle(
          server: kind,
          requestPath: path,
          method: 'GET',
        );
        expect(result.statusCode, 404, reason: path);
      }
    });

    test('staticHandlers_rejectNonGetRequests', () async {
      final css = await server.handle(
        server: StaticAssetServerKind.css,
        requestPath: '/css/uiptv.css',
        method: 'POST',
      );
      expect(css.statusCode, 405);

      final image = await server.handle(
        server: StaticAssetServerKind.image,
        requestPath: '/images/broadcast-off.svg',
        method: 'POST',
      );
      expect(image.statusCode, 405);
    });

    test(
      'imageServerRecognizesSupportedImageTypesAndRejectsUnsafeClasspathPaths',
      () async {
        expect(
          StaticAssetHttpServer.imageContentType('/a.svg'),
          'image/svg+xml',
        );
        expect(StaticAssetHttpServer.imageContentType('/a.PNG'), 'image/png');
        expect(StaticAssetHttpServer.imageContentType('/a.jpeg'), 'image/jpeg');
        expect(StaticAssetHttpServer.imageContentType('/a.jpg'), 'image/jpeg');
        expect(StaticAssetHttpServer.imageContentType('/a.webp'), 'image/webp');
        expect(StaticAssetHttpServer.imageContentType('/a.gif'), 'image/gif');
        expect(
          StaticAssetHttpServer.imageContentType('/a.ico'),
          'image/x-icon',
        );
        expect(StaticAssetHttpServer.imageContentType(null), isNull);
        expect(StaticAssetHttpServer.imageContentType('/a.txt'), isNull);

        final traversal = await server.handle(
          server: StaticAssetServerKind.image,
          requestPath: '/images/%2e%2e/secret.png',
          method: 'GET',
        );
        expect(traversal.statusCode, 404);
        expect(
          StaticAssetHttpServer.sanitizeClasspathPath(r'images\icon.svg'),
          'images/icon.svg',
        );
        for (final invalid in [
          null,
          '',
          '/absolute.svg',
          'images//icon.svg',
          'images/../secret.svg',
          'images/icon?.svg',
        ]) {
          expect(StaticAssetHttpServer.sanitizeClasspathPath(invalid), isNull);
        }
      },
    );

    test('spaHtmlServer_rendersTemplate', () async {
      final response = await server.handle(
        server: StaticAssetServerKind.spaHtml,
        requestPath: '/index.html',
        method: 'GET',
      );
      expect(response.statusCode, 200);
      expect(utf8.decode(response.body).toLowerCase(), contains('<html'));
    });

    test('iconServer_servesIcons_andHandlesMissingIcon', () async {
      for (final icon in ['icon.ico', 'icon.png']) {
        final response = await server.handle(
          server: StaticAssetServerKind.icon,
          requestPath: '/$icon',
          method: 'GET',
        );
        expect(response.statusCode, 200);
        expect(response.body, isNotEmpty);
        expect(
          response.contentType,
          contains(icon.endsWith('.ico') ? 'image/x-icon' : 'image/png'),
        );
      }

      for (final path in [
        '/icon.png',
        '/icon-192.png',
        '/icon-512.png',
        '/icon-maskable-512.png',
      ]) {
        final response = await server.handle(
          server: StaticAssetServerKind.icon,
          requestPath: path,
          method: 'GET',
        );
        expect(response.statusCode, 200, reason: 'Expected 200 for $path');
        expect(response.contentType, contains('image/png'));
        expect(response.body, isNotEmpty);
      }

      final missing = await server.handle(
        server: StaticAssetServerKind.icon,
        requestPath: '/missing-icon.png',
        method: 'GET',
      );
      expect(missing.statusCode, 404);
    });

    test('iconServer_rejectsNonGetRequests', () async {
      final response = await server.handle(
        server: StaticAssetServerKind.icon,
        requestPath: '/icon.png',
        method: 'POST',
      );
      expect(response.statusCode, 405);
      expect(response.allow, 'GET');
    });
  });
}
