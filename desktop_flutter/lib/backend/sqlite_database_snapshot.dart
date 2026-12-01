import 'sqlite_database.dart';

class SqliteDatabaseSnapshot {
  const SqliteDatabaseSnapshot._();

  static void restore(String sourcePath, String targetPath) {
    final source = SqliteDatabase.open(sourcePath);
    SqliteDatabase? target;
    try {
      if (source.integrityCheck() != 'ok') {
        throw const SqliteDatabaseException(
          'Snapshot database failed integrity check',
          1,
        );
      }
      target = SqliteDatabase.open(
        targetPath,
        busyTimeout: const Duration(milliseconds: 25),
      );
      if (target.journalMode == 'wal' && source.pageSize != target.pageSize) {
        throw const SqliteDatabaseException(
          'Snapshot page size does not match the active WAL database',
          1,
        );
      }
      source.backupTo(target, pagesPerStep: 16);
      if (target.integrityCheck() != 'ok') {
        throw const SqliteDatabaseException(
          'Restored database failed integrity check',
          1,
        );
      }
    } finally {
      target?.close();
      source.close();
    }
  }

  static void requireIntegrity(String path) {
    final database = SqliteDatabase.open(path);
    try {
      if (database.integrityCheck() != 'ok') {
        throw const SqliteDatabaseException('Database is corrupt', 1);
      }
    } finally {
      database.close();
    }
  }
}
