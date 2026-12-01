import 'dart:io';

import 'database_migration_utilities.dart';
import 'sqlite_database.dart';
import 'sqlite_migration_runner.dart';

class MigrationInitializationResult {
  const MigrationInitializationResult({
    required this.tableExists,
    required this.total,
    required this.success,
    required this.failed,
  });

  final bool tableExists;
  final int total;
  final int success;
  final int failed;
}

class MigrationRepairResult {
  const MigrationRepairResult({
    required this.configurationColumnRestored,
    required this.accountColumnRestored,
    required this.bookmarkOrderCreated,
    required this.configurationMigrationStatus,
    required this.accountMigrationStatus,
    required this.bookmarkOrderMigrationStatus,
  });

  final bool configurationColumnRestored;
  final bool accountColumnRestored;
  final bool bookmarkOrderCreated;
  final String configurationMigrationStatus;
  final String accountMigrationStatus;
  final String bookmarkOrderMigrationStatus;
}

class MigrationContinuationResult {
  const MigrationContinuationResult(
    this.failedMigrationStatus,
    this.laterMigrationStatus,
  );

  final String failedMigrationStatus;
  final String laterMigrationStatus;
}

class BookmarkOrderSeedResult {
  const BookmarkOrderSeedResult(
    this.tableExists,
    this.rowCount,
    this.legacyRows,
    this.createStatus,
    this.seedStatus,
  );

  final bool tableExists;
  final int rowCount;
  final Map<String, int> legacyRows;
  final String createStatus;
  final String seedStatus;
}

class MigrationRetryResult {
  const MigrationRetryResult(
    this.firstStatus,
    this.firstErrorExists,
    this.secondStatus,
    this.secondError,
  );

  final String firstStatus;
  final bool firstErrorExists;
  final String secondStatus;
  final String? secondError;
}

class MigrationChecksumRepairResult {
  const MigrationChecksumRepairResult({
    required this.columnRestored,
    required this.status,
    required this.checksum,
    required this.appliedAt,
    required this.errorMessage,
  });

  final bool columnRestored;
  final String status;
  final String checksum;
  final int appliedAt;
  final String? errorMessage;
}

class MigrationIdempotencyResult {
  const MigrationIdempotencyResult(
    this.beforeAppliedAt,
    this.afterAppliedAt,
    this.beforeSuccessCount,
    this.afterSuccessCount,
  );

  final int beforeAppliedAt;
  final int afterAppliedAt;
  final int beforeSuccessCount;
  final int afterSuccessCount;
}

class MigrationDirectiveResult {
  const MigrationDirectiveResult({
    required this.directive,
    required this.noDirective,
    required this.addedColumn,
    required this.duplicateAddAccepted,
    required this.dropExecuted,
    required this.invalidSyntaxRejected,
    required this.unsupportedDirectiveRejected,
    required this.firstStatementCount,
    required this.batchStatementCount,
    required this.missingColumnAbsent,
  });

  final String? directive;
  final String? noDirective;
  final bool addedColumn;
  final bool duplicateAddAccepted;
  final bool dropExecuted;
  final bool invalidSyntaxRejected;
  final bool unsupportedDirectiveRejected;
  final int firstStatementCount;
  final int batchStatementCount;
  final bool missingColumnAbsent;
}

class MigrationResourcesResult {
  const MigrationResourcesResult({
    required this.migrationListAvailable,
    required this.contextResourceAvailable,
    required this.localFileAvailable,
    required this.directoryRejected,
    required this.nullResourceAbsent,
    required this.missingResourceRejected,
    required this.migrationListContainsBaseline,
    required this.checksumHexLength,
    required this.checksumStable,
    required this.safeNullError,
    required this.safeNullMessage,
    required this.safeBlankMessage,
    required this.truncatedErrorLength,
    required this.safeMessage,
    required this.mockMigrationNames,
  });

  final bool migrationListAvailable;
  final bool contextResourceAvailable;
  final bool localFileAvailable;
  final bool directoryRejected;
  final bool nullResourceAbsent;
  final bool missingResourceRejected;
  final bool migrationListContainsBaseline;
  final int checksumHexLength;
  final bool checksumStable;
  final String safeNullError;
  final String safeNullMessage;
  final String safeBlankMessage;
  final int truncatedErrorLength;
  final String safeMessage;
  final List<String> mockMigrationNames;
}

class DatabaseMigrationIntegrityContract {
  DatabaseMigrationIntegrityContract({Directory? migrationDirectory})
    : resources = SqliteMigrationResources(
        migrationDirectory ?? Directory('assets/db/migrations'),
      );

  static const String _bookmarkOrderCreate =
      '0141_create_bookmark_order_table.sql';
  static const String _bookmarkOrderSeed = '0142_seed_bookmark_order_table.sql';
  static const String _embeddedPlayer =
      '0115_add_configuration_embedded_player.sql';
  static const String _accountPin = '0113_add_account_pin_to_top.sql';
  static const String _cacheExpiry =
      '0159_add_configuration_cache_expiry_days.sql';

  final SqliteMigrationResources resources;

  SqliteMigrationRunner _runner({
    Duration busyTimeout = const Duration(milliseconds: 25),
    void Function(Duration)? sleeper,
  }) => SqliteMigrationRunner(
    resources: resources,
    busyTimeout: busyTimeout,
    sleeper: sleeper,
  );

  MigrationInitializationResult initializeFromMigrationNames(
    List<String> names,
  ) {
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-migrations-init-',
    );
    final path = '${directory.path}/test.db';
    try {
      _runner().initialize(path, migrationNames: names);
      final database = SqliteDatabase.open(path);
      try {
        final statusCounts = database.query(
          'SELECT status, COUNT(*) AS count FROM schema_migrations GROUP BY status',
        );
        var success = 0;
        var failed = 0;
        for (final row in statusCounts) {
          if (row['status'] == 'success') success = row['count']! as int;
          if (row['status'] == 'failed') failed = row['count']! as int;
        }
        final total = _count(database, 'schema_migrations');
        return MigrationInitializationResult(
          tableExists: _tableExists(database, 'schema_migrations'),
          total: total,
          success: success,
          failed: failed,
        );
      } finally {
        database.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  MigrationRepairResult rerunMissingMigrations() =>
      _withInitializedDatabase((database, runner, names) {
        database.executeScript('''
          ALTER TABLE Configuration DROP COLUMN embeddedPlayer;
          ALTER TABLE Account DROP COLUMN pinToTop;
          DROP TABLE IF EXISTS BookmarkOrder;
          DELETE FROM schema_migrations WHERE name IN (
            '$_embeddedPlayer', '$_accountPin', '$_bookmarkOrderCreate', '$_bookmarkOrderSeed'
          );
        ''');
        runner.applyPatches(database, migrationNames: names);
        return MigrationRepairResult(
          configurationColumnRestored: _columnExists(
            database,
            'Configuration',
            'embeddedPlayer',
          ),
          accountColumnRestored: _columnExists(database, 'Account', 'pinToTop'),
          bookmarkOrderCreated: _tableExists(database, 'BookmarkOrder'),
          configurationMigrationStatus: _status(database, _embeddedPlayer),
          accountMigrationStatus: _status(database, _accountPin),
          bookmarkOrderMigrationStatus: _status(database, _bookmarkOrderCreate),
        );
      });

  MigrationContinuationResult continueAfterFailedMigration() =>
      _withInitializedDatabase((database, runner, names) {
        database.executeScript('''
          DROP TABLE IF EXISTS Bookmark;
          DELETE FROM schema_migrations WHERE name IN (
            '$_bookmarkOrderSeed', '$_cacheExpiry'
          );
        ''');
        runner.applyPatches(database, migrationNames: names);
        return MigrationContinuationResult(
          _status(database, _bookmarkOrderSeed),
          _status(database, _cacheExpiry),
        );
      });

  bool initRecoversFromTemporaryLock() {
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-migration-lock-',
    );
    final path = '${directory.path}/locked.db';
    final locker = SqliteDatabase.open(
      path,
      busyTimeout: const Duration(milliseconds: 2),
    );
    var released = false;
    try {
      locker.executeScript('BEGIN EXCLUSIVE');
      final runner = _runner(
        busyTimeout: const Duration(milliseconds: 2),
        sleeper: (_) {
          if (!released) {
            locker.executeScript('COMMIT');
            released = true;
          }
        },
      );
      runner.initialize(path, migrationNames: resources.readNames());
      return released && File(path).existsSync();
    } finally {
      if (!released) {
        try {
          locker.executeScript('ROLLBACK');
        } on Object {
          // Keep the original test failure if releasing the lock also fails.
        }
      }
      locker.close();
      directory.deleteSync(recursive: true);
    }
  }

  BookmarkOrderSeedResult seedLegacyBookmarkOrder() {
    final database = SqliteDatabase.open(':memory:');
    try {
      database.executeScript('''
        CREATE TABLE Bookmark (
          id INTEGER PRIMARY KEY,
          accountName TEXT,
          categoryTitle TEXT,
          channelId TEXT,
          channelName TEXT,
          cmd TEXT,
          serverPortalUrl TEXT,
          categoryId TEXT
        );
        INSERT INTO Bookmark(id, accountName, categoryTitle, channelId, channelName, cmd, serverPortalUrl, categoryId)
          VALUES (101, 'acc', 'News', 'c1', 'Bloomberg', 'http://x', 'http://p', 'news-cat');
        INSERT INTO Bookmark(id, accountName, categoryTitle, channelId, channelName, cmd, serverPortalUrl, categoryId)
          VALUES (102, 'acc', 'Sports', 'c2', 'ESPN', 'http://y', 'http://p', 'sports-cat');
      ''');
      _runner().applyNamedMigrations(database, [
        _bookmarkOrderCreate,
        _bookmarkOrderSeed,
      ]);
      final rows = database.query(
        'SELECT bookmark_db_id, category_id FROM BookmarkOrder ORDER BY bookmark_db_id',
      );
      return BookmarkOrderSeedResult(
        _tableExists(database, 'BookmarkOrder'),
        rows.length,
        {
          for (final row in rows)
            '${row['bookmark_db_id']}:${row['category_id']}': 1,
        },
        _status(database, _bookmarkOrderCreate),
        _status(database, _bookmarkOrderSeed),
      );
    } finally {
      database.close();
    }
  }

  MigrationRetryResult retryFailedMigrationAfterRepair() =>
      _withInitializedDatabase((database, runner, names) {
        database.executeScript('''
          DROP TABLE IF EXISTS Bookmark;
          DELETE FROM schema_migrations WHERE name = '$_bookmarkOrderSeed';
        ''');
        runner.applyPatches(database, migrationNames: names);
        final firstStatus = _status(database, _bookmarkOrderSeed);
        final firstError = _errorMessage(database, _bookmarkOrderSeed);
        database.executeScript('''
          CREATE TABLE Bookmark (id INTEGER PRIMARY KEY, categoryId TEXT);
        ''');
        runner.applyPatches(database, migrationNames: names);
        return MigrationRetryResult(
          firstStatus,
          firstError != null,
          _status(database, _bookmarkOrderSeed),
          _errorMessage(database, _bookmarkOrderSeed),
        );
      });

  MigrationChecksumRepairResult repairSuccessfulMigrationChecksumDrift() =>
      _withInitializedDatabase((database, runner, names) {
        database.execute(
          "UPDATE schema_migrations SET checksum='tampered-checksum', "
          "status='success', applied_at=1, error_message='x' WHERE name = ?",
          [_embeddedPlayer],
        );
        database.executeScript(
          'ALTER TABLE Configuration DROP COLUMN embeddedPlayer',
        );
        runner.applyPatches(database, migrationNames: names);
        final row = database.query(
          'SELECT checksum, applied_at, error_message FROM schema_migrations WHERE name = ?',
          [_embeddedPlayer],
        ).single;
        return MigrationChecksumRepairResult(
          columnRestored: _columnExists(
            database,
            'Configuration',
            'embeddedPlayer',
          ),
          status: _status(database, _embeddedPlayer),
          checksum: row['checksum']! as String,
          appliedAt: row['applied_at']! as int,
          errorMessage: row['error_message'] as String?,
        );
      });

  MigrationIdempotencyResult reapplyHealthyMigrations() =>
      _withInitializedDatabase((database, runner, names) {
        final beforeAppliedAt = _appliedAt(database, _cacheExpiry);
        final beforeSuccessCount = _count(
          database,
          'schema_migrations',
          where: "status='success'",
        );
        runner.applyPatches(database, migrationNames: names);
        return MigrationIdempotencyResult(
          beforeAppliedAt,
          _appliedAt(database, _cacheExpiry),
          beforeSuccessCount,
          _count(database, 'schema_migrations', where: "status='success'"),
        );
      });

  MigrationDirectiveResult exerciseDirectiveAndSqlStatements() {
    final database = SqliteDatabase.open(':memory:');
    const add = '--@add_column TestTable name TEXT';
    const drop = '--@drop_column TestTable name';
    var invalidRejected = false;
    var unsupportedRejected = false;
    try {
      database.executeScript('CREATE TABLE TestTable(id INTEGER PRIMARY KEY)');
      SqliteMigrationUtilities.executeDirective(database, add);
      final added = _columnExists(database, 'TestTable', 'name');
      var duplicateAccepted = true;
      try {
        SqliteMigrationUtilities.executeDirective(database, add);
      } on Object {
        duplicateAccepted = false;
      }
      SqliteMigrationUtilities.executeDirective(database, drop);
      final dropped = !_columnExists(database, 'TestTable', 'name');
      try {
        SqliteMigrationUtilities.executeDirective(database, '--@add_column');
      } on Object {
        invalidRejected = true;
      }
      try {
        SqliteMigrationUtilities.executeDirective(
          database,
          '--@rename_column TestTable old new',
        );
      } on Object {
        unsupportedRejected = true;
      }
      database.executeScript('INSERT INTO TestTable(id) VALUES (1)');
      final firstStatementCount = _count(database, 'TestTable');
      database.executeScript(
        'INSERT INTO TestTable(id) VALUES (2); INSERT INTO TestTable(id) VALUES (3);',
      );
      final batchStatementCount =
          _count(database, 'TestTable') - firstStatementCount;
      return MigrationDirectiveResult(
        directive: SqliteMigrationUtilities.findDirectiveLine(add),
        noDirective: SqliteMigrationUtilities.findDirectiveLine(
          'CREATE TABLE TestTable(id INTEGER PRIMARY KEY)',
        ),
        addedColumn: added,
        duplicateAddAccepted: duplicateAccepted,
        dropExecuted: dropped,
        invalidSyntaxRejected: invalidRejected,
        unsupportedDirectiveRejected: unsupportedRejected,
        firstStatementCount: firstStatementCount,
        batchStatementCount: batchStatementCount,
        missingColumnAbsent: !_columnExists(database, 'TestTable', 'missing'),
      );
    } finally {
      database.close();
    }
  }

  MigrationResourcesResult inspectResourcesAndChecksum(
    List<String> migrationNames,
  ) {
    const baselineName = '0000_baseline.sql';
    final resourceDirectory = resources.directory;
    final migrationList = resourceDirectory == null
        ? null
        : File('${resourceDirectory.path}/migrations.txt');
    final baseline = resources.read(baselineName);
    final hash = resources.checksum(baseline);
    var missingRejected = false;
    try {
      resources.read('missing-migration-for-contract-test.sql');
    } on Object {
      missingRejected = true;
    }
    final nullMessage = MigrationReportedError('RuntimeException', null);
    final blankMessage = MigrationReportedError('RuntimeException', '  ');
    return MigrationResourcesResult(
      migrationListAvailable: migrationList?.existsSync() ?? false,
      contextResourceAvailable: resources.exists(baselineName),
      localFileAvailable: resourceDirectory == null
          ? false
          : File('${resourceDirectory.path}/$baselineName').existsSync(),
      directoryRejected: !resources.exists('.'),
      nullResourceAbsent: !resources.exists(null),
      missingResourceRejected: missingRejected,
      migrationListContainsBaseline: migrationNames.contains(baselineName),
      checksumHexLength: hash.length,
      checksumStable: hash == resources.checksum(baseline),
      safeNullError: SqliteMigrationUtilities.safeError(null),
      safeNullMessage: SqliteMigrationUtilities.safeError(nullMessage),
      safeBlankMessage: SqliteMigrationUtilities.safeError(blankMessage),
      truncatedErrorLength: SqliteMigrationUtilities.safeError(
        Exception('x' * 1200),
      ).length,
      safeMessage: SqliteMigrationUtilities.safeError(
        const MigrationReportedError('RuntimeException', 'ok'),
      ),
      mockMigrationNames: SqliteMigrationResources.parseMigrationNames(
        '# ignored\n 0000_baseline.sql \n\n',
      ),
    );
  }

  T _withInitializedDatabase<T>(
    T Function(
      SqliteDatabase database,
      SqliteMigrationRunner runner,
      List<String> names,
    )
    action,
  ) {
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-migration-contract-',
    );
    final database = SqliteDatabase.open('${directory.path}/test.db');
    final names = resources.readNames();
    final runner = _runner();
    try {
      runner.applyPatches(database, migrationNames: names);
      return action(database, runner, names);
    } finally {
      database.close();
      directory.deleteSync(recursive: true);
    }
  }

  static bool _tableExists(SqliteDatabase database, String table) =>
      database.query(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
        [table],
      ).isNotEmpty;

  static bool _columnExists(
    SqliteDatabase database,
    String table,
    String column,
  ) => database
      .query('PRAGMA table_info("$table")')
      .any(
        (row) => (row['name'] as String).toLowerCase() == column.toLowerCase(),
      );

  static int _count(SqliteDatabase database, String table, {String? where}) =>
      database
              .query(
                'SELECT COUNT(*) AS count FROM "$table"${where == null ? '' : ' WHERE $where'}',
              )
              .single['count']!
          as int;

  static String _status(SqliteDatabase database, String name) =>
      _migrationRecord(database, name)?['status'] as String? ?? '';

  static int _appliedAt(SqliteDatabase database, String name) =>
      _migrationRecord(database, name)?['applied_at'] as int? ?? 0;

  static String? _errorMessage(SqliteDatabase database, String name) =>
      _migrationRecord(database, name)?['error_message'] as String?;

  static Map<String, Object?>? _migrationRecord(
    SqliteDatabase database,
    String name,
  ) {
    final rows = database.query(
      'SELECT * FROM schema_migrations WHERE name = ?',
      [name],
    );
    return rows.isEmpty ? null : rows.single;
  }
}
