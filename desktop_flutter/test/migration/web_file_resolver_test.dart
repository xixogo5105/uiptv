import 'dart:io';

import 'package:desktop_flutter/backend/web_file_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('StaticWebFileResolverTest', () {
    test('containmentChecksIncludeDecodedTraversalAndSymlinks', () async {
      final directory = await Directory.systemTemp.createTemp('web-resolver-');
      addTearDown(() => directory.delete(recursive: true));
      final root = Directory('${directory.path}/web');
      final nested = Directory('${root.path}/nested');
      await nested.create(recursive: true);
      await File('${nested.path}/valid.txt').writeAsString('asset');
      final secret = File('${directory.path}/secret.txt');
      await secret.writeAsString('outside');
      await Link('${root.path}/escape.txt').create(secret.path);
      final resolver = WebFileResolver(webRootPath: () => root.path);

      final valid = await resolver.resolve('/nested/valid.txt');
      expect(await resolver.readUtf8(valid), 'asset');
      await expectFileResolveError(
        () => resolver.resolve('/%2e%2e/secret.txt'),
      );
      await expectFileResolveError(() => resolver.resolve('/nested'));

      final missingRoot = WebFileResolver(
        webRootPath: () => '${directory.path}/missing',
      );
      await expectFileResolveError(
        () => missingRoot.resolve('/nested/valid.txt'),
      );

      await expectFileResolveError(() => resolver.resolve('/escape.txt'));
    });

    test('resolveAndReadUtf8_returnRealFile', () async {
      final resolver = WebFileResolver(webRootPath: () => 'assets/web');
      final resolved = await resolver.resolve('/javascript/spa.js');
      expect(
        resolved.uri.pathSegments.join('/'),
        endsWith('web/javascript/spa.js'),
      );

      final body = await resolver.readUtf8(resolved);
      expect(body, isNotNull);
      expect(body.trim(), isNotEmpty);
    });

    test('resolve_rejectsInvalidRequestsAndPaths', () async {
      final resolver = WebFileResolver(webRootPath: () => '.');
      await expectFileResolveError(() => resolver.resolve(null));
      await expectFileResolveError(() => resolver.resolve('/'));
      await expectFileResolveError(() => resolver.resolve('/../pom.xml'));
    });

    test('resolve_rejectsMissingFile', () async {
      final resolver = WebFileResolver(webRootPath: () => 'assets/web');
      final error = await expectFileResolveError(
        () => resolver.resolve('/css/does-not-exist.css'),
      );
      expect(error.message, contains('File not found'));
    });
  });
}

Future<WebFileResolveException> expectFileResolveError(
  Future<Object?> Function() operation,
) async {
  try {
    await operation();
  } catch (error) {
    if (error is UnimplementedError) rethrow;
    expect(error, isA<WebFileResolveException>());
    return error as WebFileResolveException;
  }
  fail('Expected a web file resolution exception');
}
