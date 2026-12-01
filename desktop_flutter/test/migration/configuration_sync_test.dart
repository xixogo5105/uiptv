import 'package:desktop_flutter/backend/configuration_sync.dart';
import 'package:test/test.dart';

const _neverTransferred = {
  'playerPath1',
  'playerPath2',
  'playerPath3',
  'defaultPlayerPath',
  'filterLockHash',
};

void main() {
  const sync = ConfigurationSyncService();

  test('ConfigurationSyncColumnParityTest everyConfigurationColumnSurvivesARestore', () {
    final columns = const ConfigurationSchema().columns;
    final source = _seedDistinctValues(columns);
    final target = _seedDistinctValues(columns, suffix: 'target');

    expect(
      sync.syncConfiguration(
        source: source,
        target: target,
        includeExternalPlayerPaths: false,
      ),
      isTrue,
      reason: 'Configuration sync reported no work done',
    );

    final dataColumns = columns.where((column) => column != 'id').toList();
    final transferred = dataColumns
        .where((column) => !_neverTransferred.contains(column))
        .toList();
    final uncovered = dataColumns
        .where(
          (column) =>
              !transferred.contains(column) &&
              !_neverTransferred.contains(column),
        )
        .toList();
    expect(
      uncovered,
      isEmpty,
      reason: 'Columns must transfer or have a documented local-only policy',
    );
    for (final column in transferred) {
      expect(
        target[column],
        source[column],
        reason: "Configuration column '$column' must survive restore intact",
      );
    }
    for (final column in _neverTransferred) {
      expect(
        target[column],
        _targetValue(column),
        reason: "Configuration column '$column' must remain local",
      );
    }
  });

  test('ConfigurationSyncColumnParityTest externalPlayerPathsAreCopiedOnlyWhenTheCallerOptsIn', () {
    final columns = const ConfigurationSchema().columns;
    final source = _seedDistinctValues(columns);
    final target = _seedDistinctValues(columns, suffix: 'target');

    expect(
      sync.syncConfiguration(
        source: source,
        target: target,
        includeExternalPlayerPaths: true,
      ),
      isTrue,
      reason: 'Configuration sync reported no work done',
    );

    for (final column in [
      'playerPath1',
      'playerPath2',
      'playerPath3',
      'defaultPlayerPath',
    ]) {
      expect(
        target[column],
        _sourceValue(column),
        reason: "Player path column '$column' should copy when requested",
      );
    }
    expect(
      target['filterLockHash'],
      _targetValue('filterLockHash'),
      reason: 'filterLockHash must stay local when player paths are copied',
    );
  });

  test('ConfigurationSyncFilterLockTest syncConfiguration_copiesFilterListsButKeepsTargetFilterLockHash', () {
    final source = {
      'filterCategoriesList': 'adult, xxx',
      'filterChannelsList': 'playboy',
      'pauseFiltering': '1',
      'filterLockHash': 'source-lock-hash',
    };
    final target = {
      'filterCategoriesList': 'kids',
      'filterChannelsList': 'cartoon',
      'pauseFiltering': '0',
      'filterLockHash': 'target-lock-hash',
    };

    expect(
      sync.syncConfiguration(
        source: source,
        target: target,
        includeExternalPlayerPaths: false,
      ),
      isTrue,
    );

    expect(target['filterCategoriesList'], 'adult, xxx');
    expect(target['filterChannelsList'], 'playboy');
    expect(target['pauseFiltering'], '1');
    expect(target['filterLockHash'], 'target-lock-hash');
  });
}

Map<String, String> _seedDistinctValues(
  List<String> columns, {
  String suffix = '',
}) => {
  for (final column in columns)
    if (column != 'id')
      column: suffix.isEmpty ? _sourceValue(column) : _targetValue(column),
};

String _sourceValue(String column) => column == 'globalEpgSource'
    ? 'https://example.test/india.xml.gz\nhttps://example.test/uk.xml.gz\nhttps://example.test/usa.xml.gz\nhttps://example.test/aus.xml.gz'
    : 'android-$column';

String _targetValue(String column) => 'desktop-$column';
