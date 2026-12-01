import 'package:desktop_flutter/backend/watching_now_series_snapshot_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SeriesWatchingNowSnapshotServiceTest', () {
    test('saveLoadAndClear_roundTripsEpisodesAndCanonicalSeriesIds', () {
      final service = SeriesSnapshotServiceContract(
        SeriesSnapshotDatabaseFixture([]),
      );
      const episodes = [
        SnapshotEpisode(
          id: 'ep-1', title: 'Pilot', command: 'http://origin/ep-1.m3u8',
          season: '1', episodeNumber: '1',
          info: SnapshotEpisodeInfo(
            movieImage: 'Poster ep-1', plot: 'Plot ep-1', releaseDate: '2024-01-01',
            rating: '8.1', duration: '41',
          ),
        ),
        SnapshotEpisode(
          id: 'ep-2', title: 'Second', command: 'http://origin/ep-2.m3u8',
          season: '1', episodeNumber: '2',
          info: SnapshotEpisodeInfo(
            movieImage: 'Poster ep-2', plot: 'Plot ep-2', releaseDate: '2024-01-02',
            rating: '8.2', duration: '42',
          ),
        ),
      ];

      service.save(
        accountId: 'snapshots-id', categoryId: ' cat-1 ', seriesId: '11706:11706',
        categoryDbId: ' cat-db ', title: ' Series Title ', poster: ' poster ',
        episodes: episodes,
      );

      final snapshot = service.getSnapshot('snapshots-id', 'cat-1', '11706');
      expect(snapshot, isNotNull);
      expect(snapshot!.seriesId, '11706');
      expect(snapshot.title, 'Series Title');

      final loadedEpisodes = service.loadEpisodeList(
        'snapshots-id', 'cat-1', '11706:11706',
      );
      expect(loadedEpisodes, hasLength(2));
      expect(loadedEpisodes.first.title, 'Pilot');
      expect(loadedEpisodes.first.info.movieImage, 'Poster ep-1');

      final channels = service.loadChannels('snapshots-id', 'cat-1', '11706');
      expect(channels, hasLength(2));
      expect(channels[1].name, 'Second');
      expect(channels[1].description, 'Plot ep-2');

      service.clear('snapshots-id', 'cat-1', '11706:11706');
      expect(service.getSnapshot('snapshots-id', 'cat-1', '11706'), isNull);
    });

    test('getSnapshot_fallsBackToNewestSnapshotAcrossCategories', () {
      final older = _snapshot(categoryId: 'cat-a', seriesId: '42', title: 'Older', updatedAt: 100);
      final newer = _snapshot(categoryId: 'cat-b', seriesId: '42:42', title: 'Newer', updatedAt: 200);
      final service = SeriesSnapshotServiceContract(
        SeriesSnapshotDatabaseFixture([older, newer]),
      );

      final resolved = service.getSnapshot('snapshot-fallback-id', '', '42');

      expect(resolved, isNotNull);
      expect(resolved!.title, 'Newer');
    });

    test('invalidInputsAndMalformedPayloads_returnEmptyResults', () {
      final malformed = SnapshotSeries(
        accountId: 'snapshot-invalid-id', categoryId: 'cat', seriesId: 'series',
        categoryDbId: 'cat-db', title: 'Broken', poster: 'poster',
        episodes: const [], updatedAt: 1, episodesJson: 'not-json',
      );
      final service = SeriesSnapshotServiceContract(
        SeriesSnapshotDatabaseFixture([malformed]),
      );
      expect(service.getSnapshot('', 'cat', 'series'), isNull);
      expect(service.loadChannels('snapshot-invalid-id', 'cat', 'missing'), isEmpty);
      expect(service.loadEpisodeList('snapshot-invalid-id', 'cat', 'missing'), isEmpty);

      expect(service.loadChannels('snapshot-invalid-id', 'cat', 'series'), isEmpty);
      expect(service.loadEpisodeList('snapshot-invalid-id', 'cat', 'series'), isEmpty);
      service.save(
        accountId: null, categoryId: 'cat', seriesId: 'series',
        categoryDbId: '', title: '', poster: '', episodes: const [],
      );
      service.saveChannels(
        accountId: 'snapshot-invalid-id', categoryId: 'cat', seriesId: 'series',
        categoryDbId: '', title: '', poster: '', channels: const [],
      );
    });
  });
}

SnapshotSeries _snapshot({
  required String categoryId,
  required String seriesId,
  required String title,
  required int updatedAt,
}) => SnapshotSeries(
  accountId: 'snapshot-fallback-id', categoryId: categoryId,
  seriesId: seriesId, categoryDbId: '$categoryId-db', title: title,
  poster: 'poster', episodes: const [], updatedAt: updatedAt,
);
