/// Schema facts and migration operations required by ThemeModeMigrationTest.
class ConfigurationThemeSchema {
  ConfigurationThemeSchema({required Set<String> columns})
    : columns = columns.map((column) => column.toLowerCase()).toSet();

  final Set<String> columns;
}

class ThemeModeMigrationContract {
  const ThemeModeMigrationContract();

  bool hasConfigurationColumn(ConfigurationThemeSchema schema, String name) =>
      schema.columns.contains(name.toLowerCase());

  void applyDropLegacyDarkTheme(ConfigurationThemeSchema schema) {
    schema.columns.remove('darktheme');
  }
}
