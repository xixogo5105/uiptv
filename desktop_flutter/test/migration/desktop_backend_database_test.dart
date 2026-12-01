import 'dart:io';

import 'package:desktop_flutter/backend/desktop_backend_database.dart';
import 'package:test/test.dart';

void main() {
  test('bundledJavaMigrationsInitializeAndReopenTheProductionDatabase', () async {
    final directory = Directory.systemTemp.createTempSync('desktop-db-boot-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final migrationDirectory = Directory('assets/db/migrations');

    Future<String> readAsset(String name) =>
        File('${migrationDirectory.path}/${name.split('/').last}')
            .readAsString();

    final opened = await DesktopBackendDatabase.open(
      readAsset: readAsset,
      databaseFile: File('${directory.path}/uiptv.db'),
    );
    expect(opened.connection.integrityCheck(), 'ok');
    expect(opened.file.existsSync(), isTrue);
    expect(
      opened.connection.query(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='Account'",
      ),
      hasLength(1),
    );
    expect(
      opened.connection
          .query(
            "SELECT status FROM schema_migrations WHERE name = '0222_remove_epg_caches.sql'",
          )
          .single['status'],
      'success',
    );
    if (!Platform.isWindows) {
      expect(FileStat.statSync(opened.file.path).mode & 0x1ff, 0x180);
    }
    final firstMigrationCount = opened.connection
        .query('SELECT COUNT(*) AS count FROM schema_migrations')
        .single['count'];
    opened.close();

    final reopened = await DesktopBackendDatabase.open(
      readAsset: readAsset,
      databaseFile: File('${directory.path}/uiptv.db'),
    );
    expect(reopened.connection.integrityCheck(), 'ok');
    expect(
      reopened.connection
          .query('SELECT COUNT(*) AS count FROM schema_migrations')
          .single['count'],
      firstMigrationCount,
    );
    reopened.close();
  });

  test('defaultDatabasePathMatchesTheJavaDatabaseLocation', () {
    expect(
      DesktopBackendDatabase.defaultDatabasePath(
        environment: const {'HOME': '/home/tester'},
      ),
      Platform.isLinux
          ? '/home/tester/.config/uiptv/uiptv.db'
          : '/home/tester/uiptv/uiptv.db',
    );
  });

  test('honorsDatabasePathFromJavaUserConfig', () async {
    final directory = Directory.systemTemp.createTempSync('desktop-db-config-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final config = File('${directory.path}/uiptv/uiptv.ini')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('db.path=${directory.path}/custom.sqlite\n');
    final migrations = Directory('assets/db/migrations');

    final opened = await DesktopBackendDatabase.open(
      configFile: config,
      homeDirectory: directory.path,
      readAsset: (name) =>
          File('${migrations.path}/${name.split('/').last}').readAsString(),
    );
    expect(opened.file.path, '${directory.path}/custom.sqlite');
    opened.close();
  });
}
