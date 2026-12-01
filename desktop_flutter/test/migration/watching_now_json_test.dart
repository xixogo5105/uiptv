import 'dart:convert';

import 'package:desktop_flutter/backend/watching_now_json.dart';
import 'package:test/test.dart';

void main() {
  group('HttpWatchingNowJsonServerTest', () {
    test(
      'handle_dedupesLatestState_resolvesCachedSeriesMetadata_andSortsRows',
      () {
        final response = WatchingNowJsonHandler(
          listSeriesRows: () => const [
            WatchingNowJsonRow(
              accountId: 'account-row',
              accountName: 'watching-now-dedupe',
              accountType: 'XTREME_API',
              categoryId: 'drama-provider-id',
              categoryDatabaseId: 'drama-db-id',
              seriesId: 'series-a',
              episodeId: 'ep-new',
              episodeName: 'New Episode',
              season: '1',
              episodeNumber: 2,
              seriesTitle: 'Alpha Show',
              seriesPoster: 'https://img/alpha.png',
              updatedAt: 300,
            ),
            WatchingNowJsonRow(
              accountId: 'account-row',
              accountName: 'watching-now-dedupe',
              accountType: 'XTREME_API',
              categoryId: 'comedy-provider-id',
              categoryDatabaseId: 'comedy-db-id',
              seriesId: 'series-c',
              episodeId: 'ep-comedy',
              episodeName: 'Comedy Episode',
              season: '2',
              episodeNumber: 4,
              seriesTitle: 'Comedy Nights',
              seriesPoster: 'https://img/comedy.png',
              updatedAt: 200,
            ),
          ],
        ).handle();

        expect(response.statusCode, 200);
        final rows = jsonDecode(response.body) as List<dynamic>;
        expect(rows, hasLength(2));
        final first = rows[0] as Map<String, dynamic>;
        expect(first['seriesId'], 'series-a');
        expect(first['episodeId'], 'ep-new');
        expect(first['seriesTitle'], 'Alpha Show');
        expect(first['seriesPoster'], 'https://img/alpha.png');
        expect(first['categoryDbId'], 'drama-db-id');
        expect(first['updatedAt'], 300);

        final second = rows[1] as Map<String, dynamic>;
        expect(second['seriesId'], 'series-c');
        expect(second['seriesTitle'], 'Comedy Nights');
        expect(second['categoryDbId'], 'comedy-db-id');
        expect(second['updatedAt'], 200);
      },
    );

    test('handle_usesWatchingNowSnapshotForNumericSeriesIdsWhenCacheMetadataIsMissing', () {
      final response = WatchingNowJsonHandler(
        listSeriesRows: () => const [
          WatchingNowJsonRow(
            accountId: 'account-row',
            accountName: 'watching-now-fallback',
            accountType: 'XTREME_API',
            categoryId: 'unknown-category',
            categoryDatabaseId: 'snapshot-db',
            seriesId: '12345',
            episodeId: 'ep-1',
            episodeName: 'Episode 1',
            season: '1',
            episodeNumber: 1,
            seriesTitle: 'Snapshot Numeric Series',
            seriesPoster: 'https://img/numeric.png',
            updatedAt: 100,
          ),
          WatchingNowJsonRow(
            accountId: 'account-row',
            accountName: 'watching-now-fallback',
            accountType: 'XTREME_API',
            categoryId: 'unknown-category',
            categoryDatabaseId: 'unknown-category',
            seriesId: 'series-slug',
            episodeId: 'ep-2',
            episodeName: 'Episode 2',
            season: '1',
            episodeNumber: 2,
            seriesTitle: 'series-slug',
            seriesPoster: '',
            updatedAt: 200,
          ),
        ],
      ).handle();

      expect(response.statusCode, 200);
      final rows = jsonDecode(response.body) as List<dynamic>;
      expect(rows, hasLength(2));
      final byId = {
        for (final value in rows)
          (value as Map<String, dynamic>)['seriesId'] as String: value,
      };
      final numeric = byId['12345'] as Map<String, dynamic>;
      final slug = byId['series-slug'] as Map<String, dynamic>;
      expect(numeric['seriesTitle'], 'Snapshot Numeric Series');
      expect(numeric['categoryDbId'], 'snapshot-db');
      expect(numeric['seriesPoster'], 'https://img/numeric.png');
      expect(slug['seriesTitle'], 'series-slug');
    });

    test('handle_prefersSnapshotTitle_andResolvesNormalizedSeriesId', () {
      final response = WatchingNowJsonHandler(
        listSeriesRows: () => const [
          WatchingNowJsonRow(
            accountId: 'account-row',
            accountName: 'watching-now-snapshot',
            accountType: 'XTREME_API',
            categoryId: 'drama-provider-id',
            categoryDatabaseId: 'drama-db-id',
            seriesId: '11706',
            episodeId: 'ep-1',
            episodeName: 'Episode 1',
            season: '1',
            episodeNumber: 1,
            seriesTitle: 'Tulsa King (UK)',
            seriesPoster: 'https://img/tulsa.png',
            updatedAt: 100,
          ),
        ],
      ).handle();

      expect(response.statusCode, 200);
      final rows = jsonDecode(response.body) as List<dynamic>;
      expect(rows, hasLength(1));
      final row = rows.single as Map<String, dynamic>;
      expect(row['seriesId'], '11706');
      expect(row['seriesTitle'], 'Tulsa King (UK)');
      expect(row['seriesPoster'], 'https://img/tulsa.png');
      expect(row['categoryDbId'], 'drama-db-id');
    });
  });
}
