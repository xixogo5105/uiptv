class DatabaseBackupArchiveFormat {
  const DatabaseBackupArchiveFormat._();

  static const mimeType = 'application/zip';
  static const metadataEntry = 'uiptv-backup.json';
  static const databaseEntry = 'uiptv.db';
  static const formatVersion = 1;

  static String defaultFileName(int epochSeconds) =>
      'uiptv-backup-$epochSeconds.zip';

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${bytes ~/ 1024} KB';
    return '${bytes ~/ (1024 * 1024)} MB';
  }
}
