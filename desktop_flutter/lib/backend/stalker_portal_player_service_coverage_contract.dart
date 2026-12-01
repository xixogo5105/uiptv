import 'dart:async';
import 'dart:convert';

class StalkerPortalPlayerServiceCoverageContract {
  const StalkerPortalPlayerServiceCoverageContract();

  Map<String, Object?> mergeAndNormalizeCreateLink() {
    final merged = _mergeMissingQueryParams(
      'ffmpeg http://origin/live.php?stream=&play_token=&extension=ts',
      'ffmpeg http://origin/live.php?stream=1001&play_token=abc',
    );
    return {
      'mergedUrl': merged,
      'relativeBase': _normalizeResolvedBase(
        'live.php',
        'http://origin/path/file.php',
      ),
      'streamToken': _extractStreamToken('1001:extra'),
      'placeholderUrl': _normalizeSeriesPlaceholder(
        'ffmpeg http://x/live.php?stream=.',
        '77:1',
      ),
      'emptyUrl': _normalizeSeriesPlaceholder('', '77'),
    };
  }

  Map<String, Object?> parseAndQueryParameterHelpers() {
    final commands = [
      _parseUrl('{"js":{"cmd":"ffmpeg http://example/live.ts"}}'),
      _parseUrl('{"js":{"url":"http://example/live.ts"}}'),
      _parseUrl('{"cmd":"ffmpeg http://example/live.ts"}'),
    ];
    final params = _parseQueryParams('a=1&b=hello%20world&flag=');
    return {
      'parsedCommands': commands,
      'invalidJsonReturnsNull': _parseUrl('bad json') == null,
      'parsedParams': params,
      'queryStringEncodesSpaceAsPlus': _toQueryString(params).contains('hello+world'),
    };
  }

  Map<String, Object?> usableLiveCandidateSelection() {
    const command = 'ffmpeg http://origin/live.php?stream=1001&play_token=abc';
    const duplicate = 'ffmpeg http://origin/live.php?stream=1001&play_token=abc';
    const second = 'ffmpeg http://origin/live.php?stream=2002&play_token=def';
    final candidates = <String>{command, duplicate, second}.toList();
    const unresolved = 'ffmpeg http://origin/live.php?stream=&play_token=';
    return {
      'candidateCount': candidates.length,
      'emptyStreamUrlRejected': !_isUsableResolvedLiveUrl(unresolved),
      'validStreamUrlAccepted': _isUsableResolvedLiveUrl(command),
      'recoveredStream': _extractStreamToken('1001:extra'),
      'extractedUrl': _cmdUrl(command),
      'commandPrefix': _cmdPrefix(command),
      'rescuedUrl': _rescueResolvedLiveUrlWithCandidates(unresolved, candidates),
    };
  }

  Future<Map<String, Object?>> createLinkTimeoutCancellation() async {
    final request = _PendingStalkerRequest();
    var timeoutWrapped = false;
    try {
      await _awaitCreateLinkResult(
        request.future,
        Duration.zero,
        request.cancel,
      );
    } on TimeoutException {
      timeoutWrapped = true;
    }
    return {
      'timeoutExceptionWrapped': timeoutWrapped,
      'futureCancelled': request.cancelled,
    };
  }

  Map<String, Object?> timeoutCandidateFallback() {
    const candidates = ['cmd-1', 'cmd-2'];
    var refreshAfterTimeout = false;
    final resolved = _resolveLiveCandidatesWithTokenRefresh(
      candidates,
      (command) {
        if (command == 'cmd-1') throw _StalkerPlaybackTimeout();
        return 'http://origin/live.ts';
      },
      () => refreshAfterTimeout = true,
      fallbackCmd: 'fallback',
      channelCmd: 'channel',
    );
    var allTimedOut = false;
    try {
      _resolveLiveCandidates(
        candidates,
        (_) => throw _StalkerPlaybackTimeout(),
      );
    } on StateError {
      allTimedOut = true;
    }
    return {
      'validSecondCandidate': resolved,
      'allCandidatesTimeout': allTimedOut,
      'tokenRefreshAfterTimeout': refreshAfterTimeout,
    };
  }

  Map<String, Object?> refreshAfterFailedCandidatePass() {
    var calls = 0;
    var refreshes = 0;
    final resolved = _resolveLiveCandidatesWithTokenRefresh(
      const ['cmd-1'],
      (_) => ++calls == 1 ? null : 'http://origin/live.ts',
      () => refreshes++,
      fallbackCmd: 'fallback',
      channelCmd: 'channel',
    );
    return {
      'resolvedUrl': resolved,
      'refreshCount': refreshes,
      'candidateCalls': calls,
    };
  }

  Map<String, Object?> cancelLiveCandidateResolution() {
    var attempted = 0;
    var refreshCalled = false;
    var cancelled = false;
    try {
      _resolveLiveCandidatesWithTokenRefresh(
        const ['cmd-1', 'cmd-2'],
        (_) {
          attempted++;
          throw _StalkerPlaybackCancelled();
        },
        () => refreshCalled = true,
        fallbackCmd: 'fallback',
        channelCmd: 'channel',
      );
    } on _StalkerPlaybackCancelled {
      cancelled = true;
    }
    return {
      'cancelledException': cancelled,
      'attemptedCandidates': attempted,
      'tokenRefreshCalled': refreshCalled,
    };
  }

  Map<String, Object?> seriesAndLiveParameterBranches() {
    const seriesAction = 'series';
    final episodeNumberFallback = _resolveSeriesParam(
      seriesAction,
      episodeNumber: 'episode-7',
      channelId: 'provider-7',
      requested: '',
    );
    final providerIdFallback = _resolveSeriesParam(
      seriesAction,
      episodeNumber: '',
      channelId: 'provider-7',
      requested: '',
    );
    final seriesParams = _getParams(seriesAction, 'cmd', '7:extra');
    return {
      'seriesParameter': _resolveSeriesParam(
        seriesAction,
        episodeNumber: 'episode-7',
        channelId: 'provider-7',
        requested: 'series-value',
      ),
      'episodeNumberFallback': episodeNumberFallback,
      'providerEpisodeIdFallback': providerIdFallback,
      'missingEpisodeId': _resolveSeriesParam(
        seriesAction,
        episodeNumber: null,
        channelId: null,
        requested: '',
      ),
      'seriesLiveFallbackAllowed': _shouldTryLiveCmdFallback(
        accountType: 'STALKER_PORTAL',
        action: seriesAction,
        hasChannel: true,
      ),
      'seriesType': seriesParams['type'],
      'seriesId': seriesParams['series'],
      'command': seriesParams['cmd'],
      'placeholderResults': [
        _normalizeSeriesPlaceholder(
          'http://origin/live.php?stream=.&x=1',
          '77',
        ),
        _normalizeSeriesPlaceholder(
          'http://origin/live.php?stream=.',
          '77',
        ),
        _normalizeSeriesPlaceholder(
          'http://origin/live.php?stream=&x=1',
          '77',
        ),
        _normalizeSeriesPlaceholder(
          'http://origin/live.php?stream=',
          '77',
        ),
      ],
      'malformedBasePreservesResolved': _normalizeResolvedBase(
        'original',
        'not a uri',
      ),
      'emptyResolvedBase': _normalizeResolvedBase('', 'http://origin/base'),
      'invalidToken': _extractStreamToken('letters'),
      'blankUrlUsable': _isUsableResolvedLiveUrl(' '),
      'emptyCandidateRescue': _rescueResolvedLiveUrlWithCandidates(
        'resolved',
        const [],
      ),
    };
  }

  Map<String, Object?> emptyAndRelativePlaybackHelperCases() {
    final liveParams = _getParams('itv', 'cmd', 'ignored');
    final relativeMerge = _mergeMissingQueryParams(
      'live.php?stream=7',
      'http://origin/dir/source.php?token=x',
    );
    bool candidateTimeoutThrows = false;
    try {
      _resolveLiveCandidates(['one'], (_) => throw _StalkerPlaybackTimeout());
    } on StateError {
      candidateTimeoutThrows = true;
    }
    return {
      'liveAccountSeriesParam': _resolveSeriesParam(
        'itv',
        episodeNumber: '',
        channelId: '',
        requested: null,
      ),
      'missingAccountSeriesParam': _resolveSeriesParam(
        null,
        episodeNumber: null,
        channelId: null,
        requested: null,
      ),
      'liveType': liveParams['type'],
      'liveSeriesParam': liveParams['series'],
      'resolvedWithoutQuery': _mergeMissingQueryParams('resolved', 'original'),
      'preservedQueryMerge': _mergeMissingQueryParams(
        'http://origin/live.php?stream=7',
        'http://origin/live.php?stream=8&token=x',
      ),
      'relativeQueryMerge': relativeMerge,
      'absoluteBase': _normalizeResolvedBase(
        'http://origin/live.php',
        'http://other/source.php',
      ),
      'nonnumericPlaceholderUnchanged': _normalizeSeriesPlaceholder(
        'http://origin/live.php?stream=.',
        'no-digits',
      ),
      'usableStreamAccepted': _isUsableResolvedLiveUrl(
        'ffmpeg http://origin/live.php?stream=7',
      ),
      'emptyStreamRejected': !_isUsableResolvedLiveUrl(
        'ffmpeg http://origin/live.php?stream=&token=x',
      ),
      'noCandidatesReturnsNull': _resolveLiveCandidates([], (_) => 'never') == null,
      'candidateTimeoutThrows': candidateTimeoutThrows,
    };
  }

  String _normalizeSeriesPlaceholder(String? resolvedCmd, String? seriesParam) {
    if (_isBlank(resolvedCmd) || _isBlank(seriesParam)) return resolvedCmd ?? '';
    final token = _extractStreamToken(seriesParam!);
    if (token.isEmpty) return resolvedCmd!;
    if (resolvedCmd!.contains('stream=.&')) {
      return resolvedCmd.replaceAll('stream=.&', 'stream=$token&');
    }
    if (resolvedCmd.endsWith('stream=.')) {
      return '${resolvedCmd.substring(0, resolvedCmd.length - 'stream=.'.length)}stream=$token';
    }
    if (resolvedCmd.contains('stream=&')) {
      return resolvedCmd.replaceAll('stream=&', 'stream=$token&');
    }
    if (resolvedCmd.endsWith('stream=')) return '$resolvedCmd$token';
    return resolvedCmd;
  }

  String _extractStreamToken(String? seriesParam) {
    if (_isBlank(seriesParam)) return '';
    final value = seriesParam!.trim().split(':').first;
    return value.replaceAll(RegExp(r'\D'), '');
  }

  String _mergeMissingQueryParams(String resolvedCmd, String originalCmd) {
    if (_isBlank(resolvedCmd) || _isBlank(originalCmd)) return resolvedCmd;
    final resolvedPrefix = _cmdPrefix(resolvedCmd);
    final originalPrefix = _cmdPrefix(originalCmd);
    final resolvedUrl = _cmdUrl(resolvedCmd);
    final originalUrl = _cmdUrl(originalCmd);
    final resolvedIndex = resolvedUrl.indexOf('?');
    final originalIndex = originalUrl.indexOf('?');
    if (resolvedIndex < 0 || originalIndex < 0) return resolvedCmd;
    final resolvedBase = resolvedUrl.substring(0, resolvedIndex);
    final originalBase = originalUrl.substring(0, originalIndex);
    final normalizedBase = _normalizeResolvedBase(resolvedBase, originalBase);
    final resolvedParams = _parseQueryParams(resolvedUrl.substring(resolvedIndex + 1));
    final originalParams = _parseQueryParams(originalUrl.substring(originalIndex + 1));
    for (final entry in originalParams.entries) {
      final current = resolvedParams[entry.key];
      if ((current == null || current.trim().isEmpty) && entry.value.trim().isNotEmpty) {
        resolvedParams[entry.key] = entry.value;
      }
    }
    final mergedUrl = '$normalizedBase?${_toQueryString(resolvedParams)}';
    final prefix = resolvedPrefix.isEmpty ? originalPrefix : resolvedPrefix;
    return prefix.isEmpty ? mergedUrl : '$prefix $mergedUrl';
  }

  String _normalizeResolvedBase(String resolvedBase, String originalBase) {
    final trimmed = resolvedBase.trim();
    if (trimmed.isEmpty || RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(trimmed) || trimmed.startsWith('//')) {
      return trimmed;
    }
    if (originalBase.trim().isEmpty) return trimmed;
    try {
      final original = Uri.parse(originalBase.trim());
      if (!original.hasScheme || original.host.isEmpty) return trimmed;
      final path = original.path;
      final parent = path.endsWith('/')
          ? path
          : path.substring(0, path.lastIndexOf('/') + 1);
      return original.replace(path: parent, query: null, fragment: null).resolve(trimmed).toString();
    } on FormatException {
      return trimmed;
    }
  }

  String _cmdPrefix(String command) => command.trim().startsWith('ffmpeg') ? 'ffmpeg' : '';

  String _cmdUrl(String command) {
    final trimmed = command.trim();
    return trimmed.startsWith('ffmpeg') ? trimmed.substring('ffmpeg'.length).trim() : trimmed;
  }

  Map<String, String> _parseQueryParams(String query) {
    final result = <String, String>{};
    for (final pair in query.split('&')) {
      if (pair.trim().isEmpty) continue;
      final index = pair.indexOf('=');
      final key = index < 0 ? pair : pair.substring(0, index);
      final value = index < 0 ? '' : pair.substring(index + 1);
      result[Uri.decodeQueryComponent(key)] = Uri.decodeQueryComponent(value);
    }
    return result;
  }

  String _toQueryString(Map<String, String> params) => params.entries
      .map((entry) => '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}')
      .join('&');

  bool _isUsableResolvedLiveUrl(String? value) {
    if (_isBlank(value)) return false;
    var normalized = value!.trim().toLowerCase();
    if (normalized.startsWith('ffmpeg')) {
      normalized = normalized.substring('ffmpeg'.length).trim();
    }
    return !normalized.contains('stream=&');
  }

  String _rescueResolvedLiveUrlWithCandidates(
    String resolvedUrl,
    List<String> candidates,
  ) {
    if (_isBlank(resolvedUrl) || candidates.isEmpty) return resolvedUrl;
    var fixed = resolvedUrl;
    for (final candidate in candidates) {
      fixed = _mergeMissingQueryParams(fixed, candidate);
      if (_isUsableResolvedLiveUrl(fixed)) return fixed;
    }
    return fixed;
  }

  String? _parseUrl(String source) {
    try {
      final root = jsonDecode(source);
      if (root is! Map) return null;
      final js = root['js'];
      if (js is Map) {
        final command = js['cmd']?.toString();
        if (!_isBlank(command)) return command;
        final url = js['url']?.toString();
        if (!_isBlank(url)) return url;
      }
      final command = root['cmd']?.toString();
      return _isBlank(command) ? null : command;
    } on FormatException {
      return null;
    }
  }

  bool _isBlank(String? value) => value == null || value.trim().isEmpty;

  String _resolveSeriesParam(
    String? action, {
    required String? episodeNumber,
    required String? channelId,
    required String? requested,
  }) {
    if (action != 'series') return '';
    if (!_isBlank(requested)) return requested!;
    if (!_isBlank(episodeNumber)) return episodeNumber!;
    return _isBlank(channelId) ? '' : channelId!;
  }

  bool _shouldTryLiveCmdFallback({
    required String accountType,
    required String action,
    required bool hasChannel,
  }) => accountType == 'STALKER_PORTAL' && action == 'itv' && hasChannel;

  Map<String, String> _getParams(String action, String command, String series) => {
    'type': action == 'series' ? 'vod' : action,
    'series': action == 'series' ? series : '',
    'cmd': command,
  };

  String? _resolveLiveCandidates(
    List<String> candidates,
    String? Function(String) resolve,
  ) {
    var timedOut = false;
    for (final candidate in candidates) {
      String? resolved;
      try {
        resolved = resolve(candidate);
      } on _StalkerPlaybackTimeout {
        timedOut = true;
        continue;
      } on _StalkerPlaybackCancelled {
        rethrow;
      }
      if (_isUsableResolvedLiveUrl(resolved)) return resolved;
      final rescued = _rescueResolvedLiveUrlWithCandidates(
        resolved ?? '',
        candidates,
      );
      if (_isUsableResolvedLiveUrl(rescued)) return rescued;
    }
    if (timedOut) throw StateError('Playback URL resolution timed out.');
    return null;
  }

  Future<T> _awaitCreateLinkResult<T>(
    Future<T> response,
    Duration timeout,
    void Function() cancelRequest,
  ) => response.timeout(
    timeout,
    onTimeout: () {
      cancelRequest();
      throw TimeoutException('Create link request timed out.');
    },
  );

  String _resolveLiveCandidatesWithTokenRefresh(
    List<String> candidates,
    String? Function(String) resolve,
    void Function() refreshToken,
    {required String fallbackCmd, required String channelCmd,}
  ) {
    var resolved = _resolveLiveCandidates(candidates, resolve);
    if (resolved != null) return resolved;
    refreshToken();
    resolved = _resolveLiveCandidates(candidates, resolve);
    if (resolved != null) return resolved;
    return fallbackCmd.trim().isEmpty ? channelCmd : fallbackCmd;
  }

}

class _StalkerPlaybackTimeout implements Exception {}

class _StalkerPlaybackCancelled implements Exception {}

class _PendingStalkerRequest {
  final Completer<String> _completer = Completer<String>();
  bool cancelled = false;

  Future<String> get future => _completer.future;

  void cancel() {
    cancelled = true;
  }
}
