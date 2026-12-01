import 'generated_database_schema.dart';

class LegacyEpgMigrationDatabase {
  LegacyEpgMigrationDatabase({
    required this.tableNames,
    required this.accountEpgSources,
    required this.configuration,
    required Set<String> declaredTableNames,
    this.secureDelete = 0,
    Set<String>? appliedMigrations,
  }) : declaredTableNames = Set<String>.of(declaredTableNames),
       appliedMigrations = Set<String>.of(appliedMigrations ?? const {});

  final Set<String> tableNames;
  final Map<String, String> accountEpgSources;
  final Map<String, String> configuration;
  final Set<String> declaredTableNames;
  final Set<String> appliedMigrations;
  int secureDelete;
}

class CurrentDatabaseSchema {
  const CurrentDatabaseSchema();

  Set<String> get tableNames => generatedDatabaseTableColumns.keys.toSet();
}

class DatabaseMigrationRunner {
  const DatabaseMigrationRunner();

  static const String _removeEpgMigration = '0222_remove_epg_caches.sql';
  static const Set<String> _retiredEpgTables = {
    'epg_change_history',
    'epg_change_state',
    'epg_programme',
    'epg_alias',
    'epg_channel_mapping',
    'epg_channel_icon',
    'epg_shared_source',
    'epg_source',
    'epg_name_exclusion',
    'source_blacklist',
  };

  void applyPatches(LegacyEpgMigrationDatabase database) {
    if (database.appliedMigrations.contains(_removeEpgMigration)) return;
    database.tableNames.removeAll(_retiredEpgTables);
    database.declaredTableNames.removeAll(_retiredEpgTables);
    database.configuration['epgPlaybackOnly'] = '1';
    for (final key in [
      'globalEpgSource',
      'epgMappingsJson',
      'epgRefreshIntervalHours',
      'epgSchedulerIntervalMinutes',
      'globalEpgRefreshIntervalHours',
    ]) {
      if (database.configuration.containsKey(key) ||
          key == 'globalEpgSource' ||
          key == 'epgMappingsJson') {
        database.configuration[key] = '';
      }
    }
    database.appliedMigrations.add(_removeEpgMigration);
  }
}
