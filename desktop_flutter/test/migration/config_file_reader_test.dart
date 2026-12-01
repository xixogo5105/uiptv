import 'dart:io';

import 'package:desktop_flutter/backend/config_file_reader.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late File ini;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('uiptv-ini-test-');
    addTearDown(() => directory.delete(recursive: true));
    ini = File.fromUri(directory.uri.resolve('uiptv.ini'));
  });

  test('getDbPathFromConfigFileReturnsNullWhenIniMissing', () async {
    final missing = File.fromUri(directory.uri.resolve('missing.ini'));
    expect(await ConfigFileReader(missing).readDbPath(), isNull);
  });

  test('getDbPathFromConfigFileReadsDbPath', () async {
    await ini.writeAsString('db.path=/external/ssd/uiptv.db\n');
    expect(await ConfigFileReader(ini).readDbPath(), '/external/ssd/uiptv.db');
  });

  test('getThumbnailTmpCacheDirReturnsNullWhenKeyMissing', () async {
    expect(await ConfigFileReader(ini).readThumbnailCachePath(), isNull);
  });

  test('getThumbnailTmpCacheDirReturnsNullWhenRelativePath', () async {
    await ini.writeAsString('thumbnail.tmp.cache.dir=relative/path\n');
    expect(await ConfigFileReader(ini).readThumbnailCachePath(), isNull);
  });

  test('getThumbnailTmpCacheDirReturnsAbsolutePath', () async {
    final absolute = File.fromUri(directory.uri.resolve('thumbnails'))
        .absolute
        .path;
    final configPath = absolute.replaceAll(r'\', '/');
    await ini.writeAsString('thumbnail.tmp.cache.dir=$configPath\n');
    expect(await ConfigFileReader(ini).readThumbnailCachePath(), absolute);
  });

  test('getThumbnailCacheTtlReturnsDefaultInHoursWhenMissing', () async {
    expect(await ConfigFileReader(ini).readThumbnailTtlHours(), 7 * 24);
  });

  group('getThumbnailCacheTtlParsesVariousFormats', () {
    for (final (input, hours) in [
      ('14', 14 * 24),
      ('12h', 12),
      ('6H', 6),
      ('14 days', 14 * 24),
      ('14D', 14 * 24),
      ('14 d', 14 * 24),
      ('0', 24),
      ('0h', 1),
    ]) {
      test(input, () async {
        await ini.writeAsString('thumbnail.cache.ttl=$input\n');
        expect(await ConfigFileReader(ini).readThumbnailTtlHours(), hours);
      });
    }
  });

  test('getThumbnailCacheTtlReturnsDefaultWhenFileCorrupt', () async {
    await ini.writeAsString('this is not valid ini content {[\n');
    expect(await ConfigFileReader(ini).readThumbnailTtlHours(), 7 * 24);
  });
}
