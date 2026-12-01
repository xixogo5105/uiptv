import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'database_backup_archive_format.dart';
import 'sqlite_database.dart';
import 'sqlite_database_snapshot.dart';

class DatabaseBackupArchiveReport {
  const DatabaseBackupArchiveReport({
    required this.path,
    required this.databaseBytes,
    required this.archiveBytes,
  });

  final String path;
  final int databaseBytes;
  final int archiveBytes;
}

/// Creates and validates Android-compatible UIPTV database backup archives.
class DatabaseBackupArchiveService {
  const DatabaseBackupArchiveService({
    this.currentSchemaVersion = '0224',
    this.epochSeconds,
  });

  static const String mimeType = DatabaseBackupArchiveFormat.mimeType;
  static const String metadataEntry = DatabaseBackupArchiveFormat.metadataEntry;
  static const String databaseEntry = DatabaseBackupArchiveFormat.databaseEntry;
  static const int formatVersion = DatabaseBackupArchiveFormat.formatVersion;
  static const int maxArchiveExpandedBytes = 1024 * 1024 * 1024;
  static const int _maxArchiveEntries = 128;

  final String currentSchemaVersion;
  final int Function()? epochSeconds;

  static String defaultFileName(int epochSeconds) =>
      DatabaseBackupArchiveFormat.defaultFileName(epochSeconds);

  static String sizeLabel(int bytes) =>
      DatabaseBackupArchiveFormat.sizeLabel(bytes);

  DatabaseBackupArchiveReport createBackupArchive(
    String sourceDatabasePath,
    String archivePath,
  ) {
    final sourceFile = File(sourceDatabasePath);
    if (FileSystemEntity.typeSync(sourceFile.path, followLinks: true) !=
        FileSystemEntityType.file) {
      throw FileSystemException('Database file does not exist.', sourceDatabasePath);
    }
    final archiveFile = File(archivePath).absolute;
    archiveFile.parent.createSync(recursive: true);
    final tempDirectory =
        Directory.systemTemp.createTempSync('uiptv-backup-snapshot-');
    final snapshotPath = '${tempDirectory.path}/uiptv.db';
    try {
      final source = SqliteDatabase.open(sourceDatabasePath);
      final snapshot = SqliteDatabase.open(snapshotPath);
      try {
        source.backupTo(snapshot);
        if (snapshot.integrityCheck() != 'ok') {
          throw const SqliteDatabaseException(
            'Database snapshot failed integrity check',
            1,
          );
        }
      } finally {
        snapshot.close();
        source.close();
      }
      final databaseBytes = File(snapshotPath).readAsBytesSync();
      final versionCode = int.parse(currentSchemaVersion);
      final createdAt = epochSeconds?.call() ??
          DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final metadata = jsonEncode({
        'formatVersion': formatVersion,
        'databaseName': databaseEntry,
        'schemaVersionCode': versionCode,
        'schemaVersion': currentSchemaVersion,
        'databaseBytes': databaseBytes.length,
        'createdAtEpochSeconds': createdAt,
      });
      final archive = Archive()
        ..addFile(ArchiveFile.string(metadataEntry, metadata))
        ..addFile(ArchiveFile.bytes(databaseEntry, databaseBytes));
      final bytes = ZipEncoder().encodeBytes(archive);
      archiveFile.writeAsBytesSync(bytes, flush: true);
      return DatabaseBackupArchiveReport(
        path: archiveFile.path,
        databaseBytes: databaseBytes.length,
        archiveBytes: bytes.length,
      );
    } finally {
      tempDirectory.deleteSync(recursive: true);
    }
  }

  DatabaseBackupArchiveReport restoreBackupArchive(
    String backupPath,
    String targetDatabasePath,
  ) {
    final backup = File(backupPath);
    if (!backup.existsSync()) {
      throw FileSystemException('Backup file does not exist.', backupPath);
    }
    final tempDirectory =
        Directory.systemTemp.createTempSync('uiptv-db-restore-');
    final stagedPath = '${tempDirectory.path}/$databaseEntry';
    final target = File(targetDatabasePath).absolute;
    target.parent.createSync(recursive: true);
    try {
      extractDatabaseEntry(backupPath, stagedPath);
      SqliteDatabaseSnapshot.restore(stagedPath, target.path);
      final bytes = target.lengthSync();
      return DatabaseBackupArchiveReport(
        path: backup.absolute.path,
        databaseBytes: bytes,
        archiveBytes: backup.lengthSync(),
      );
    } finally {
      tempDirectory.deleteSync(recursive: true);
    }
  }

  DatabaseBackupArchiveReport extractBackupDatabase(
    String backupPath,
    String targetDatabasePath,
  ) {
    final backup = File(backupPath);
    if (!backup.existsSync()) {
      throw FileSystemException('Backup file does not exist.', backupPath);
    }
    final target = File(targetDatabasePath).absolute;
    target.parent.createSync(recursive: true);
    final tempDirectory =
        Directory.systemTemp.createTempSync('uiptv-db-extract-');
    final stagedPath = '${tempDirectory.path}/$databaseEntry';
    try {
      extractDatabaseEntry(backupPath, stagedPath);
      SqliteDatabaseSnapshot.restore(stagedPath, target.path);
      return DatabaseBackupArchiveReport(
        path: backup.absolute.path,
        databaseBytes: target.lengthSync(),
        archiveBytes: backup.lengthSync(),
      );
    } finally {
      tempDirectory.deleteSync(recursive: true);
    }
  }

  void extractDatabaseEntry(
    String sourcePath,
    String stagedDatabasePath, {
    int maxExpandedBytes = maxArchiveExpandedBytes,
  }) {
    final source = File(sourcePath);
    final staged = File(stagedDatabasePath).absolute;
    staged.parent.createSync(recursive: true);
    try {
      final sourceHeader = _readHeader(source);
      if (_isZipArchive(sourceHeader)) {
        _extractZippedDatabase(source.path, staged, maxExpandedBytes);
      } else {
        _copyRawDatabase(source, staged, maxExpandedBytes);
      }
      if (!_isSqliteDatabase(_readHeader(staged))) {
        throw const FormatException('Backup database is not a SQLite database.');
      }
    } catch (_) {
      if (staged.existsSync()) staged.deleteSync();
      rethrow;
    }
  }

  void _extractZippedDatabase(
    String sourcePath,
    File staged,
    int maxExpandedBytes,
  ) {
    final input = InputFileStream(sourcePath);
    try {
      final directory = ZipDirectory()..read(input, verify: true);
      final headers = directory.fileHeaders;
      if (headers.isEmpty) {
        throw const FormatException('Backup archive is invalid.');
      }
      if (headers.length > _maxArchiveEntries) {
        throw const FormatException('Backup archive contains too many entries.');
      }
      var expandedBytes = 0;
      var databaseEntryCount = 0;
      ZipFileHeader? databaseHeader;
      for (final header in headers) {
        expandedBytes += header.uncompressedSize;
        if (expandedBytes > maxExpandedBytes) {
          throw const FormatException(
            'Backup archive expands beyond the supported size limit.',
          );
        }
        if (!header.filename.endsWith('/') && header.filename == databaseEntry) {
          databaseEntryCount++;
          databaseHeader = header;
        }
      }
      if (databaseEntryCount > 1) {
        throw const FormatException('Backup archive contains duplicate database entries.');
      }
      if (databaseHeader == null) {
        throw FormatException('Backup does not contain $databaseEntry.');
      }
      final zipFile = databaseHeader.file;
      if (zipFile == null) {
        throw const FormatException('Backup database entry is unreadable.');
      }
      zipFile.verify = true;
      zipFile.throwOnError = true;
      final output = OutputFileStream(staged.path);
      try {
        zipFile.decompress(output);
        output.flush();
      } finally {
        output.closeSync();
      }
      if (staged.lengthSync() == 0) {
        throw const FormatException('Backup database is empty.');
      }
    } finally {
      input.closeSync();
    }
  }

  void _copyRawDatabase(File source, File staged, int maxExpandedBytes) {
    final input = source.openSync(mode: FileMode.read);
    final output = staged.openSync(mode: FileMode.write);
    var copiedBytes = 0;
    final buffer = List<int>.filled(64 * 1024, 0);
    try {
      while (true) {
        final count = input.readIntoSync(buffer);
        if (count == 0) break;
        copiedBytes += count;
        if (copiedBytes > maxExpandedBytes) {
          throw const FormatException(
            'Backup archive expands beyond the supported size limit.',
          );
        }
        output.writeFromSync(buffer, 0, count);
      }
    } finally {
      input.closeSync();
      output.closeSync();
    }
    if (copiedBytes == 0) {
      throw const FormatException('Backup database is empty.');
    }
  }

  List<int> _readHeader(File file) {
    if (FileSystemEntity.typeSync(file.path, followLinks: true) !=
        FileSystemEntityType.file) {
      return const [];
    }
    final input = file.openSync(mode: FileMode.read);
    try {
      return input.readSync(16);
    } finally {
      input.closeSync();
    }
  }

  bool _isSqliteDatabase(List<int> bytes) {
    const header = 'SQLite format 3';
    if (bytes.length < 16) return false;
    for (var index = 0; index < header.length; index++) {
      if (bytes[index] != header.codeUnitAt(index)) return false;
    }
    return true;
  }

  bool _isZipArchive(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4b &&
      const {0x03, 0x05, 0x07}.contains(bytes[2]) &&
      const {0x04, 0x06, 0x08}.contains(bytes[3]);
}
