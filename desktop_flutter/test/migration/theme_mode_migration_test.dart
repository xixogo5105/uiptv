import 'dart:io';

import 'package:desktop_flutter/backend/theme_mode_migration_contract.dart';
import 'package:test/test.dart';

Future<List<String>> _migrationNames() async {
  final text = await File('test/migration/fixtures/migrations.txt').readAsString();
  return text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
}

void main() {
  group('ThemeModeMigrationTest', () {
    test('theDarkThemeDropRunsAfterTheThemeModeBackfill', () async {
      const addThemeMode = '0206_add_configuration_theme_mode.sql';
      const dropDarkTheme = '0207_drop_configuration_dark_theme.sql';
      const migrations = ThemeModeMigrationContract();

      final names = await _migrationNames();
      final addIndex = names.indexOf(addThemeMode);
      final dropIndex = names.indexOf(dropDarkTheme);

      expect(addIndex, greaterThanOrEqualTo(0), reason: 'Missing migration $addThemeMode');
      expect(dropIndex, greaterThanOrEqualTo(0), reason: 'Missing migration $dropDarkTheme');
      expect(
        addIndex,
        lessThan(dropIndex),
        reason: '$addThemeMode must run before $dropDarkTheme: the backfill reads the flag it drops',
      );
    });

    test('theMigratedSchemaHasNoDarkThemeColumn', () {
      const migrations = ThemeModeMigrationContract();
      final schema = ConfigurationThemeSchema(
        columns: {'themeMode', 'serverPort', 'serverHttpsEnabled'},
      );

      expect(migrations.hasConfigurationColumn(schema, 'darkTheme'), isFalse,
          reason: 'The legacy flag must be gone after the migration chain');
      expect(migrations.hasConfigurationColumn(schema, 'themeMode'), isTrue);
    });

    test('rerunningTheDropMigrationRemovesALegacyColumnThatIsStillPresent', () {
      const migrations = ThemeModeMigrationContract();
      final schema = ConfigurationThemeSchema(
        columns: {'themeMode', 'darkTheme'},
      );

      migrations.applyDropLegacyDarkTheme(schema);

      expect(migrations.hasConfigurationColumn(schema, 'darkTheme'), isFalse,
          reason: 'The drop migration must remove the legacy column');
    });
  });
}
