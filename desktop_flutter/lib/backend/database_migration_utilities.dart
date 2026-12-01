import 'dart:io';

import 'database_access_exception.dart';
import 'sqlite_database.dart';

class SafeDatabaseValues {
  const SafeDatabaseValues._();

  static String? stringValue(Map<String, Object?> row, String column) {
    try {
      return row[column]?.toString();
    } on Object {
      return null;
    }
  }

  static int integerValue(Map<String, Object?> row, String column) {
    try {
      final value = row[column];
      if (value == null) return 0;
      if (value is num) return value.toInt();
      final text = value.toString().trim();
      return text.isEmpty ? 0 : int.tryParse(text) ?? 0;
    } on Object {
      return 0;
    }
  }

  static bool booleanValue(Map<String, Object?> row, String column) =>
      integerValue(row, column) != 0;
}

class DatabaseSchemaSelector {
  const DatabaseSchemaSelector();

  void applySchema({
    required bool migrationsAvailable,
    required bool baselineAvailable,
    required void Function() applyMigrations,
    required void Function() applyBaseline,
  }) {
    if (migrationsAvailable) {
      applyMigrations();
      return;
    }
    if (baselineAvailable) {
      applyBaseline();
      return;
    }
    throw StateError('No database schema resources are available.');
  }
}

class SqliteMigrationUtilities {
  const SqliteMigrationUtilities._();

  static String? findDirectiveLine(String? sql) {
    if (sql == null) return null;
    for (final line in sql.split(RegExp(r'\r?\n'))) {
      final normalized = line.trim();
      if (normalized.startsWith('--@')) return normalized;
    }
    return null;
  }

  static String safeError(Object? error) {
    if (error == null) return '';
    if (error is ArgumentError) return 'IllegalArgumentException';
    final message = switch (error) {
      SqliteDatabaseException error => error.message,
      DatabaseAccessException error => error.message,
      MigrationReportedError error => error.message ?? '',
      _ => error.toString(),
    };
    if (message.trim().isEmpty) {
      return error is MigrationReportedError
          ? error.exceptionName
          : error.runtimeType.toString();
    }
    return message.length <= 1000 ? message : message.substring(0, 1000);
  }

  static bool resourceExists(String? path) {
    if (path == null || path.trim().isEmpty) return false;
    return FileSystemEntity.typeSync(path, followLinks: true) ==
        FileSystemEntityType.file;
  }

  static void executeDirective(SqliteDatabase database, String directive) {
    final match = RegExp(
      r'^--@(add_column|drop_column)\s+([A-Za-z_][A-Za-z0-9_]*)\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s+(.+))?$',
    ).firstMatch(directive.trim());
    if (match == null) {
      throw const SqliteDatabaseException(
        'Unsupported or malformed migration directive.',
        1,
      );
    }
    final operation = match.group(1)!;
    final table = match.group(2)!;
    final column = match.group(3)!;
    final declaration = match.group(4)?.trim();
    final columns = database.query('PRAGMA table_info("$table")');
    final exists = columns.any(
      (row) => (row['name'] as String).toLowerCase() == column.toLowerCase(),
    );
    if (operation == 'add_column') {
      if (exists) return;
      if (declaration == null ||
          !RegExp(r'^[A-Za-z][A-Za-z0-9_]*(?:\s+.*)?$').hasMatch(declaration)) {
        throw const SqliteDatabaseException(
          'Invalid add-column declaration.',
          1,
        );
      }
      database.executeScript(
        'ALTER TABLE "$table" ADD COLUMN "$column" $declaration',
      );
      return;
    }
    if (!exists) return;
    database.executeScript('ALTER TABLE "$table" DROP COLUMN "$column"');
  }

  static bool isBusy(Object error) {
    final visited = <Object>{};
    Object? current = error;
    while (current != null && visited.add(current)) {
      if (current is SqliteDatabaseException &&
          (current.code == 5 || current.code == 6)) {
        return true;
      }
      if (current is DatabaseAccessException) {
        current = current.cause;
      } else {
        return false;
      }
    }
    return false;
  }

  static void sleepBeforeRetry({
    Duration delay = const Duration(milliseconds: 10),
    void Function(Duration)? sleeper,
  }) {
    try {
      (sleeper ?? sleep)(delay);
    } on Object catch (error) {
      throw DatabaseAccessException(
        'Database retry wait was interrupted.',
        error,
      );
    }
  }
}

class MigrationReportedError implements Exception {
  const MigrationReportedError(this.exceptionName, this.message);

  final String exceptionName;
  final String? message;

  @override
  String toString() => message ?? exceptionName;
}
