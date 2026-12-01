import 'database_backup_archive_format.dart';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'database_backup_archive_service.dart';
import 'sqlite_database.dart';
import 'sqlite_database_snapshot.dart';

class DatabaseBackupArchiveServiceCoverageContract {
  const DatabaseBackupArchiveServiceCoverageContract();

  Map<String, Object?> walBackupSnapshot() {
    final directory = Directory.systemTemp.createTempSync('uiptv-wal-backup-');
    final sourcePath = '${directory.path}/source.db';
    final archivePath = '${directory.path}/backup.zip';
    final extractedPath = '${directory.path}/extracted.db';
    final source = _createDatabase(sourcePath);
    final reader = SqliteDatabase.open(sourcePath);
    try {
      _insertAccount(source, 1, 'original');
      reader.executeScript('PRAGMA journal_mode=WAL');
      reader.executeScript('BEGIN');
      final olderReaderCount = _accountCount(reader);
      _insertAccount(source, 2, 'committed-in-wal');
      const service = DatabaseBackupArchiveService(epochSeconds: _fixedEpochSeconds);
      service.createBackupArchive(sourcePath, archivePath);
      service.extractBackupDatabase(archivePath, extractedPath);
      final extracted = SqliteDatabase.open(extractedPath);
      try {
        return {
          'olderReaderInitiallySeesAccountCount': olderReaderCount,
          'archivedAccountCountIncludesCommittedWalWrite': _accountCount(extracted),
        };
      } finally {
        extracted.close();
      }
    } finally {
      try {
        reader.executeScript('ROLLBACK');
      } on Object {
        // Keep cleanup safe if the backup closed the snapshot transaction.
      }
      reader.close();
      source.close();
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> restoreWithOpenWalReader() {
    final directory = Directory.systemTemp.createTempSync('uiptv-wal-restore-');
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final source = _createDatabase(sourcePath);
    _insertAccount(source, 1, 'restored');
    source.close();
    final live = _createDatabase(targetPath);
    try {
      live.executeScript('PRAGMA journal_mode=WAL');
      _insertAccount(live, 2, 'original');
      const DatabaseBackupArchiveService().restoreBackupArchive(sourcePath, targetPath);
      final visibleAfterRestore = _firstAccountName(live);
      live.execute('UPDATE Account SET accountName = ? WHERE id = 1', ['written-after-restore']);
      final reopened = SqliteDatabase.open(targetPath);
      try {
        return {
          'journalMode': live.journalMode,
          'openConnectionReadsRestoredAccount': visibleAfterRestore,
          'writeAfterRestoreVisible': _firstAccountName(reopened),
        };
      } finally {
        reopened.close();
      }
    } finally {
      live.close();
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> androidCompatibleArchiveFormat() {
    final directory = Directory.systemTemp.createTempSync('uiptv-archive-format-');
    final databasePath = '${directory.path}/source.db';
    final archivePath = '${directory.path}/uiptv-backup.zip';
    final database = _createDatabase(databasePath);
    _insertAccount(database, 1, 'source-account');
    database.close();
    try {
      const service = DatabaseBackupArchiveService(epochSeconds: _fixedEpochSeconds);
      final report = service.createBackupArchive(databasePath, archivePath);
      final encoded = File(archivePath).readAsBytesSync();
      final archive = ZipDecoder().decodeBytes(encoded, verify: true);
      final metadataEntry = archive.findFile(DatabaseBackupArchiveService.metadataEntry);
      final databaseEntry = archive.findFile(DatabaseBackupArchiveService.databaseEntry);
      final metadata = jsonDecode(utf8.decode(metadataEntry!.content)) as Map<String, dynamic>;
      return {
        'reportPathMatchesAbsoluteArchivePath': report.path == File(archivePath).absolute.path,
        'reportDatabaseBytesMatchFile': report.databaseBytes == File(databasePath).lengthSync(),
        'reportArchiveBytesMatchFile': report.archiveBytes == encoded.length,
        'metadataEntryPresent': metadataEntry.name == 'uiptv-backup.json',
        'databaseEntryPresent': databaseEntry != null,
        'formatVersionMatches': metadata['formatVersion'] == 1,
        'databaseName': metadata['databaseName'],
        'schemaVersionCodeMatches': metadata['schemaVersionCode'] == 224,
        'schemaVersionMatches': metadata['schemaVersion'] == '0224',
        'metadataDatabaseBytesMatchFile': metadata['databaseBytes'] == File(databasePath).lengthSync(),
        'createdAtEpochSeconds': metadata['createdAtEpochSeconds'],
      };
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> restoreArchiveReplacesTarget() {
    final directory = Directory.systemTemp.createTempSync('uiptv-archive-restore-');
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final archivePath = '${directory.path}/uiptv-backup.zip';
    final source = _createDatabase(sourcePath);
    _insertAccount(source, 1, 'source-account');
    source.close();
    final target = _createDatabase(targetPath);
    _insertAccount(target, 2, 'old-target-account');
    target.close();
    try {
      const service = DatabaseBackupArchiveService(epochSeconds: _fixedEpochSeconds);
      service.createBackupArchive(sourcePath, archivePath);
      final report = service.restoreBackupArchive(archivePath, targetPath);
      final restored = SqliteDatabase.open(targetPath);
      try {
        return {
          'reportPathMatchesAbsoluteArchivePath': report.path == File(archivePath).absolute.path,
          'reportDatabaseBytesMatchRestoredTarget': report.databaseBytes == File(targetPath).lengthSync(),
          'archiveBytesPositive': report.archiveBytes > 0,
          'restoredAccountCount': _accountCount(restored),
          'restoredAccountName': _firstAccountName(restored),
        };
      } finally {
        restored.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> restoreLegacyRawDatabase() {
    final directory = Directory.systemTemp.createTempSync('uiptv-legacy-restore-');
    final sourcePath = '${directory.path}/legacy.db';
    final targetPath = '${directory.path}/target.db';
    final source = _createDatabase(sourcePath);
    _insertAccount(source, 1, 'legacy-account');
    source.close();
    try {
      const DatabaseBackupArchiveService().restoreBackupArchive(sourcePath, targetPath);
      final restored = SqliteDatabase.open(targetPath);
      try {
        return {
          'restoredAccountCount': _accountCount(restored),
          'restoredAccountName': _firstAccountName(restored),
        };
      } finally {
        restored.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> failedRestorePreservesTarget() {
    final directory = Directory.systemTemp.createTempSync('uiptv-invalid-backup-');
    final targetPath = '${directory.path}/target.db';
    final invalidPath = '${directory.path}/invalid.zip';
    final target = _createDatabase(targetPath);
    _insertAccount(target, 7, 'keep-this-account');
    target.close();
    final invalidArchive = Archive()
      ..addFile(ArchiveFile.bytes('uiptv.db', utf8.encode('not a SQLite database')));
    File(invalidPath).writeAsBytesSync(ZipEncoder().encodeBytes(invalidArchive));
    try {
      var invalidArchiveThrows = false;
      try {
        const DatabaseBackupArchiveService().restoreBackupArchive(invalidPath, targetPath);
      } on FormatException {
        invalidArchiveThrows = true;
      }
      final preserved = SqliteDatabase.open(targetPath);
      try {
        return {
          'invalidArchiveThrows': invalidArchiveThrows,
          'existingAccountCount': _accountCount(preserved),
          'existingAccountName': _firstAccountName(preserved),
        };
      } finally {
        preserved.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> archiveExpansionLimitAndCleanup() {
    final directory = Directory.systemTemp.createTempSync('uiptv-archive-limit-');
    final archivePath = '${directory.path}/expanded.zip';
    final stagedPath = '${directory.path}/partial.db';
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('uiptv.db', List<int>.filled(16 * 1024, 0)));
    File(archivePath).writeAsBytesSync(ZipEncoder().encodeBytes(archive));
    try {
      var expansionLimitThrows = false;
      try {
        const DatabaseBackupArchiveService().extractDatabaseEntry(
          archivePath,
          stagedPath,
          maxExpandedBytes: 512,
        );
      } on FormatException {
        expansionLimitThrows = true;
      }
      return {
        'expansionLimitThrows': expansionLimitThrows,
        'partialDatabaseExistsAfterFailure': File(stagedPath).existsSync(),
      };
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> extractArchiveDatabase() {
    final directory = Directory.systemTemp.createTempSync('uiptv-archive-extract-');
    final sourcePath = '${directory.path}/source.db';
    final archivePath = '${directory.path}/uiptv-backup.zip';
    final targetPath = '${directory.path}/extracted.db';
    final source = _createDatabase(sourcePath);
    _insertAccount(source, 1, 'archive-account');
    source.close();
    try {
      const service = DatabaseBackupArchiveService(epochSeconds: _fixedEpochSeconds);
      service.createBackupArchive(sourcePath, archivePath);
      final report = service.extractBackupDatabase(archivePath, targetPath);
      final extracted = SqliteDatabase.open(targetPath);
      try {
        return {
          'reportPathMatchesAbsoluteArchivePath': report.path == File(archivePath).absolute.path,
          'reportDatabaseBytesMatchExtractedFile': report.databaseBytes == File(targetPath).lengthSync(),
          'extractedAccountName': _firstAccountName(extracted),
        };
      } finally {
        extracted.close();
      }
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> sharedAndroidArchiveConstants() => {
    'mimeType': DatabaseBackupArchiveFormat.mimeType,
    'metadataEntry': DatabaseBackupArchiveFormat.metadataEntry,
    'databaseEntry': DatabaseBackupArchiveFormat.databaseEntry,
    'defaultFileName': DatabaseBackupArchiveFormat.defaultFileName(1770000000),
    'label512Bytes': DatabaseBackupArchiveFormat.sizeLabel(512),
    'label2Kilobytes': DatabaseBackupArchiveFormat.sizeLabel(2 * 1024),
    'label3Megabytes': DatabaseBackupArchiveFormat.sizeLabel(3 * 1024 * 1024),
  };
}

int _fixedEpochSeconds() => 1770000000;

SqliteDatabase _createDatabase(String path) {
  final database = SqliteDatabase.open(path);
  database.executeScript(
    'CREATE TABLE Account(id INTEGER PRIMARY KEY, accountName TEXT NOT NULL)',
  );
  return database;
}

void _insertAccount(SqliteDatabase database, int id, String accountName) =>
    database.execute(
      'INSERT INTO Account(id, accountName) VALUES (?, ?)',
      [id, accountName],
    );

int _accountCount(SqliteDatabase database) =>
    (database.query('SELECT COUNT(*) AS count FROM Account').single['count'] as num)
        .toInt();

String _firstAccountName(SqliteDatabase database) =>
    database.query('SELECT accountName FROM Account ORDER BY id LIMIT 1')
        .single['accountName'] as String;
