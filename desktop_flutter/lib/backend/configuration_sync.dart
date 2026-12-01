import 'generated_configuration_schema.dart';

class ConfigurationSchema {
  const ConfigurationSchema();

  List<String> get columns => generatedConfigurationColumns;
}

class ConfigurationSyncService {
  const ConfigurationSyncService();

  bool syncConfiguration({
    required Map<String, String> source,
    required Map<String, String> target,
    required bool includeExternalPlayerPaths,
  }) {
    if (source.isEmpty) return false;

    final hasTargetRow = target.isNotEmpty;
    final schemaColumns = ConfigurationSchema().columns.toSet();
    const localPlayerPathColumns = {
      'playerPath1',
      'playerPath2',
      'playerPath3',
      'defaultPlayerPath',
    };

    for (final column in source.keys) {
      if (!schemaColumns.contains(column) || column == 'filterLockHash') {
        continue;
      }
      if (hasTargetRow &&
          !includeExternalPlayerPaths &&
          localPlayerPathColumns.contains(column)) {
        continue;
      }
      target[column] = source[column]!;
    }
    return true;
  }
}
