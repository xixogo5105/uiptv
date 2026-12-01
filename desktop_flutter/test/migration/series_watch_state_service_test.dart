import 'package:desktop_flutter/backend/series_watch_state_service_contract.dart';
import 'package:test/test.dart';

void main() {
  const service = SeriesWatchStateServiceCoverageContract();

  group('SeriesWatchStateServiceTest', () {
    test('playbackResolved_progressesForwardOnlyForSeries', () {
      expect(service.playbackProgressesForwardOnly(), {
        'afterEpisode2Id': 'ep-2', 'afterEpisode2Number': 2, 'afterEpisode2Source': 'AUTO',
        'afterOlderEpisodeStillId': 'ep-2', 'afterEpisode3Id': 'ep-3', 'afterEpisode3Number': 3,
      });
    });
    test('manualMark_canMovePointerAndClearState', () {
      expect(service.manualMarkCanMoveAndClear(), {
        'manualEpisodeId': 'ep-1', 'manualEpisodeNumber': 1,
        'manualSource': 'MANUAL', 'clearedStateMissing': true,
      });
    });
    test('sameSeriesId_isScopedByCategoryId', () {
      expect(service.scopesDuplicateSeriesIdsByCategory(), {
        'categoryAExists': true, 'categoryBExists': true,
        'categoryAEpisode': 'ep-a2', 'categoryBEpisode': 'ep-b3',
      });
    });
    test('getSeriesLastWatched_fallsBackWhenCategoryDiffers', () {
      expect(service.categoryMismatchFallback(), {'stateExists': true, 'episodeId': 'ep-4'});
    });
    test('matching_isSeasonAware_whenEpisodeIdsRepeatAcrossSeasons', () {
      expect(service.matchingIsSeasonAware(), {
        'stateExists': true, 'sameSeasonMatches': true, 'otherSeasonDoesNotMatch': true,
      });
    });
    test('playbackResolved_infersSeasonFromTitle_whenSeasonMissing', () {
      expect(service.infersSeasonFromTitle(), {'stateExists': true, 'season': '3', 'episodeNumber': 15});
    });
    test('playbackResolved_advancesAcrossSeasons_evenWhenEpisodeNumberResets', () {
      expect(service.advancesAcrossSeasons(), {
        'seasonOne': '1', 'seasonOneEpisodeNumber': 10, 'seasonTwoEpisodeId': 'ep-s2e1',
        'seasonTwo': '2', 'seasonTwoEpisodeNumber': 1,
      });
    });
    test('manualUpdate_preservesExistingSnapshots_whenCacheLookupsFail', () {
      expect(service.manualUpdatePreservesSnapshotsOnCacheFailure(), {
        'newEpisodeId': 'ep-2', 'channelSnapshotPreserved': true,
        'categorySnapshotPreserved': true, 'channelSnapshotNotEmpty': true,
        'episodeSnapshotCleared': true,
      });
    });
    test('manualUpdate_resolvesColonSeriesIdFromCache', () {
      expect(service.manualUpdateResolvesColonSeriesFromCache(), {
        'stateExists': true, 'channelSnapshotNotEmpty': true, 'episodeSnapshotNotEmpty': true,
      });
    });
    test('manualUpdate_normalizesColonDelimitedSeriesIds', () {
      expect(service.normalizesColonDelimitedIds(), {'stateExists': true, 'seriesId': '37177'});
    });
    test('helperMethods_coverSeriesIdParsing', () {
      expect(service.seriesIdParsingHelpers(), {
        'normalizedRepeatedId': '37177', 'normalizedTrimmedId': 'abc',
        'repeatedCandidates': ['37177', '37177:37177'], 'plainCandidates': ['123:123', '123'],
        'blankCandidatesEmpty': true, 'numericPartsWithBlank': true,
        'nonnumericPartRejected': true, 'lastNonBlank': 'last', 'blankPartsExcluded': ['one', 'two'],
      });
    });
    test('helperMethods_coverEpisodeSeasonAndPointerMatching', () {
      expect(service.episodeSeasonAndPointerHelpers(), {
        'episodeFromSxxExx': 15, 'episodeFromText': 8, 'episodeUnknown': 0,
        'seasonFromSxxExx': 3, 'seasonFromX': 2, 'seasonUnknown': 0,
        'pointerAdvances': [true, false, false, true, false],
        'episodeMatches': [false, false, false, true, false],
      });
    });
    test('helperMethods_coverListenerGuards', () {
      expect(service.listenerNotificationGuards(), {'goodListenerNotifications': ['acc:series']});
    });
  });
}
