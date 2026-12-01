import 'dart:io';

import 'database_backup_archive_service.dart';
import 'secure_temp_file_support.dart';
import 'sqlite_database.dart';

/// Creates raw or ZIP snapshot transfers for remote database synchronization.
class SqliteRemoteSyncSnapshotService {
  SqliteRemoteSyncSnapshotService({
    DatabaseBackupArchiveService archiveService =
        const DatabaseBackupArchiveService(),
    SecureTempFileSupport? secureFiles,
  }) : _archiveService = archiveService,
       _secureFiles = secureFiles ?? SecureTempFileSupport();

  final DatabaseBackupArchiveService _archiveService;
  final SecureTempFileSupport _secureFiles;

  File createSnapshot(String databasePath, {required bool archiveTransfer}) {
    final snapshot = _secureFiles.createTempFile('uiptv-remote-sync-', '.db');
    try {
      final source = SqliteDatabase.open(databasePath);
      final target = SqliteDatabase.open(snapshot.path);
      try {
        source.backupTo(target);
        if (target.integrityCheck() != 'ok') {
          throw const SqliteDatabaseException(
            'Remote sync snapshot failed integrity check',
            1,
          );
        }
      } finally {
        target.close();
        source.close();
      }
      if (!archiveTransfer) return snapshot;

      final archive = _secureFiles.createTempFile('uiptv-remote-sync-', '.zip');
      try {
        _archiveService.createBackupArchive(snapshot.path, archive.path);
        return archive;
      } on Object {
        archive.deleteSync();
        rethrow;
      } finally {
        if (snapshot.existsSync()) snapshot.deleteSync();
      }
    } on Object {
      if (snapshot.existsSync()) snapshot.deleteSync();
      rethrow;
    }
  }

  File extractSnapshot(File transfer, {required bool archiveTransfer}) {
    final snapshot = _secureFiles.createTempFile('uiptv-remote-sync-', '.db');
    try {
      if (archiveTransfer) {
        _archiveService.extractDatabaseEntry(transfer.path, snapshot.path);
      } else {
        final source = SqliteDatabase.open(transfer.path);
        final target = SqliteDatabase.open(snapshot.path);
        try {
          if (source.integrityCheck() != 'ok') {
            throw const SqliteDatabaseException(
              'Remote sync snapshot failed integrity check',
              1,
            );
          }
          source.backupTo(target);
        } finally {
          target.close();
          source.close();
        }
      }
      return snapshot;
    } on Object {
      if (snapshot.existsSync()) snapshot.deleteSync();
      rethrow;
    }
  }
}
