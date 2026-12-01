import 'dart:io';

import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_database_sync_service.dart';
import 'package:test/test.dart';

void main() {
  test('syncDatabaseInto updates the active connection and preserves local settings', () {
    final directory = Directory.systemTemp.createTempSync('uiptv-live-sync-');
    final localPath = '${directory.path}/local.db';
    final remotePath = '${directory.path}/remote.db';
    final local = _createDatabase(
      localPath,
      theme: 'LIGHT',
      player: 'local-player',
    );
    final remote = _createDatabase(
      remotePath,
      theme: 'DARK',
      player: 'remote-player',
    );
    addTearDown(() {
      local.close();
      remote.close();
      directory.deleteSync(recursive: true);
    });
    local.execute("INSERT INTO Account(accountName) VALUES ('local-only')");
    remote.execute(
      "INSERT INTO Account(accountName) VALUES ('remote-account')",
    );

    final report = const SqliteDatabaseSyncService().syncDatabaseInto(
      sourcePath: remotePath,
      target: local,
      syncConfiguration: false,
      syncExternalPlayerPaths: false,
    );

    expect(local.integrityCheck(), 'ok');
    expect(local.query('SELECT accountName FROM Account'), [
      {'accountName': 'remote-account'},
    ]);
    expect(
      local.query('SELECT themeMode, playerPath1 FROM Configuration').single,
      {'themeMode': 'LIGHT', 'playerPath1': 'local-player'},
    );
    expect(report.configurationCopied, isFalse);
    expect(report.tableRowCounts['Account'], 1);
  });

  test('syncDatabaseInto honors configuration and external path selection', () {
    final directory = Directory.systemTemp.createTempSync('uiptv-live-sync-');
    final localPath = '${directory.path}/local.db';
    final remotePath = '${directory.path}/remote.db';
    final local = _createDatabase(
      localPath,
      theme: 'LIGHT',
      player: 'local-player',
    );
    final remote = _createDatabase(
      remotePath,
      theme: 'DARK',
      player: 'remote-player',
    );
    addTearDown(() {
      local.close();
      remote.close();
      directory.deleteSync(recursive: true);
    });

    final report = const SqliteDatabaseSyncService().syncDatabaseInto(
      sourcePath: remotePath,
      target: local,
      syncConfiguration: true,
      syncExternalPlayerPaths: false,
    );

    expect(
      local.query('SELECT themeMode, playerPath1 FROM Configuration').single,
      {'themeMode': 'DARK', 'playerPath1': 'local-player'},
    );
    expect(report.configurationCopied, isTrue);
  });
}

SqliteDatabase _createDatabase(
  String path, {
  required String theme,
  required String player,
}) {
  final database = SqliteDatabase.open(path);
  database.executeScript('''
    CREATE TABLE Configuration (
      id INTEGER PRIMARY KEY,
      themeMode TEXT,
      playerPath1 TEXT,
      playerPath2 TEXT,
      playerPath3 TEXT,
      defaultPlayerPath TEXT
    );
    CREATE TABLE Account (id INTEGER PRIMARY KEY, accountName TEXT NOT NULL);
  ''');
  database.execute(
    'INSERT INTO Configuration(id, themeMode, playerPath1) VALUES (1, ?, ?)',
    [theme, player],
  );
  return database;
}
