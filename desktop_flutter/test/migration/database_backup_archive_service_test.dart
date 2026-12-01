import 'package:desktop_flutter/backend/database_backup_archive_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const backup = DatabaseBackupArchiveServiceCoverageContract();

  group('DatabaseBackupArchiveServiceTest', () {
    test('backupIncludesCommittedWalChangesWhileAnOlderReaderIsActive', () {
      expect(backup.walBackupSnapshot(), {
        "olderReaderInitiallySeesAccountCount": 1,
        "archivedAccountCountIncludesCommittedWalWrite": 2
});
    });

    test('restoreKeepsAnOpenWalConnectionUsable', () {
      expect(backup.restoreWithOpenWalReader(), {
        "journalMode": "wal",
        "openConnectionReadsRestoredAccount": "restored",
        "writeAfterRestoreVisible": "written-after-restore"
});
    });

    test('createsAndroidCompatibleBackupArchive', () {
      expect(backup.androidCompatibleArchiveFormat(), {
        "reportPathMatchesAbsoluteArchivePath": true,
        "reportDatabaseBytesMatchFile": true,
        "reportArchiveBytesMatchFile": true,
        "metadataEntryPresent": true,
        "databaseEntryPresent": true,
        "formatVersionMatches": true,
        "databaseName": "uiptv.db",
        "schemaVersionCodeMatches": true,
        "schemaVersionMatches": true,
        "metadataDatabaseBytesMatchFile": true,
        "createdAtEpochSeconds": 1770000000
});
    });

    test('restoresAndroidCompatibleBackupArchiveByReplacingTargetDatabase', () {
      expect(backup.restoreArchiveReplacesTarget(), {
        "reportPathMatchesAbsoluteArchivePath": true,
        "reportDatabaseBytesMatchRestoredTarget": true,
        "archiveBytesPositive": true,
        "restoredAccountCount": 1,
        "restoredAccountName": "source-account"
});
    });

    test('restoresLegacyRawDatabaseFile', () {
      expect(backup.restoreLegacyRawDatabase(), {
        "restoredAccountCount": 1,
        "restoredAccountName": "legacy-account"
});
    });

    test('failedRestoreValidationLeavesExistingDatabaseUntouched', () {
      expect(backup.failedRestorePreservesTarget(), {
        "invalidArchiveThrows": true,
        "existingAccountCount": 1,
        "existingAccountName": "keep-this-account"
});
    });

    test('archiveExpansionLimitStopsAndDeletesPartialDatabase', () {
      expect(backup.archiveExpansionLimitAndCleanup(), {
        "expansionLimitThrows": true,
        "partialDatabaseExistsAfterFailure": false
});
    });

    test('extractsArchiveDatabaseForRemoteSyncMerge', () {
      expect(backup.extractArchiveDatabase(), {
        "reportPathMatchesAbsoluteArchivePath": true,
        "reportDatabaseBytesMatchExtractedFile": true,
        "extractedAccountName": "archive-account"
});
    });

    test('sharedConstantsMatchAndroidArchiveContract', () {
      expect(backup.sharedAndroidArchiveConstants(), {
        "mimeType": "application/zip",
        "metadataEntry": "uiptv-backup.json",
        "databaseEntry": "uiptv.db",
        "defaultFileName": "uiptv-backup-1770000000.zip",
        "label512Bytes": "512 B",
        "label2Kilobytes": "2 KB",
        "label3Megabytes": "3 MB"
});
    });

  });
}
