import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:desktop_flutter/backend/static_asset_http.dart';
import 'package:test/test.dart';

void main() {
  final bundledWebRoot = Directory('assets/web');

  group('WebVendorAssetsTest', () {
    test('flutterBundleMatchesTheMigratedAssetManifest', () {
      final manifest = File('test/migration/fixtures/web-assets.sha256')
          .readAsLinesSync();
      final expected = <String, String>{};
      for (final line in manifest) {
        final separator = line.indexOf('  ');
        expect(separator, greaterThan(0), reason: line);
        final relative = line
            .substring(separator + 2)
            .replaceFirst(RegExp(r'^assets/web/'), '');
        expected[relative] = line.substring(0, separator);
      }
      final bundledFiles = bundledWebRoot
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .toList();
      final actual = <String>{
        for (final file in bundledFiles)
          file.path.replaceFirst(RegExp(r'^assets/web/'), ''),
      };
      expect(actual, expected.keys.toSet());

      for (final entry in expected.entries) {
        final file = File('${bundledWebRoot.path}/${entry.key}');
        expect(file.existsSync(), isTrue, reason: entry.key);
        expect(
          sha256.convert(file.readAsBytesSync()).toString(),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('webRuntimeHasNoThirdPartyCdnReferences', () {
      final runtimeFiles = bundledWebRoot
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((file) => !file.path.contains('/vendor/licenses/'))
          .where(
            (file) =>
                file.path.endsWith('.html') ||
                file.path.endsWith('.js') ||
                file.path.endsWith('.mjs') ||
                file.path.endsWith('.css'),
          );
      for (final runtimeFile in runtimeFiles) {
        final content = runtimeFile.readAsStringSync();
        expect(
          content,
          isNot(contains('cdn.jsdelivr.net')),
          reason: runtimeFile.path,
        );
        expect(content, isNot(contains('unpkg.com')), reason: runtimeFile.path);
      }
    });

    test(
      'packagedWebResourcesContainTheLocalPlayerDependenciesAndLicenses',
      () {
        for (final resource in [
          'javascript/vendor/vue.global.prod.js',
          'javascript/vendor/shaka-player.compiled.js',
          'javascript/vendor/mpegts.min.js',
          'javascript/vendor/mediabunny.min.mjs',
          'javascript/vendor/mediabunny-ac3.min.mjs',
          'javascript/vendor/videojs/video.js',
          'javascript/vendor/videojs/media/hlsjs-video.js',
          'javascript/vendor/videojs/media/dash-video.js',
          'css/vendor/bootstrap-icons.min.css',
          'css/vendor/videojs-global.css',
          'css/vendor/fonts/bootstrap-icons.woff2',
          'vendor/licenses/vue-3.5.44-LICENSE.txt',
          'vendor/licenses/shaka-player-5.2.14-LICENSE.txt',
          'vendor/licenses/mpegts.js-1.8.2-LICENSE.txt',
          'vendor/licenses/mediabunny-1.62.1-LICENSE.txt',
          'vendor/licenses/mediabunny-ac3-1.62.1-LICENSE.txt',
          'vendor/licenses/bootstrap-icons-1.13.2-LICENSE.txt',
          'vendor/licenses/videojs-cdn-10.1.0-LICENSE.txt',
          'vendor/licenses/dashjs-embedded-LICENSE.txt',
        ]) {
          expect(
            File('${bundledWebRoot.path}/$resource').lengthSync(),
            greaterThan(0),
            reason: resource,
          );
        }
        expect(
          File('${bundledWebRoot.path}/vendor/THIRD_PARTY_NOTICES.md')
              .existsSync(),
          isTrue,
        );
      },
    );

    test('bootstrapIconStylesheetResolvesFontsWithinTheServedCssPath', () {
      final css = File(
        '${bundledWebRoot.path}/css/vendor/bootstrap-icons.min.css',
      ).readAsStringSync();

      expect(css, contains('fonts/bootstrap-icons.woff2'));
      expect(css, contains('fonts/bootstrap-icons.woff'));
      expect(
        StaticAssetHttpServer.fontContentTypeFor('bootstrap-icons.woff2'),
        'font/woff2',
      );
      expect(
        StaticAssetHttpServer.fontContentTypeFor('bootstrap-icons.woff'),
        'font/woff',
      );
    });
  });
}
