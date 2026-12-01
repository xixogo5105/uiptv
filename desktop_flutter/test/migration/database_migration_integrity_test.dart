import 'dart:io';

import 'package:desktop_flutter/backend/database_migration_integrity_contract.dart';
import 'package:test/test.dart';

Future<List<String>> migrationNames() async {
  final text = await File('assets/db/migrations/migrations.txt').readAsString();
  return text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
}

void main() {
  final migrations = DatabaseMigrationIntegrityContract();

  group('DatabasePatchesUtilsTest', () {
    test('initializesSchemaMigrationsFromFiles', () async {
      final names = await migrationNames();
      final result = migrations.initializeFromMigrationNames(names);
      expect(result.tableExists, isTrue);
      expect(result.total, names.length);
      expect(result.total, result.success + result.failed);
    });

    test('rerunsMissingMigrationsAndRepairsDroppedSchemaPieces', () {
      final result = migrations.rerunMissingMigrations();
      expect(result.configurationColumnRestored, isTrue);
      expect(result.accountColumnRestored, isTrue);
      expect(result.bookmarkOrderCreated, isTrue);
      expect(result.configurationMigrationStatus, 'success');
      expect(result.accountMigrationStatus, 'success');
      expect(result.bookmarkOrderMigrationStatus, 'success');
    });

    test('keepsGoingWhenOneMigrationFailsAndRunsLaterOnes', () {
      final result = migrations.continueAfterFailedMigration();
      expect(result.failedMigrationStatus, 'failed');
      expect(result.laterMigrationStatus, 'success');
    });

    test('initRetriesWhenDatabaseIsTemporarilyLocked', () {
      expect(
        migrations.initRecoversFromTemporaryLock(),
        isTrue,
        reason: 'init() should recover after temporary lock release',
      );
    });

    test('seedsBookmarkOrderForLegacyUsersWhoHaveBookmarksButNoOrderRows', () {
      final result = migrations.seedLegacyBookmarkOrder();
      expect(result.tableExists, isTrue);
      expect(result.rowCount, 2);
      expect(result.legacyRows['101:news-cat'], 1);
      expect(result.legacyRows['102:sports-cat'], 1);
      expect(result.createStatus, 'success');
      expect(result.seedStatus, 'success');
    });

    test(
      'failedMigrationIsRetriedOnNextRunAndErrorMessageIsClearedAfterSuccess',
      () {
        final result = migrations.retryFailedMigrationAfterRepair();
        expect(result.firstStatus, 'failed');
        expect(result.firstErrorExists, isTrue);
        expect(result.secondStatus, 'success');
        expect(result.secondError, isNull);
      },
    );

    test(
      'successfulMigrationWithChecksumDriftIsReappliedAndRecordIsRepaired',
      () {
        final result = migrations.repairSuccessfulMigrationChecksumDrift();
        expect(result.columnRestored, isTrue);
        expect(result.status, 'success');
        expect(result.checksum, isNot('tampered-checksum'));
        expect(result.appliedAt, greaterThan(1));
        expect(result.errorMessage, isNull);
      },
    );

    test('reapplyingPatchesOnHealthyDatabaseIsIdempotent', () {
      final result = migrations.reapplyHealthyMigrations();
      expect(result.beforeAppliedAt, result.afterAppliedAt);
      expect(result.beforeSuccessCount, result.afterSuccessCount);
    });
  });

  group('DatabasePatchesUtilsEdgeCaseTest', () {
    test('directiveParsingAndSqlExecutionCoverage', () {
      final result = migrations.exerciseDirectiveAndSqlStatements();
      expect(result.directive, '--@add_column TestTable name TEXT');
      expect(result.noDirective, isNull);
      expect(result.addedColumn, isTrue);
      expect(result.duplicateAddAccepted, isTrue);
      expect(result.dropExecuted, isTrue);
      expect(result.invalidSyntaxRejected, isTrue);
      expect(result.unsupportedDirectiveRejected, isTrue);
      expect(result.firstStatementCount, 1);
      expect(result.batchStatementCount, 2);
      expect(result.missingColumnAbsent, isTrue);
    });

    test('resourceHandlingChecksumAndSafeErrorCoverage', () async {
      final names = await migrationNames();
      final result = migrations.inspectResourcesAndChecksum(names);
      expect(result.migrationListAvailable, isTrue);
      expect(result.contextResourceAvailable, isTrue);
      expect(result.localFileAvailable, isTrue);
      expect(result.directoryRejected, isTrue);
      expect(result.nullResourceAbsent, isTrue);
      expect(result.missingResourceRejected, isTrue);
      expect(result.migrationListContainsBaseline, isTrue);
      expect(result.checksumHexLength, 64);
      expect(result.checksumStable, isTrue);
      expect(result.safeNullError, '');
      expect(result.safeNullMessage, 'RuntimeException');
      expect(result.safeBlankMessage, 'RuntimeException');
      expect(result.truncatedErrorLength, 1000);
      expect(result.safeMessage, 'ok');
      expect(result.mockMigrationNames, ['0000_baseline.sql']);
      // Java's Security provider removal is JVM-specific. Deterministic SHA-256
      // output and its 64-character hex form are the portable replacement.
    });
  });
}
