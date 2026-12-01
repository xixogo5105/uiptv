import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'database_backup_archive_service.dart';
import 'desktop_backend_database.dart';

/// Local API export and restore endpoint for the active desktop database.
class DesktopBackupShelfHandler {
  DesktopBackupShelfHandler({
    required this.database,
    DatabaseBackupArchiveService? archiveService,
  }) : archiveService = archiveService ?? const DatabaseBackupArchiveService();

  static const int _maximumArchiveBytes = 256 * 1024 * 1024;
  final DesktopBackendDatabase database;
  final DatabaseBackupArchiveService archiveService;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/backups/current') {
      return _error(HttpStatus.notFound, 'Not found');
    }
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _export();
      case 'POST':
        return _restore(request);
      default:
        return Response(
          HttpStatus.methodNotAllowed,
          body: jsonEncode({'error': 'Method not allowed'}),
          headers: const {'Allow': 'GET, POST', ..._noStore},
        );
    }
  }

  Future<Response> _export() async {
    final directory = Directory.systemTemp.createTempSync('uiptv-api-backup-');
    final archive = File('${directory.path}/backup.zip');
    try {
      archiveService.createBackupArchive(database.file.path, archive.path);
      final bytes = archive.lengthSync();
      if (bytes > _maximumArchiveBytes) {
        return _error(413, 'Backup archive exceeds the download limit');
      }
      final filename = DatabaseBackupArchiveService.defaultFileName(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
      return Response.ok(
        _streamAndDelete(archive, directory),
        headers: {
          ..._noStore,
          'Content-Type': DatabaseBackupArchiveService.mimeType,
          'Content-Length': '$bytes',
          'Content-Disposition': 'attachment; filename="$filename"',
        },
      );
    } on Object {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      return _error(
        HttpStatus.internalServerError,
        'Unable to create database backup',
      );
    }
  }

  Future<Response> _restore(Request request) async {
    final contentType = request.headers['content-type']?.toLowerCase() ?? '';
    if (!contentType.startsWith('application/zip') &&
        !contentType.startsWith('application/octet-stream')) {
      return _error(
        HttpStatus.unsupportedMediaType,
        'A ZIP backup is required',
      );
    }
    final directory = Directory.systemTemp.createTempSync('uiptv-api-restore-');
    final archive = File('${directory.path}/restore.zip');
    archive.createSync();
    if (!Platform.isWindows) {
      final permission = Process.runSync('chmod', ['600', archive.path]);
      if (permission.exitCode != 0) {
        directory.deleteSync(recursive: true);
        return _error(
          HttpStatus.internalServerError,
          'Unable to secure temporary backup file',
        );
      }
    }
    var archiveBytes = 0;
    final output = archive.openWrite();
    try {
      await for (final chunk in request.read()) {
        archiveBytes += chunk.length;
        if (archiveBytes > _maximumArchiveBytes) {
          await output.close();
          directory.deleteSync(recursive: true);
          return _error(413, 'Backup archive exceeds the upload limit');
        }
        output.add(chunk);
      }
      await output.close();
      final header = archive.openSync(mode: FileMode.read);
      final signature = List<int>.filled(4, 0);
      final signatureLength = header.readIntoSync(signature);
      header.closeSync();
      if (signatureLength < 4 || signature[0] != 0x50 || signature[1] != 0x4b) {
        return _error(
          HttpStatus.unsupportedMediaType,
          'A ZIP backup archive is required',
        );
      }

      database.connection.close();
      try {
        final report = archiveService.restoreBackupArchive(
          archive.path,
          database.file.path,
        );
        database.reopenAfterRestore();
        return Response.ok(
          jsonEncode({
            'databaseBytes': report.databaseBytes,
            'archiveBytes': report.archiveBytes,
          }),
          headers: _noStore,
        );
      } on Object {
        try {
          database.reopenAfterRestore();
        } on Object {
          database.connection.reopen(database.file.path);
        }
        return _error(
          HttpStatus.unprocessableEntity,
          'Unable to restore the selected database backup',
        );
      }
    } on Object {
      await output.close();
      return _error(
        HttpStatus.unprocessableEntity,
        'Unable to restore the selected database backup',
      );
    } finally {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    }
  }

  Stream<List<int>> _streamAndDelete(File archive, Directory directory) async* {
    try {
      yield* archive.openRead();
    } finally {
      if (directory.existsSync()) await directory.delete(recursive: true);
    }
  }

  Response _error(int status, String message) =>
      Response(status, body: jsonEncode({'error': message}), headers: _noStore);

  static const _noStore = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  };
}
