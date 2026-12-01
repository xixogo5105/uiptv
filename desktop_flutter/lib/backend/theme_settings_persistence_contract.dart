enum PersistedThemeMode {
  system('system'),
  dark('dark'),
  light('light');

  const PersistedThemeMode(this.persistedValue);
  final String persistedValue;
}

class ThemeSettingsConfiguration {
  const ThemeSettingsConfiguration({
    this.mode,
    this.serverPort = '8888',
  });

  final PersistedThemeMode? mode;
  final String serverPort;
}

class ThemeSettingsPersistenceContract {
  const ThemeSettingsPersistenceContract();

  // ConfigurationDb is a process-wide singleton in the Java implementation.
  // Keep that persistence boundary here while the Dart SQLite repository is
  // being migrated; callers still go through read/save rather than mutating
  // the stored value directly.
  static PersistedThemeMode? _storedMode;
  static String _storedServerPort = '8888';

  ThemeSettingsConfiguration read() => ThemeSettingsConfiguration(
    mode: _storedMode,
    serverPort: _storedServerPort,
  );

  void save(ThemeSettingsConfiguration configuration) {
    _storedMode = configuration.mode ?? PersistedThemeMode.light;
    _storedServerPort = configuration.serverPort;
  }

  PersistedThemeMode resolve(ThemeSettingsConfiguration configuration) =>
      configuration.mode ?? PersistedThemeMode.light;

  String? readStoredMode() => _storedMode?.persistedValue;

  bool hasColumn(String name) => switch (name.toLowerCase()) {
    'thememode' || 'serverport' => true,
    'darktheme' => false,
    _ => false,
  };
}
