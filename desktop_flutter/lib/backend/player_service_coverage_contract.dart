import '../player/desktop_player_launcher.dart';
import 'stalker_playback_resolution.dart';

class PlayerServiceCoverageContract {
  const PlayerServiceCoverageContract();

  static const _urls = StalkerPlaybackUrlUtils();

  Map<String, Object?> mergeMissingQueryParameters() {
    const resolved =
        'ffmpeg http://example.com/play/live.php?mac=00:11:22:33:44:55&stream=&extension=ts&play_token=';
    const original =
        'ffmpeg http://example.com/play/live.php?mac=00:11:22:33:44:55&stream=1470604&extension=ts&play_token=abc';
    final merged = _urls.mergeMissingQueryParams(resolved, original);
    final query = Uri.parse(_urls.extractCmdUrl(merged)).queryParameters;
    return {'mergedStream': query['stream'], 'mergedToken': query['play_token']};
  }

  Map<String, Object?> preserveResolvedQueryParameters() {
    const resolved =
        'ffmpeg http://example.com/play/live.php?mac=00:11:22:33:44:55&stream=999&extension=ts&play_token=xyz';
    const original =
        'ffmpeg http://example.com/play/live.php?mac=00:11:22:33:44:55&stream=1470604&extension=ts&play_token=abc';
    final merged = _urls.mergeMissingQueryParams(resolved, original);
    final query = Uri.parse(_urls.extractCmdUrl(merged)).queryParameters;
    return {'resolvedStream': query['stream'], 'resolvedToken': query['play_token']};
  }

  Map<String, Object?> preserveResolvedWithoutQuery() {
    const resolved = 'ffmpeg http://example.com/play/live.php';
    const original = 'ffmpeg http://example.com/play/live.php?stream=1470604';
    return {
      'resolvedUrl': _urls.mergeMissingQueryParams(resolved, original),
    };
  }

  Map<String, Object?> skipTimedOutLiveCandidate() {
    var calls = 0;
    final resolved = _urls.resolveLiveCandidates(['first', 'second'], (command) {
      calls++;
      if (command == 'first') throw const PlaybackResolutionTimeoutException();
      return 'http://stream.test/live?stream=22';
    });
    return {'resolvedUrl': resolved, 'candidateCalls': calls};
  }

  Map<String, Object?> recoverStreamFromAlternateCandidate() {
    final resolved = _urls.resolveLiveCandidates(
      [
        'ffmpeg http://provider.test/live?stream=22',
        'http://provider.test/live?stream=33',
      ],
      (_) => 'ffmpeg http://provider.test/live?stream=&token=abc',
    );
    final query = Uri.parse(_urls.extractCmdUrl(resolved!)).queryParameters;
    return {'resolvedStream': query['stream'], 'resolvedToken': query['token']};
  }

  Map<String, Object?> allLiveCandidatesTimeout() {
    var threw = false;
    try {
      _urls.resolveLiveCandidates(['one', 'two'], (_) {
        throw const PlaybackResolutionTimeoutException();
      });
    } on PlaybackResolutionTimeoutException {
      threw = true;
    }
    return {'throwsPlaybackResolutionTimeout': threw};
  }

  Map<String, Object?> refreshLiveTokenOnce() {
    var calls = 0;
    var refreshes = 0;
    final resolved = _urls.resolveLiveCandidatesWithTokenRefresh(
      ['cmd'],
      (_) => ++calls == 2 ? 'http://stream.test/live?stream=1' : null,
      () => refreshes++,
      'fallback',
      'channel',
    );
    return {
      'resolvedUrl': resolved,
      'tokenRefreshCalls': refreshes,
      'candidateCalls': calls,
    };
  }

  Map<String, Object?> liveCandidateFinalFallback() {
    final fallback = _urls.resolveLiveCandidatesWithTokenRefresh(
      ['cmd'],
      (_) => null,
      () {},
      'fallback',
      'channel',
    );
    final channel = _urls.resolveLiveCandidatesWithTokenRefresh(
      ['cmd'],
      (_) => null,
      () {},
      '',
      'channel',
    );
    return {'fallbackCommand': fallback, 'originalChannelCommand': channel};
  }

  Map<String, Object?> liveResolutionCancellation() {
    final beforeRefresh = PlaybackResolutionCancellation()..cancel();
    var interruptedBefore = false;
    try {
      _urls.resolveLiveCandidatesWithTokenRefresh(
        ['cmd'],
        (_) => 'url',
        () {},
        'fallback',
        'channel',
        cancellation: beforeRefresh,
      );
    } on PlaybackResolutionCancelledException {
      interruptedBefore = true;
    }

    final afterRefresh = PlaybackResolutionCancellation();
    var interruptedAfter = false;
    try {
      _urls.resolveLiveCandidatesWithTokenRefresh(
        ['cmd'],
        (_) => null,
        afterRefresh.cancel,
        'fallback',
        'channel',
        cancellation: afterRefresh,
      );
    } on PlaybackResolutionCancelledException {
      interruptedAfter = true;
    }
    return {
      'interruptedBeforeRefreshThrowsCancelled': interruptedBefore,
      'interruptClearedAfterFirstCase': !beforeRefresh.isCancelled,
      'interruptedAfterRefreshThrowsCancelled': interruptedAfter,
      'interruptClearedAfterSecondCase': !afterRefresh.isCancelled,
    };
  }

  Map<String, Object?> stalkerPlaybackUrlHelperBranches() {
    const responseOne = '{"js":{"cmd":"http://stream.test/one"}}';
    const responseTwo = '{"js":{"url":"http://stream.test/two"}}';
    const responseThree = '{"cmd":"http://stream.test/three"}';
    final placeholder = _urls.normalizeSeriesStreamPlaceholder(
      'http://stream.test/live?stream=.&x=1',
      '123:2',
    );
    final emptyPlaceholder = _urls.normalizeSeriesStreamPlaceholder(
      'http://stream.test/live?stream=',
      '123:2',
    );
    return {
      'parsedJsonCommands': [
        _urls.parseCreateLinkUrl(responseOne),
        _urls.parseCreateLinkUrl(responseTwo),
        _urls.parseCreateLinkUrl(responseThree),
      ],
      'blankCommandReturnsNull':
          _urls.parseCreateLinkUrl('{"js":{"cmd":" "}}') == null,
      'malformedJsonReturnsNull': _urls.parseCreateLinkUrl('not-json') == null,
      'placeholderStreamFilled': placeholder,
      'emptyStreamFilled': emptyPlaceholder,
      'extractStreamToken': _urls.extractStreamToken('123:2'),
      'invalidStreamToken': _urls.extractStreamToken('abc'),
      'usableResolvedUrl': _urls.isUsableResolvedLiveUrl(
        'ffmpeg http://stream.test/live?stream=1',
      ),
      'emptyResolvedStreamRejected': !_urls.isUsableResolvedLiveUrl(
        'http://stream.test/live?stream=&x=1',
      ),
      'blankResolvedUrlRejected': !_urls.isUsableResolvedLiveUrl(' '),
    };
  }

  Map<String, Object?> stalkerResolvedBaseNormalization() => {
    'relativeResolvedUrl': _urls.normalizeResolvedBase(
      'stream.m3u8',
      'http://provider.test/path/live.php',
    ),
    'absoluteResolvedUrl': _urls.normalizeResolvedBase(
      'https://cdn.test/stream.m3u8',
      'http://provider.test/live.php',
    ),
    'malformedBasePreservesResolved': _urls.normalizeResolvedBase(
      'stream.m3u8',
      'relative-base',
    ),
    'malformedResolvedPreserved': _urls.normalizeResolvedBase(
      'bad url',
      'http://provider.test/live.php',
    ),
    'blankCommandPrefix': _urls.extractCmdPrefix(' '),
    'commandPrefix': _urls.extractCmdPrefix('ffmpeg http://stream.test'),
    'commandUrl': _urls.extractCmdUrl('ffmpeg http://stream.test'),
    'nullCommandUrl': _urls.extractCmdUrl(null),
  };

  Map<String, Object?> stalkerCreateLinkParameters() {
    final series = _urls.createLinkParameters(
      action: 'series',
      command: 'cmd',
      series: '7:2',
      timestampMilliseconds: 123,
    );
    final live = _urls.createLinkParameters(
      action: 'itv',
      command: 'cmd',
      series: 'ignored',
      timestampMilliseconds: 123,
    );
    return {
      'seriesType': series['type'],
      'seriesId': series['series'],
      'action': series['action'],
      'javascriptRequestSuffix': series['JsHttpRequest']!.substring(
        series['JsHttpRequest']!.indexOf('-'),
      ),
      'liveType': live['type'],
      'liveSeriesId': live['series'],
    };
  }

  Map<String, Object?> liveCommandCandidatesAndRecovery() {
    final candidates = _urls.liveCommandCandidates([
      'one',
      'one',
      ' ',
      'two',
    ]);
    return {
      'deduplicatedCandidates': candidates,
      'recoveredResolvedUrl': _urls.rescueResolvedLiveUrl(
        'http://stream.test/live?stream=',
        ['http://stream.test/live?stream=7'],
      ),
      'unchangedResolvedUrl': _urls.rescueResolvedLiveUrl('url', []),
    };
  }

  Map<String, Object?> sanitizePlaybackUrl() => {
    'bracketsEncoded': sanitizePlaybackQueryUrl(
      'http://host/path?ads.deviceid=[DEVICE_ID]&coppa=0',
    ),
    'spacesAndAtEncoded': sanitizePlaybackQueryUrl(
      'http://host/path?q=hello world&filter=a@b',
    ),
    'partialEncodingNormalized': sanitizePlaybackQueryUrl(
      'http://host/path?data=%5B1,2%5D&q=test',
    ),
    'userUrlEncoded': sanitizePlaybackQueryUrl(
      'https://cdn-uw2-prod.tsv2.amagi.tv/linear/amg01605-ndtvconvergence-ndtvindia-lgin/playlist.m3u8?ads.deviceid=[DEVICE_ID]&ads.ifa=[IFA]&coppa=0',
    ),
    'noQueryUnchanged': sanitizePlaybackQueryUrl('http://host/path'),
  };

  Map<String, Object?> drmBrowserPlaybackLoopbackUrl() {
    final uri = DesktopPlayerLauncher.channelBrowserUri(
      serverPort: 9090,
      accountId: '1439',
      categoryId: 'Sports',
      channelDbId: '',
      channelReference: 'Fancode 24/7 CH1',
      channelName: 'Fancode 1',
      channelLogo: '',
      mode: 'itv',
    );
    return {
      'urlStartsWithLoopbackLaunch': uri.toString().startsWith(
        'http://127.0.0.1:9090/index.html?launch=',
      ),
      'playerOnlyFlag': uri.queryParameters['playerOnly'] == '1',
      'webPlayerVersionMatchesConstant':
          uri.queryParameters['v'] == DesktopPlayerLauncher.webPlayerVersion,
    };
  }
}
