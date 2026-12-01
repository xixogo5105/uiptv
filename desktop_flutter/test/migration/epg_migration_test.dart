import 'package:desktop_flutter/backend/database_migration_contract.dart';
import 'package:test/test.dart';

void main() {
  test(
    'EpgMigrationTest upgradeDropsEveryEpgTableAndKeepsAccountsAndEnableFlag',
    () {
      final legacyTables = <String>{
        'Account',
        'Configuration',
        'schema_migrations',
        'epg_source',
        'epg_programme',
        'epg_alias',
        'epg_channel_mapping',
        'epg_channel_icon',
        'epg_name_exclusion',
        'epg_shared_source',
        'epg_change_state',
        'epg_change_history',
        'source_blacklist',
      };
      final database = LegacyEpgMigrationDatabase(
        tableNames: legacyTables,
        accountEpgSources: {'Keep me': 'account-only.xml'},
        configuration: {
          'epgEnabled': '1',
          'globalEpgSource': 'obsolete',
          'epgMappingsJson': 'obsolete',
        },
        declaredTableNames: const {
          'Account',
          'Configuration',
          'schema_migrations',
        },
        appliedMigrations: {'0222_remove_epg_caches.sql'},
        secureDelete: 1,
      );
      database.appliedMigrations.remove('0222_remove_epg_caches.sql');
      const runner = DatabaseMigrationRunner();

      runner.applyPatches(database);
      runner.applyPatches(database);

      expect(database.secureDelete, 1);
      expect(
        database.tableNames.where(
          (name) => name.startsWith('epg_') || name == 'source_blacklist',
        ),
        isEmpty,
      );
      expect(database.accountEpgSources['Keep me'], 'account-only.xml');
      expect(database.configuration['epgEnabled'], '1');
      expect(database.configuration['globalEpgSource'], '');
      expect(database.configuration['epgMappingsJson'], '');
      expect(
        database.declaredTableNames.any(
          (name) => name.startsWith('epg_') || name == 'source_blacklist',
        ),
        isFalse,
      );
    },
  );
}
