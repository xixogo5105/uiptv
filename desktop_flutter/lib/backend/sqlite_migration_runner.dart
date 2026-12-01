import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'database_access_exception.dart';
import 'database_migration_utilities.dart';
import 'sqlite_database.dart';

class SqliteMigrationResources {
  const SqliteMigrationResources(this.directory) : _contents = null;

  const SqliteMigrationResources.fromContents(Map<String, String> contents)
    : directory = null,
      _contents = contents;

  final Directory? directory;
  final Map<String, String>? _contents;

  bool exists(String? name) {
    if (name == null || name.trim().isEmpty) return false;
    if (_contents != null) return _contents.containsKey(name);
    return File('${directory!.path}/$name').existsSync();
  }

  String read(String name) {
    final contents = _contents;
    if (contents != null) {
      final value = contents[name];
      if (value == null) {
        throw StateError('Migration resource not found: $name');
      }
      return value;
    }
    final file = File('${directory!.path}/$name');
    if (!file.existsSync()) {
      throw StateError('Migration resource not found: $name');
    }
    return file.readAsStringSync();
  }

  List<String> readNames([String name = 'migrations.txt']) =>
      parseMigrationNames(read(name));

  String checksum(String content) =>
      sha256.convert(utf8.encode(content)).toString();

  static List<String> parseMigrationNames(String content) => content
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
}

class SqliteMigrationRunner {
  const SqliteMigrationRunner({
    required this.resources,
    this.busyTimeout = const Duration(milliseconds: 25),
    this.retryDelay = const Duration(milliseconds: 10),
    this.retryAttempts = 6,
    this.sleeper,
  });

  static const String schemaMigrationsTable = 'schema_migrations';
  static const String epgRemovalMigration = '0222_remove_epg_caches.sql';

  final SqliteMigrationResources resources;
  final Duration busyTimeout;
  final Duration retryDelay;
  final int retryAttempts;
  final void Function(Duration)? sleeper;

  void initialize(String databasePath, {List<String>? migrationNames}) {
    final file = File(databasePath);
    file.parent.createSync(recursive: true);
    Object? lastError;
    for (var attempt = 1; attempt <= retryAttempts; attempt++) {
      SqliteDatabase? database;
      try {
        database = SqliteDatabase.open(databasePath, busyTimeout: busyTimeout);
        applyPatches(database, migrationNames: migrationNames);
        return;
      } on Object catch (error) {
        lastError = error;
        if (!SqliteMigrationUtilities.isBusy(error) ||
            attempt == retryAttempts) {
          throw DatabaseAccessException(
            'Unable to initialize database migrations',
            error,
          );
        }
      } finally {
        database?.close();
      }
      SqliteMigrationUtilities.sleepBeforeRetry(
        delay: retryDelay,
        sleeper: sleeper,
      );
    }
    throw DatabaseAccessException(
      'Unable to initialize database migrations',
      lastError,
    );
  }

  void applyPatches(SqliteDatabase database, {List<String>? migrationNames}) {
    final names = migrationNames ?? resources.readNames();
    _createMigrationsTable(database);

    var compactAfterEpgRemoval = false;
    for (final name in names) {
      if (name == epgRemovalMigration) {
        final previous = _migrationRecord(database, name);
        compactAfterEpgRemoval =
            previous == null || previous['status'] != 'success';
      }
      _applyMigration(database, name);
    }

    if (compactAfterEpgRemoval && names.contains(epgRemovalMigration)) {
      final current = _migrationRecord(database, epgRemovalMigration);
      if (current?['status'] == 'success') {
        try {
          database.executeScript('VACUUM');
        } on Object catch (error) {
          final checksum = resources.checksum(
            resources.read(epgRemovalMigration),
          );
          _upsertMigration(
            database,
            epgRemovalMigration,
            checksum,
            'failed',
            'Guide tables removed; compaction pending: ${SqliteMigrationUtilities.safeError(error)}',
          );
        }
      }
    }
  }

  void applyNamedMigrations(SqliteDatabase database, List<String> names) {
    _createMigrationsTable(database);
    for (final name in names) {
      _applyMigration(database, name);
    }
  }

  void _createMigrationsTable(SqliteDatabase database) {
    database.executeScript('''
      CREATE TABLE IF NOT EXISTS $schemaMigrationsTable (
        name TEXT PRIMARY KEY,
        checksum TEXT NOT NULL,
        status TEXT NOT NULL,
        applied_at INTEGER NOT NULL,
        error_message TEXT
      )
    ''');
  }

  void _applyMigration(SqliteDatabase database, String name) {
    final sql = resources.read(name);
    final checksum = resources.checksum(sql);
    final existing = _migrationRecord(database, name);
    if (existing?['status'] == 'success' && existing?['checksum'] == checksum) {
      return;
    }

    try {
      database.transaction(() {
        _executeMigrationContent(database, sql);
        _upsertMigration(database, name, checksum, 'success', null);
      });
    } on Object catch (error) {
      if (SqliteMigrationUtilities.isBusy(error)) rethrow;
      _upsertMigration(
        database,
        name,
        checksum,
        'failed',
        SqliteMigrationUtilities.safeError(error),
      );
    }
  }

  void _executeMigrationContent(SqliteDatabase database, String sql) {
    for (final line in sql.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.startsWith('--@')) {
        SqliteMigrationUtilities.executeDirective(database, trimmed);
      }
    }
    database.executeScript(sql);
  }

  Map<String, Object?>? _migrationRecord(SqliteDatabase database, String name) {
    final rows = database.query(
      'SELECT checksum, status FROM $schemaMigrationsTable WHERE name = ?',
      [name],
    );
    return rows.isEmpty ? null : rows.single;
  }

  void _upsertMigration(
    SqliteDatabase database,
    String name,
    String checksum,
    String status,
    String? errorMessage,
  ) {
    database.execute(
      'INSERT INTO $schemaMigrationsTable '
      '(name, checksum, status, applied_at, error_message) VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT(name) DO UPDATE SET checksum=excluded.checksum, '
      'status=excluded.status, applied_at=excluded.applied_at, '
      'error_message=excluded.error_message',
      [
        name,
        checksum,
        status,
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        errorMessage,
      ],
    );
  }
}
