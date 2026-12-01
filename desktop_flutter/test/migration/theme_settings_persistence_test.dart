import 'package:desktop_flutter/backend/theme_settings_persistence_contract.dart';
import 'package:test/test.dart';

void main() {
  group('ConfigurationDbThemeModeTest', () {
    test('systemSelectionRoundTripsThroughThemeMode', () {
      const database = ThemeSettingsPersistenceContract();
      const configuration = ThemeSettingsConfiguration(
        mode: PersistedThemeMode.system,
      );
      database.save(configuration);
      expect(database.resolve(database.read()), PersistedThemeMode.system);
    });

    test('explicitModesRoundTripThroughThemeMode', () {
      const database = ThemeSettingsPersistenceContract();
      database.save(const ThemeSettingsConfiguration(mode: PersistedThemeMode.dark));
      expect(database.resolve(database.read()), PersistedThemeMode.dark);

      database.save(const ThemeSettingsConfiguration(mode: PersistedThemeMode.light));
      expect(database.resolve(database.read()), PersistedThemeMode.light);
    });

    test('aSystemSelectionSurvivesAnUnrelatedSave', () {
      const database = ThemeSettingsPersistenceContract();
      database.save(const ThemeSettingsConfiguration(mode: PersistedThemeMode.system));
      final reloaded = database.read();
      database.save(
        ThemeSettingsConfiguration(mode: reloaded.mode, serverPort: '9999'),
      );

      expect(database.resolve(database.read()), PersistedThemeMode.system);
    });

    test('anUnsetColumnValueResolvesToTheLightTheme', () {
      const database = ThemeSettingsPersistenceContract();
      const unset = ThemeSettingsConfiguration();
      expect(database.resolve(unset), PersistedThemeMode.light);
    });

    test('theColumnStoresTheModeWord', () {
      const database = ThemeSettingsPersistenceContract();
      for (final mode in PersistedThemeMode.values) {
        database.save(ThemeSettingsConfiguration(mode: mode));
        expect(database.readStoredMode(), mode.persistedValue);
      }
    });

    test('theLegacyFlagColumnIsGone', () {
      const database = ThemeSettingsPersistenceContract();
      expect(database.hasColumn('darkTheme'), isFalse,
          reason: 'Migration 0207 must drop the legacy flag');
      expect(database.hasColumn('themeMode'), isTrue);
    });
  });
}
