import 'package:desktop_flutter/backend/series_episode_and_binge_watch_contract.dart';
import 'package:test/test.dart';

void main() {
  const episodes = SeriesEpisodeServiceCoverageContract();
  const binge = BingeWatchServiceContract();

  group('SeriesEpisodeServiceCoverageTest', () {
    test('getEpisodes_returnsEmptyForMissingInputs', () {
      expect(episodes.missingInputsReturnEmpty(), {'nullAccountEmpty': true, 'blankSeriesEmpty': true});
    });
    test('getEpisodes_prefersFreshSpecificCache', () {
      expect(episodes.freshSpecificCategoryCache(), {'count': 1, 'season': '2', 'episodeNumber': '7'});
    });
    test('getCachedEpisodes_returnsStaleEpisodesForImmediateDisplay', () {
      expect(episodes.staleEpisodesForImmediateDisplay(), {'count': 1, 'id': 'cached-episode'});
    });
    test('getEpisodes_usesFreshAnyCategoryCacheForXtreme', () {
      expect(episodes.freshAnyCategoryCache(), {'count': 1, 'season': '03', 'episodeNumber': '04'});
    });
    test('getEpisodes_fetchesAndPersistsStalkerEpisodes', () {
      expect(episodes.fetchAndPersistStalkerEpisodes(), {
        'count': 1, 'season': '4', 'persistedCount': 1,
      });
    });
    test('getEpisodes_publishesStalkerEpisodesAsProviderPagesArrive', () {
      expect(episodes.publishesProviderEpisodePages(), {
        'resultCount': 2, 'pageCount': 2,
        'firstPageIds': ['stalker-streamed-1'],
        'secondPageIds': ['stalker-streamed-1', 'stalker-streamed-2'],
      });
    });
    test('getEpisodesForWatchingNow_fallsBackToSnapshotWhenCacheIsMissing', () {
      expect(episodes.watchingNowSnapshotFallback(), {
        'count': 1, 'id': 'ep-s1', 'season': '1', 'episodeNumber': '6',
      });
    });
    test('privateHelpers_restoreAndMergeEpisodeMetadata', () {
      expect(episodes.restoredEpisodeAndNumberRules(), {
        'title': 'Season 5 Episode 11', 'season': '5', 'episodeNumber': '11',
        'infoExists': true, 'movieImage': 'logo.png', 'plot': 'plot',
        'seasonS08E03': '08', 'seasonText': '4', 'seasonX': '2', 'blankSeason': '1',
        'episodeText': '3', 'episodeE123': '123', 'episodeX': '03', 'blankEpisode': '',
        'unknownSeason': '1', 'unknownEpisode': '',
      });
    });
    test('privateHelpers_coverFallbackCompatibilityAndNullLoads', () {
      expect(episodes.compatibleEpisodeFallbackRules(), {
        'matchingCommandCompatible': true, 'differentIdIncompatible': true,
        'missingStalkerCacheIsNull': true,
      });
    });
  });

  group('BingeWatchServiceTest', () {
    test('orderSeasonEpisodes_startsAtWatchedEpisodeWithinSelectedSeason', () {
      expect(binge.startsAtWatchedEpisode(), ['s2e2', 's2e3']);
    });
    test('orderSeasonEpisodes_ignoresWatchStateFromDifferentSeason', () {
      expect(binge.ignoresWatchStateFromOtherSeason(), ['s2e1', 's2e2']);
    });
    test('orderSeasonEpisodes_startsFromEpisodeOneWhenWatchFlagIsFromDifferentSeason', () {
      expect(binge.startsAtSeasonFirstEpisode(), ['s2e1', 's2e2', 's2e3']);
    });
    test('createSessionPlaylistAndStartOffset_coverPublicSessionFlow', () {
      expect(binge.createsAndRendersSession(), {
        'tokenNotBlank': true, 'playlistUrlContainsSessionRoute': true,
        'episodeIds': ['s2e1', 's2e2', 's2e3'], 'playlistStartsWithHeader': true,
        'hasFirstEpisodeLabel': true, 'hasEpisodeId': true, 'offsetUrlNotBlank': true,
        'missingTokenOffsetUrl': '', 'missingTokenItemsEmpty': true, 'missingTokenPlaylist': '',
      });
    });
    test('createSession_rejectsInvalidInputsAndFiltersSeason', () {
      expect(binge.rejectsInvalidSessionInputs(), {
        'nullAccountToken': '', 'blankSeriesToken': '', 'malformedSeasonToken': '',
        'noMatchingSeasonToken': '', 'emptyTokenUrl': '',
      });
    });
  });
}
