import 'desktop_api_settings_store.dart';
import 'sqlite_database.dart';

/// Persists the Desktop API settings contract in Java's Configuration table.
class SqliteDesktopApiSettingsStore {
  SqliteDesktopApiSettingsStore({required SqliteDatabase database})
    : _database = database,
      _settings = DesktopApiSettingsStore(initialValues: _readValues(database));

  static const _booleanFields = <String>{
    'embeddedPlayer',
    'wideView',
    'autoRunServerOnStartup',
    'httpsServerEnabled',
    'enableThumbnails',
    'resolveChainAndDeepRedirects',
    'webPlaybackProxyEnabled',
    'showBookmarkAndAccountCounts',
    'epgEnabled',
    'lightweightModeEnabled',
  };

  static const _stringFields = <String>{
    'playerPath1',
    'playerPath2',
    'playerPath3',
    'defaultPlayerPath',
    'serverPort',
    'httpsServerPort',
    'cacheExpiryDays',
    'uiZoomPercent',
    'languageLocale',
    'themeMode',
    'tmdbReadAccessToken',
  };

  final SqliteDatabase _database;
  final DesktopApiSettingsStore _settings;

  Map<String, Object?> read({bool restartRequired = false}) =>
      _settings.read(restartRequired: restartRequired);

  int save(Map<String, Object?> request) {
    final status = _settings.save(request);
    if (status != 200 || request.isEmpty) return status;

    final columns = request.keys.toList(growable: false);
    final values = [
      for (final column in columns)
        _booleanFields.contains(column)
            ? ((request[column] as bool) ? '1' : '0')
            : (request[column] as String).trim(),
    ];
    final existing = _database.query(
      'SELECT id FROM Configuration ORDER BY id LIMIT 1',
    );
    if (existing.isEmpty) {
      _database.execute(
        'INSERT INTO Configuration (id, ${columns.join(', ')}) '
        'VALUES (1, ${List.filled(columns.length, '?').join(', ')})',
        values,
      );
    } else {
      final id = existing.single['id'];
      _database.execute(
        'UPDATE Configuration SET '
        '${columns.map((column) => '$column = ?').join(', ')} WHERE id = ?',
        [...values, id],
      );
    }
    return 200;
  }

  static Map<String, Object?> _readValues(SqliteDatabase database) {
    final rows = database.query(
      'SELECT * FROM Configuration ORDER BY id LIMIT 1',
    );
    if (rows.isEmpty) return const {};
    final row = rows.single;
    final values = <String, Object?>{};
    for (final field in _stringFields) {
      final value = row[field];
      if (value != null) values[field] = '$value';
    }
    for (final field in _booleanFields) {
      final value = row[field];
      if (value != null) values[field] = _asBool(value);
    }
    return values;
  }

  static bool _asBool(Object value) =>
      value == true ||
      const {'1', 'true', 'yes', 'on'}.contains('$value'.trim().toLowerCase());
}
