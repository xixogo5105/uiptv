import 'dart:io';

import 'database_migration_contract.dart';
import 'sqlite_database.dart';
import 'sqlite_database_snapshot.dart';

class SqliteDatabaseSyncReport {
  const SqliteDatabaseSyncReport({
    required this.configurationRequested,
    required this.configurationCopied,
    required this.externalPlayerPathsIncluded,
    required this.tableRowCounts,
  });

  final bool configurationRequested;
  final bool configurationCopied;
  final bool externalPlayerPathsIncluded;
  final Map<String, int> tableRowCounts;
}

/// Replaces the target with a consistent source snapshot while retaining the
/// target configuration fields that the sync request excludes.
class SqliteDatabaseSyncService {
  const SqliteDatabaseSyncService();

  static const Set<String> externalPlayerPathColumns = {
    'playerPath1',
    'playerPath2',
    'playerPath3',
    'defaultPlayerPath',
  };

  SqliteDatabaseSyncReport syncDatabases({
    required String sourcePath,
    required String targetPath,
    required bool syncConfiguration,
    required bool syncExternalPlayerPaths,
  }) {
    final directory = Directory.systemTemp.createTempSync('uiptv-db-sync-');
    final snapshotPath = '${directory.path}/source-snapshot.db';
    try {
      final source = SqliteDatabase.open(sourcePath);
      final snapshot = SqliteDatabase.open(snapshotPath);
      try {
        source.backupTo(snapshot);
        if (snapshot.integrityCheck() != 'ok') {
          throw const SqliteDatabaseException(
            'Source database snapshot failed integrity check',
            1,
          );
        }
      } finally {
        snapshot.close();
        source.close();
      }

      final target = SqliteDatabase.open(targetPath);
      try {
        final targetHasConfiguration = _tableExists(target, 'Configuration');
        final snapshotDb = SqliteDatabase.open(snapshotPath);
        try {
          if (!syncConfiguration && targetHasConfiguration) {
            _replaceConfigurationRows(target, snapshotDb);
          } else if (syncConfiguration &&
              !syncExternalPlayerPaths &&
              targetHasConfiguration) {
            _restorePlayerPaths(target, snapshotDb);
          }
        } finally {
          snapshotDb.close();
        }
      } finally {
        target.close();
      }

      SqliteDatabaseSnapshot.restore(snapshotPath, targetPath);
      final restored = SqliteDatabase.open(targetPath);
      try {
        final counts = <String, int>{};
        for (final table in const CurrentDatabaseSchema().tableNames) {
          if (_tableExists(restored, table)) {
            counts[table] =
                (restored
                            .query(
                              'SELECT COUNT(*) AS count FROM "${_quote(table)}"',
                            )
                            .single['count']!
                        as num)
                    .toInt();
          }
        }
        return SqliteDatabaseSyncReport(
          configurationRequested: syncConfiguration,
          configurationCopied:
              syncConfiguration &&
              _tableExists(restored, 'Configuration') &&
              _count(restored, 'Configuration') > 0,
          externalPlayerPathsIncluded: syncExternalPlayerPaths,
          tableRowCounts: Map.unmodifiable(counts),
        );
      } finally {
        restored.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  /// Applies a verified source snapshot through an already-open connection.
  ///
  /// The desktop runtime keeps this connection in use by app services and the
  /// Shelf server. Replacing the database file behind that connection would
  /// leave those services attached to the old inode on POSIX systems. SQLite's
  /// backup API updates the live handle instead while preserving the same
  /// configuration exclusions as [syncDatabases].
  SqliteDatabaseSyncReport syncDatabaseInto({
    required String sourcePath,
    required SqliteDatabase target,
    required bool syncConfiguration,
    required bool syncExternalPlayerPaths,
  }) {
    final directory = Directory.systemTemp.createTempSync('uiptv-db-sync-');
    final snapshotPath = '${directory.path}/source-snapshot.db';
    try {
      final source = SqliteDatabase.open(sourcePath);
      final snapshot = SqliteDatabase.open(snapshotPath);
      try {
        source.backupTo(snapshot);
        if (snapshot.integrityCheck() != 'ok') {
          throw const SqliteDatabaseException(
            'Source database snapshot failed integrity check',
            1,
          );
        }
        if (!syncConfiguration && _tableExists(target, 'Configuration')) {
          _replaceConfigurationRows(target, snapshot);
        } else if (syncConfiguration &&
            !syncExternalPlayerPaths &&
            _tableExists(target, 'Configuration')) {
          _restorePlayerPaths(target, snapshot);
        }
        snapshot.backupTo(target);
      } finally {
        snapshot.close();
        source.close();
      }
      if (target.integrityCheck() != 'ok') {
        throw const SqliteDatabaseException(
          'Restored database failed integrity check',
          1,
        );
      }
      final counts = <String, int>{};
      for (final table in const CurrentDatabaseSchema().tableNames) {
        if (_tableExists(target, table)) {
          counts[table] = _count(target, table);
        }
      }
      return SqliteDatabaseSyncReport(
        configurationRequested: syncConfiguration,
        configurationCopied:
            syncConfiguration &&
            _tableExists(target, 'Configuration') &&
            _count(target, 'Configuration') > 0,
        externalPlayerPathsIncluded: syncExternalPlayerPaths,
        tableRowCounts: Map.unmodifiable(counts),
      );
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  void _replaceConfigurationRows(
    SqliteDatabase target,
    SqliteDatabase sourceSnapshot,
  ) {
    if (!_tableExists(sourceSnapshot, 'Configuration')) return;
    final targetColumns = _columns(target, 'Configuration');
    final sourceColumns = _columns(sourceSnapshot, 'Configuration');
    final commonColumns = sourceColumns
        .where(targetColumns.contains)
        .toList(growable: false);
    final preservedRows = _rows(target, 'Configuration', targetColumns);
    sourceSnapshot.transaction(() {
      sourceSnapshot.executeScript('DELETE FROM Configuration');
      _insertRows(
        sourceSnapshot,
        'Configuration',
        commonColumns,
        preservedRows,
      );
    });
  }

  void _restorePlayerPaths(
    SqliteDatabase target,
    SqliteDatabase sourceSnapshot,
  ) {
    if (!_tableExists(sourceSnapshot, 'Configuration')) return;
    final targetColumns = _columns(target, 'Configuration');
    final snapshotColumns = _columns(sourceSnapshot, 'Configuration');
    final columns = externalPlayerPathColumns
        .where(targetColumns.contains)
        .where(snapshotColumns.contains)
        .toList(growable: false);
    if (columns.isEmpty) return;
    final targetRows = _rows(target, 'Configuration', targetColumns);
    if (targetRows.isEmpty) return;
    var snapshotRows = _rows(sourceSnapshot, 'Configuration', snapshotColumns);
    if (snapshotRows.isEmpty) {
      sourceSnapshot.executeScript('INSERT INTO Configuration(id) VALUES (1)');
      snapshotRows = _rows(sourceSnapshot, 'Configuration', snapshotColumns);
    }
    final values = targetRows.first;
    final first = snapshotRows.first;
    final assignments = columns
        .map((column) => '"${_quote(column)}" = ?')
        .join(', ');
    sourceSnapshot.execute(
      'UPDATE Configuration SET $assignments WHERE id = ?',
      [for (final column in columns) values[column], first['id'] ?? 1],
    );
  }

  List<Map<String, Object?>> _rows(
    SqliteDatabase database,
    String table,
    List<String> columns,
  ) {
    if (columns.isEmpty) return const [];
    final names = columns.map((column) => '"${_quote(column)}"').join(', ');
    return database.query('SELECT $names FROM "${_quote(table)}" ORDER BY id');
  }

  void _insertRows(
    SqliteDatabase database,
    String table,
    List<String> columns,
    List<Map<String, Object?>> rows,
  ) {
    if (columns.isEmpty || rows.isEmpty) return;
    final names = columns.map((column) => '"${_quote(column)}"').join(', ');
    final placeholders = List.filled(columns.length, '?').join(', ');
    for (final row in rows) {
      database.execute(
        'INSERT INTO "${_quote(table)}" ($names) VALUES ($placeholders)',
        [for (final column in columns) row[column]],
      );
    }
  }

  bool _tableExists(SqliteDatabase database, String table) => database.query(
    "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
    [table],
  ).isNotEmpty;

  List<String> _columns(SqliteDatabase database, String table) => [
    for (final row in database.query('PRAGMA table_info("${_quote(table)}")'))
      row['name']! as String,
  ];

  int _count(SqliteDatabase database, String table) =>
      (database.query('SELECT COUNT(*) AS count FROM "$table"').single['count']!
              as num)
          .toInt();

  String _quote(String identifier) => identifier.replaceAll('"', '""');
}
