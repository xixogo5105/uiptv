import 'dart:io';

import 'config_file_reader.dart';
import 'sqlite_database.dart';
import 'sqlite_migration_runner.dart';

typedef MigrationAssetReader = Future<String> Function(String assetName);

/// Opens the durable desktop database after applying the bundled Java schema
/// migrations in their declared order.
class DesktopBackendDatabase {
  DesktopBackendDatabase._(this.file, this.connection, this._migrationRunner);

  static const migrationAssetDirectory = 'assets/db/migrations';
  static const databaseFilename = 'uiptv.db';

  final File file;
  final SqliteDatabase connection;
  final SqliteMigrationRunner _migrationRunner;

  static Future<DesktopBackendDatabase> open({
    required MigrationAssetReader readAsset,
    File? databaseFile,
    File? configFile,
    String? homeDirectory,
  }) async {
    final names = SqliteMigrationResources.parseMigrationNames(
      await readAsset('$migrationAssetDirectory/migrations.txt'),
    );
    final resources = <String, String>{'migrations.txt': names.join('\n')};
    for (final name in names) {
      resources[name] = await readAsset('$migrationAssetDirectory/$name');
    }

    final file =
        databaseFile ??
        await _configuredDatabaseFile(
          configFile: configFile,
          homeDirectory: homeDirectory,
        );
    file.parent.createSync(recursive: true);
    if (!file.existsSync()) file.createSync();
    _restrictFile(file.path, '600');
    final configuredRunner = SqliteMigrationRunner(
      resources: SqliteMigrationResources.fromContents(resources),
    );
    configuredRunner.initialize(file.path);
    final connection = SqliteDatabase.open(file.path);
    try {
      return DesktopBackendDatabase._(file, connection, configuredRunner);
    } on Object {
      connection.close();
      rethrow;
    }
  }

  static String defaultDatabasePath({
    Map<String, String>? environment,
    String? homeDirectory,
  }) {
    final env = environment ?? Platform.environment;
    final home =
        homeDirectory ??
        env['HOME'] ??
        env['USERPROFILE'] ??
        Directory.current.path;
    return '${_applicationDataDirectory(home)}${Platform.pathSeparator}$databaseFilename';
  }

  static Future<File> _configuredDatabaseFile({
    required File? configFile,
    required String? homeDirectory,
  }) async {
    final home =
        homeDirectory ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final config =
        configFile ??
        File(
          '${_applicationDataDirectory(home)}${Platform.pathSeparator}uiptv.ini',
        );
    final configuredPath = await ConfigFileReader(config).readDbPath();
    final path = configuredPath?.trim();
    return File(
      path == null || path.isEmpty
          ? defaultDatabasePath(homeDirectory: home)
          : path,
    );
  }

  static String _applicationDataDirectory(String home) {
    final separator = Platform.pathSeparator;
    if (Platform.isLinux) {
      return '$home${separator}.config${separator}uiptv';
    }
    return '$home${separator}uiptv';
  }

  void close() => connection.close();

  /// Applies any bundled migrations to a restored file and reconnects the
  /// shared SQLite handle used by already composed application services.
  void reopenAfterRestore() {
    _migrationRunner.initialize(file.path);
    connection.reopen(file.path);
  }

  static void _restrictFile(String path, String mode) {
    if (Platform.isWindows) return;
    final result = Process.runSync('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to restrict desktop database access: ${result.stderr}',
        path,
      );
    }
  }
}
