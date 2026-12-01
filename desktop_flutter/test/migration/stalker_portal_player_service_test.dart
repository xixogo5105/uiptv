import 'package:desktop_flutter/backend/stalker_portal_player_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const stalker = StalkerPortalPlayerServiceCoverageContract();

  group('StalkerPortalPlayerServiceTest', () {
    test('helperMethods_mergeAndNormalizeCreateLinkResults', () {
      expect(stalker.mergeAndNormalizeCreateLink(), {
        "mergedUrl": "ffmpeg http://origin/live.php?stream=1001&play_token=abc&extension=ts",
        "relativeBase": "http://origin/path/live.php",
        "streamToken": "1001",
        "placeholderUrl": "ffmpeg http://x/live.php?stream=77",
        "emptyUrl": ""
});
    });

    test('parseAndQueryHelpers_coverFallbackPaths', () {
      expect(stalker.parseAndQueryParameterHelpers(), {
        "parsedCommands": [
                "ffmpeg http://example/live.ts",
                "http://example/live.ts",
                "ffmpeg http://example/live.ts"
        ],
        "invalidJsonReturnsNull": true,
        "parsedParams": {
                "a": "1",
                "b": "hello world",
                "flag": ""
        },
        "queryStringEncodesSpaceAsPlus": true
});
    });

    test('liveCandidateHelpers_chooseUsableUrls', () {
      expect(stalker.usableLiveCandidateSelection(), {
        "candidateCount": 2,
        "emptyStreamUrlRejected": true,
        "validStreamUrlAccepted": true,
        "recoveredStream": "1001",
        "extractedUrl": "http://origin/live.php?stream=1001&play_token=abc",
        "commandPrefix": "ffmpeg",
        "rescuedUrl": "ffmpeg http://origin/live.php?stream=1001&play_token=abc"
});
    });

    test('createLinkTimeout_cancelsHttpAndThrowsTerminalTimeout', () async {
      expect(await stalker.createLinkTimeoutCancellation(), {
        "timeoutExceptionWrapped": true,
        "futureCancelled": true
});
    });

    test('liveCandidates_continueAfterTimeoutAndFailWhenEveryCandidateTimesOut', () {
      expect(stalker.timeoutCandidateFallback(), {
        "validSecondCandidate": "http://origin/live.ts",
        "allCandidatesTimeout": true,
        "tokenRefreshAfterTimeout": false
});
    });

    test('liveCandidates_refreshTokenOnlyAfterTimeoutFreeFailedPass', () {
      expect(stalker.refreshAfterFailedCandidatePass(), {
        "resolvedUrl": "http://origin/live.ts",
        "refreshCount": 1,
        "candidateCalls": 2
});
    });

    test('liveCandidates_abortImmediatelyWhenPlaybackIsCancelled', () {
      expect(stalker.cancelLiveCandidateResolution(), {
        "cancelledException": true,
        "attemptedCandidates": 1,
        "tokenRefreshCalled": false
});
    });

    test('privateParameterAndPlaceholderHelpersCoverSeriesAndLiveFallbackBranches', () {
      expect(stalker.seriesAndLiveParameterBranches(), {
        "seriesParameter": "series-value",
        "episodeNumberFallback": "episode-7",
        "providerEpisodeIdFallback": "provider-7",
        "missingEpisodeId": "",
        "seriesLiveFallbackAllowed": false,
        "seriesType": "vod",
        "seriesId": "7:extra",
        "command": "cmd",
        "placeholderResults": [
                "http://origin/live.php?stream=77&x=1",
                "http://origin/live.php?stream=77",
                "http://origin/live.php?stream=77&x=1",
                "http://origin/live.php?stream=77"
        ],
        "malformedBasePreservesResolved": "original",
        "emptyResolvedBase": "",
        "invalidToken": "",
        "blankUrlUsable": false,
        "emptyCandidateRescue": "resolved"
});
    });

    test('playbackHelpersCoverEmptyQueriesRelativeBasesAndCandidateTimeouts', () {
      expect(stalker.emptyAndRelativePlaybackHelperCases(), {
        "liveAccountSeriesParam": "",
        "missingAccountSeriesParam": "",
        "liveType": "itv",
        "liveSeriesParam": "",
        "resolvedWithoutQuery": "resolved",
        "preservedQueryMerge": "http://origin/live.php?stream=7&token=x",
        "relativeQueryMerge": "http://origin/dir/live.php?stream=7&token=x",
        "absoluteBase": "http://origin/live.php",
        "nonnumericPlaceholderUnchanged": "http://origin/live.php?stream=.",
        "usableStreamAccepted": true,
        "emptyStreamRejected": true,
        "noCandidatesReturnsNull": true,
        "candidateTimeoutThrows": true
});
    });

  });
}
