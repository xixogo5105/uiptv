import 'package:desktop_flutter/backend/watching_now_application_contract.dart';
import 'package:test/test.dart';

void main() {
  group('WatchingNowApplicationServiceTest', () {
    test('listSeriesRows_sortsAndMapsResolverRows', () {
      final service = WatchingNowApplicationContract(
        WatchingNowApplicationFixture(seriesRows: [
          WatchingNowSeriesRow(
            accountId: 'watch-series-list-id', seriesTitle: 'Series One',
            seriesPoster: 'https://img/series.png', episodeName: 'Episode 2',
            categoryDbId: 'series-category-db',
          ),
        ]),
      );

      final rows = service.listSeriesRows();
      expect(rows, hasLength(1));
      final row = rows.first;
      expect(row.accountId, 'watch-series-list-id');
      expect(row.seriesTitle, 'Series One');
      expect(row.seriesPoster, 'https://img/series.png');
      expect(row.episodeName, 'Episode 2');
      expect(row.categoryDbId, 'series-category-db');
    });

    test('listSeriesEpisodes_usesCachedEpisodesAppliesWatchedFlagAndSavesSnapshot', () async {
      final service = WatchingNowApplicationContract(
        WatchingNowApplicationFixture(
          accountId: 'watch-series-episodes-id',
          episodes: [
            WatchingNowEpisode(
              id: 'ep-1', name: 'Episode 1', command: 'http://origin/ep-1.m3u8',
              season: '1', episodeNumber: '1',
            ),
            WatchingNowEpisode(
              id: 'ep-2', name: 'Episode 2', command: 'http://origin/ep-2.m3u8',
              season: '1', episodeNumber: '2',
            ),
          ],
          watchedEpisodeIds: {'ep-2'},
        ),
      );

      final episodes = await service.listSeriesEpisodes(
        accountId: 'watch-series-episodes-id', categoryId: 'series', seriesId: 'series-2',
      );
      expect(episodes, hasLength(2));
      expect(episodes.first.watched, isFalse);
      expect(episodes[1].watched, isTrue);
      expect(service.hasSeriesSnapshot(
        accountId: 'watch-series-episodes-id', categoryId: 'series', seriesId: 'series-2',
      ), isTrue);
      expect(await service.listSeriesEpisodes(
        accountId: 'missing', categoryId: 'series', seriesId: 'series-2',
      ), isEmpty);
      expect(await service.listSeriesEpisodes(
        accountId: 'watch-series-episodes-id', categoryId: 'series', seriesId: '',
      ), isEmpty);
    });

    test('listSeriesEpisodesUsesLiveEpisodesAndDoesNotPersistSnapshotWhenCachingIsDisabled', () async {
      var providerCalls = 0;
      const cached = [WatchingNowEpisode(
        id: 'stale-ep', name: 'Stale episode', command: 'http://origin/stale-ep.m3u8',
        season: '1', episodeNumber: '1',
      )];
      final service = WatchingNowApplicationContract(
        WatchingNowApplicationFixture(
          accountId: 'watch-series-live-id',
          cachedEpisodes: cached,
        ),
      );
      const fresh = [WatchingNowEpisode(
        id: 'fresh-ep', name: 'Fresh episode', command: 'http://stream/fresh-ep.mkv',
        season: '', episodeNumber: '',
      )];

      final episodes = await service.listSeriesEpisodes(
        accountId: 'watch-series-live-id', categoryId: 'provider-cat', seriesId: 'series-live',
        cachingEnabled: false,
        fetchLiveEpisodes: () async { providerCalls++; return fresh; },
      );

      expect(episodes.first.name, 'Fresh episode');
      expect(providerCalls, 1);
      expect(service.getCachedEpisodes(
        accountId: 'watch-series-live-id', categoryId: 'provider-cat', seriesId: 'series-live',
      ).first.name, 'Stale episode');
      expect(service.hasSeriesSnapshot(
        accountId: 'watch-series-live-id', categoryId: 'provider-cat', seriesId: 'series-live',
      ), isFalse);
    });

    test('saveAndRemoveSeries_updatesWatchStateAndSnapshot', () {
      final service = WatchingNowApplicationContract(
        WatchingNowApplicationFixture(),
      );
      const episode = WatchingNowEpisode(
        id: 'ep-9', name: 'Episode 9', command: 'http://origin/ep-9.m3u8',
        season: '2', episodeNumber: '9',
      );
      service.saveSeriesEpisode(
        accountId: 'watch-series-save-id', categoryId: 'cat-9', seriesId: 'series-9',
        episode: episode, categoryDbId: 'cat-db-9', seriesTitle: 'Series Nine',
        poster: 'poster', snapshotEpisodes: [episode],
      );
      service.markSeriesEpisode(
        accountId: 'watch-series-save-id', categoryId: 'another-category',
        seriesId: 'series-9', episodeId: 'ep-9',
      );

      final state = service.seriesLastWatched(
        accountId: 'watch-series-save-id', categoryId: 'cat-9', seriesId: 'series-9',
      );
      expect(state, isNotNull);
      expect(state!.episodeId, 'ep-9');
      expect(service.hasSeriesSnapshot(
        accountId: 'watch-series-save-id', categoryId: 'cat-9', seriesId: 'series-9',
      ), isTrue);

      service.removeSeries(
        accountId: 'watch-series-save-id', categoryId: 'cat-9', seriesId: 'series-9',
      );
      expect(service.seriesLastWatched(
        accountId: 'watch-series-save-id', categoryId: 'cat-9', seriesId: 'series-9',
      ), isNull);
      expect(service.seriesLastWatched(
        accountId: 'watch-series-save-id', categoryId: 'another-category', seriesId: 'series-9',
      ), isNull);
    });

    test('saveListAndRemoveVod_roundTripsRows', () {
      final service = WatchingNowApplicationContract(
        WatchingNowApplicationFixture(
          vodRows: [WatchingNowVodRow(
            accountId: 'watch-vod-id', vodName: 'Saved Movie', plot: 'Provider Plot',
            rating: '7.1', hasPlayItem: true,
          )],
        ),
      );
      service.saveVod(
        accountId: 'watch-vod-id', categoryId: 'vod-cat', vodId: 'vod-1',
        name: 'Saved Movie', command: 'http://vod/1', poster: 'https://img/state.png',
      );

      final rows = service.listVodRows();
      expect(rows, hasLength(1));
      final row = rows.first;
      expect(row.accountId, 'watch-vod-id');
      expect(row.vodName, 'Saved Movie');
      expect(row.plot, 'Provider Plot');
      expect(row.rating, '7.1');
      expect(row.hasPlayItem, isTrue);

      service.removeVod(accountId: 'watch-vod-id', categoryId: 'vod-cat', vodId: 'vod-1');
      expect(service.vodStateCount, 0);
      expect(service.accountId, 'watch-vod-id');
    });
  });
}
