import 'package:desktop_flutter/backend/player_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const player = PlayerServiceCoverageContract();

  group('PlayerServiceTest', () {
    test('mergeMissingQueryParams_fillsMissingStreamAndTokenFromOriginal', () {
      expect(player.mergeMissingQueryParameters(), {
        "mergedStream": "1470604",
        "mergedToken": "abc"
});
    });

    test('mergeMissingQueryParams_keepsResolvedValuesWhenPresent', () {
      expect(player.preserveResolvedQueryParameters(), {
        "resolvedStream": "999",
        "resolvedToken": "xyz"
});
    });

    test('mergeMissingQueryParams_returnsResolvedWhenNoQuery', () {
      expect(player.preserveResolvedWithoutQuery(), {
        "resolvedUrl": "ffmpeg http://example.com/play/live.php"
});
    });

    test('liveCandidateResolution_skipsTimeoutsAndSelectsUsableCandidate', () {
      expect(player.skipTimedOutLiveCandidate(), {
        "resolvedUrl": "http://stream.test/live?stream=22",
        "candidateCalls": 2
});
    });

    test('liveCandidateResolution_recoversMissingStreamFromAlternateCandidate', () {
      expect(player.recoverStreamFromAlternateCandidate(), {
        "resolvedStream": "22",
        "resolvedToken": "abc"
});
    });

    test('liveCandidateResolution_reportsTimeoutWhenEveryCandidateTimesOut', () {
      expect(player.allLiveCandidatesTimeout(), {
        "throwsPlaybackResolutionTimeout": true
});
    });

    test('liveCandidateResolution_refreshesTokenOnceBeforeFallback', () {
      expect(player.refreshLiveTokenOnce(), {
        "resolvedUrl": "http://stream.test/live?stream=1",
        "tokenRefreshCalls": 1,
        "candidateCalls": 2
});
    });

    test('liveCandidateResolution_usesFallbackAndOriginalChannelCommand', () {
      expect(player.liveCandidateFinalFallback(), {
        "fallbackCommand": "fallback",
        "originalChannelCommand": "channel"
});
    });

    test('liveCandidateResolution_honoursInterruptBeforeAndAfterRefresh', () {
      expect(player.liveResolutionCancellation(), {
        "interruptedBeforeRefreshThrowsCancelled": true,
        "interruptClearedAfterFirstCase": true,
        "interruptedAfterRefreshThrowsCancelled": true,
        "interruptClearedAfterSecondCase": true
});
    });

    test('stalkerPrivateUrlHelpers_coverJsonPlaceholderAndQueryBranches', () {
      expect(player.stalkerPlaybackUrlHelperBranches(), {
        "parsedJsonCommands": [
                "http://stream.test/one",
                "http://stream.test/two",
                "http://stream.test/three"
        ],
        "blankCommandReturnsNull": true,
        "malformedJsonReturnsNull": true,
        "placeholderStreamFilled": "http://stream.test/live?stream=123&x=1",
        "emptyStreamFilled": "http://stream.test/live?stream=123",
        "extractStreamToken": "123",
        "invalidStreamToken": "",
        "usableResolvedUrl": true,
        "emptyResolvedStreamRejected": true,
        "blankResolvedUrlRejected": true
});
    });

    test('stalkerPrivateUrlHelpers_normalizeRelativeAndMalformedBases', () {
      expect(player.stalkerResolvedBaseNormalization(), {
        "relativeResolvedUrl": "http://provider.test/path/stream.m3u8",
        "absoluteResolvedUrl": "https://cdn.test/stream.m3u8",
        "malformedBasePreservesResolved": "stream.m3u8",
        "malformedResolvedPreserved": "bad url",
        "blankCommandPrefix": "",
        "commandPrefix": "ffmpeg",
        "commandUrl": "http://stream.test",
        "nullCommandUrl": ""
});
    });

    test('stalkerPrivateHelpers_buildCreateLinkParametersForLiveAndSeries', () {
      expect(player.stalkerCreateLinkParameters(), {
        "seriesType": "vod",
        "seriesId": "7:2",
        "action": "create_link",
        "javascriptRequestSuffix": "-xml",
        "liveType": "itv",
        "liveSeriesId": ""
});
    });

    test('stalkerPrivateHelpers_deduplicateLiveCommandsAndRescueCandidates', () {
      expect(player.liveCommandCandidatesAndRecovery(), {
        "deduplicatedCandidates": [
                "one",
                "two"
        ],
        "recoveredResolvedUrl": "http://stream.test/live?stream=7",
        "unchangedResolvedUrl": "url"
});
    });

    test('sanitizeAndEncodeUrl_encodesInvalidCharacters', () {
      expect(player.sanitizePlaybackUrl(), {
        "bracketsEncoded": "http://host/path?ads.deviceid=%5BDEVICE_ID%5D&coppa=0",
        "spacesAndAtEncoded": "http://host/path?q=hello+world&filter=a%40b",
        "partialEncodingNormalized": "http://host/path?data=%5B1%2C2%5D&q=test",
        "userUrlEncoded": "https://cdn-uw2-prod.tsv2.amagi.tv/linear/amg01605-ndtvconvergence-ndtvindia-lgin/playlist.m3u8?ads.deviceid=%5BDEVICE_ID%5D&ads.ifa=%5BIFA%5D&coppa=0",
        "noQueryUnchanged": "http://host/path"
});
    });

    test('buildDrmBrowserPlaybackUrl_usesLoopbackOriginForBrowserEme', () {
      expect(player.drmBrowserPlaybackLoopbackUrl(), {
        "urlStartsWithLoopbackLaunch": true,
        "playerOnlyFlag": true,
        "webPlayerVersionMatchesConstant": true
});
    });

  });
}
