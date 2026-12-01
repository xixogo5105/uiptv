import 'package:desktop_flutter/backend/baseline_schema_compatibility_contract.dart';
import 'package:desktop_flutter/backend/configuration_sync.dart';
import 'package:test/test.dart';

void main() {
  late BaselineSchemaCompatibilityContract schema;

  group('BaselineSchemaCompatibilityTest', () {
    setUp(() {
      schema = BaselineSchemaCompatibilityContract();
    });

    tearDown(() {
      schema.close();
    });

    test('baselineSchemaMatchesCurrentDeclaredStructure', () {
      schema.applyBaseline();
      final expected = schema.declaredTableColumns;
      final actual = schema.actualTableColumns;
      final declared = schema.declaredTableColumns;
      expect(actual.keys.toSet(), expected.keys.toSet());
      for (final table in expected.keys) {
        expect(
          actual[table],
          expected[table],
          reason: 'Column drift in $table',
        );
      }
      expect(
        const ConfigurationSchema().columns,
        declared['Configuration'],
        reason:
            'Generated Configuration columns must match the Java declaration',
      );
    });

    test('baselineSchemaSupportsRepresentativePersistenceAcrossCoreFlows', () {
      schema.applyBaseline();
      final saved = schema.persistRepresentativeCoreFlows();

      expect(saved.playerPath, 'player-1');
      expect(saved.serverPort, '8899');
      expect(saved.uiZoomPercent, '125');
      expect(saved.wideView, isTrue);
      expect(saved.autoRunServerOnStartup, isTrue);
      expect(saved.accountExists, isTrue);
      expect(saved.httpMethod, 'POST');
      expect(saved.timezone, 'America/New_York');
      expect(saved.liveCategoryCount, 1);
      expect(saved.liveDrmType, 'widevine');
      expect(saved.bookmarkCount, 1);
      expect(saved.liveCategoryHasBookmark, isTrue);
      expect(saved.pinnedBookmarkCategoryExists, isTrue);
      expect(saved.vodCategoryCount, 1);
      expect(saved.vodChannelCount, 1);
      expect(saved.vodExtraJson, '{"rating":"5"}');
      expect(saved.vodWatchStateExists, isTrue);
      expect(saved.vodId, 'vod-1');
      expect(saved.vodName, 'Vod One');
      expect(saved.seriesCategoryCount, 1);
      expect(saved.seriesChannelCount, 1);
      expect(saved.episodeCount, 1);
      expect(saved.episodeDescription, 'Pilot');
      expect(saved.seriesWatchEpisodeId, 'episode-1');
      expect(saved.seriesWatchSource, 'MANUAL');
      expect(saved.snapshotSeriesTitle, 'Series One');
      expect(saved.snapshotCategoryDatabaseId, isNotEmpty);
    });
  });
}
