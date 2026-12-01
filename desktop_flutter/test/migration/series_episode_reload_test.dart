import 'package:desktop_flutter/backend/series_episode_reload_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SeriesEpisodeServiceReloadTest', () {
    test('reloadEpisodesFromPortal_bypassesCacheAndPersistsFreshXtremeEpisodes', () async {
      const reloader = SeriesEpisodeReloaderContract();
      const cached = [ReloadEpisode(
        id: 'cached-ep-1', title: 'Cached Episode', command: 'http://127.0.0.1/cached.m3u8',
      )];
      const fresh = [ReloadEpisode(
        id: 'fresh-ep-9', title: 'Fresh Episode', command: 'http://127.0.0.1/fresh.m3u8',
        season: '2', episodeNumber: '9',
      )];
      var providerCalls = 0;

      final result = await reloader.reloadFromPortal(
        provider: 'xtreme', categoryId: 'cat-10', seriesId: 'series-300',
        cachedEpisodesByCategory: {'cat-10': cached},
        fetchEpisodes: () async { providerCalls++; return fresh; },
      );

      expect(result.episodes, hasLength(1));
      expect(result.episodes.first.id, 'fresh-ep-9');
      expect(providerCalls, 1);
      expect(result.providerCalls, 1);
      expect(result.savedEpisodes, hasLength(1));
      expect(result.savedEpisodes.first.id, 'fresh-ep-9');
      expect(result.savedEpisodes.first.command, 'http://127.0.0.1/fresh.m3u8');
    });

    test('reloadEpisodesFromPortal_bypassesCacheAndPersistsFreshStalkerEpisodes', () async {
      const reloader = SeriesEpisodeReloaderContract();
      const cached = [ReloadEpisode(
        id: 'cached-stalker', title: 'Cached Episode', command: 'cmd://cached',
      )];
      const fresh = [ReloadEpisode(
        id: 'fresh-stalker', title: 'Season 4 Episode 2', command: 'cmd://fresh-stalker',
      )];
      var providerCalls = 0;

      final result = await reloader.reloadFromPortal(
        provider: 'stalker', categoryId: 'cat-s', seriesId: 'series-s',
        cachedEpisodesByCategory: {'cat-s': cached},
        fetchEpisodes: () async { providerCalls++; return fresh; },
      );

      expect(result.episodes, hasLength(1));
      expect(result.episodes.first.id, 'fresh-stalker');
      expect(providerCalls, 1);
      expect(result.providerCalls, 1);
      expect(result.savedEpisodes, hasLength(1));
      expect(result.savedEpisodes.first.id, 'fresh-stalker');
      expect(result.savedEpisodes.first.command, 'cmd://fresh-stalker');
    });

    test('reloadEpisodesFromPortal_fallsBackToAnyAgeCacheWhenXtremeProviderFails', () async {
      const reloader = SeriesEpisodeReloaderContract();
      const cached = [ReloadEpisode(
        id: 'cached-ep', title: 'Season 1 Episode 8', command: 'cmd://cached',
      )];
      var providerCalls = 0;

      final result = await reloader.reloadFromPortal(
        provider: 'xtreme', categoryId: 'cat-other', seriesId: 'series-fallback',
        cachedEpisodesByCategory: {'cat-a': cached},
        fetchEpisodes: () async { providerCalls++; throw StateError('boom'); },
      );

      expect(result.episodes, hasLength(1));
      expect(result.episodes.first.episodeNumber, '8');
      expect(providerCalls, 1);
    });
  });
}
