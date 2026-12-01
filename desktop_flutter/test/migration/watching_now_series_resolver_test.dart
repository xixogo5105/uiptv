import 'package:desktop_flutter/backend/watching_now_series_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('WatchingNowSeriesResolverTest', () {
    test('resolve_prefersSnapshotTitle_andDedupesIdentity', () {
      final rows = const WatchingNowSeriesResolver().resolveForAccount(
        accountId: 'resolver-series-snapshot',
        states: const [
          WatchingNowSeriesState(
            categoryId: 'cat-api-1',
            seriesId: '11706:11706',
            updatedAt: 100,
          ),
          WatchingNowSeriesState(
            categoryId: 'cat-api-1',
            seriesId: '11706',
            updatedAt: 200,
            snapshotTitle: 'Snapshot Title',
            snapshotPoster: 'https://img/snapshot.png',
          ),
        ],
        cachedSeries: const [
          WatchingNowSeriesCacheItem(
            categoryId: 'cat-db-1',
            seriesId: '11706:11706',
            title: 'Cache Title',
            poster: 'https://img/cache.png',
          ),
        ],
        snapshots: const [],
      );

      expect(rows, hasLength(1));
      expect(rows.single.title, 'Snapshot Title');
      expect(rows.single.poster, 'https://img/snapshot.png');
      expect(rows.single.stateSeriesId, '11706');
    });

    test('resolve_skipsNumericSeriesWithoutCache', () {
      final rows = const WatchingNowSeriesResolver().resolveForAccount(
        accountId: 'resolver-series-numeric',
        states: const [
          WatchingNowSeriesState(
            categoryId: 'unknown',
            seriesId: '12345',
            updatedAt: 100,
          ),
        ],
        cachedSeries: const [],
        snapshots: const [],
      );

      expect(rows, isEmpty);
    });

    test('resolve_fallsBackToWatchingNowSnapshotWhenSeriesCacheIsMissing', () {
      final rows = const WatchingNowSeriesResolver().resolveForAccount(
        accountId: 'resolver-series-snapshot-fallback',
        states: const [
          WatchingNowSeriesState(
            categoryId: 'unknown',
            seriesId: '12345',
            updatedAt: 100,
          ),
        ],
        cachedSeries: const [],
        snapshots: const [
          WatchingNowSeriesSnapshot(
            categoryId: 'unknown',
            seriesId: '12345',
            categoryDatabaseId: 'unknown-db',
            title: 'Snapshot Only Series',
            poster: 'https://img/snapshot-only.png',
          ),
        ],
      );

      expect(rows, hasLength(1));
      expect(rows.single.title, 'Snapshot Only Series');
      expect(rows.single.poster, 'https://img/snapshot-only.png');
      expect(rows.single.categoryDatabaseId, 'unknown-db');
    });

    test(
      'resolve_matchesSnapshotWhenSnapshotWasSavedWithCompositeSeriesId',
      () {
        final rows = const WatchingNowSeriesResolver().resolveForAccount(
          accountId: 'resolver-series-snapshot-composite',
          states: const [
            WatchingNowSeriesState(
              categoryId: 'unknown',
              seriesId: '12345',
              updatedAt: 100,
            ),
          ],
          cachedSeries: const [],
          snapshots: const [
            WatchingNowSeriesSnapshot(
              categoryId: 'unknown',
              seriesId: '12345:12345',
              categoryDatabaseId: 'unknown-db',
              title: 'Composite Snapshot Series',
              poster: 'https://img/composite.png',
            ),
          ],
        );

        expect(rows, hasLength(1));
        expect(rows.single.title, 'Composite Snapshot Series');
        expect(rows.single.poster, 'https://img/composite.png');
      },
    );
  });
}
