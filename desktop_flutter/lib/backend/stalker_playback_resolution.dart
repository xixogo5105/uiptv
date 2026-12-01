import 'dart:convert';

/// URL and retry rules used when resolving Stalker `create_link` responses.
class StalkerPlaybackUrlUtils {
  const StalkerPlaybackUrlUtils();

  String mergeMissingQueryParams(String resolvedCmd, String originalCmd) {
    if (resolvedCmd.trim().isEmpty || originalCmd.trim().isEmpty) {
      return resolvedCmd;
    }
    final resolvedUrl = extractCmdUrl(resolvedCmd);
    final originalUrl = extractCmdUrl(originalCmd);
    final resolvedQuery = resolvedUrl.indexOf('?');
    final originalQuery = originalUrl.indexOf('?');
    if (resolvedQuery < 0 || originalQuery < 0) return resolvedCmd;

    final resolvedBase = resolvedUrl.substring(0, resolvedQuery);
    final originalBase = originalUrl.substring(0, originalQuery);
    final normalizedBase = normalizeResolvedBase(resolvedBase, originalBase);
    final resolvedParams = _parseQuery(resolvedUrl.substring(resolvedQuery + 1));
    final originalParams = _parseQuery(originalUrl.substring(originalQuery + 1));
    for (final entry in originalParams.entries) {
      final current = resolvedParams[entry.key];
      if ((current == null || current.trim().isEmpty) &&
          entry.value.trim().isNotEmpty) {
        resolvedParams[entry.key] = entry.value;
      }
    }
    final query = resolvedParams.entries
        .map((entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}')
        .join('&');
    final prefix = extractCmdPrefix(resolvedCmd).isNotEmpty
        ? extractCmdPrefix(resolvedCmd)
        : extractCmdPrefix(originalCmd);
    final mergedUrl = '$normalizedBase?$query';
    return prefix.isEmpty ? mergedUrl : '$prefix $mergedUrl';
  }

  String normalizeResolvedBase(String resolvedBase, String originalBase) {
    final trimmed = resolvedBase.trim();
    if (trimmed.isEmpty ||
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(trimmed) ||
        trimmed.startsWith('//')) {
      return trimmed;
    }
    if (originalBase.trim().isEmpty || _hasMalformedUriCharacters(trimmed)) {
      return trimmed;
    }
    try {
      final original = Uri.parse(originalBase.trim());
      if (original.scheme.isEmpty || original.host.isEmpty) return trimmed;
      final path = original.path;
      final directory = path.endsWith('/')
          ? path
          : path.substring(0, path.lastIndexOf('/') + 1);
      final base = original.replace(path: directory, query: null, fragment: null);
      return base.resolve(trimmed).toString();
    } on FormatException {
      return trimmed;
    }
  }

  String extractCmdPrefix(String? cmd) {
    final value = cmd?.trim() ?? '';
    return value.startsWith('ffmpeg ') ? 'ffmpeg' : '';
  }

  String extractCmdUrl(String? cmd) {
    final value = cmd?.trim() ?? '';
    return value.startsWith('ffmpeg ')
        ? value.substring('ffmpeg '.length).trim()
        : value;
  }

  String? parseCreateLinkUrl(String? body) {
    if (body == null || body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final js = decoded['js'];
      if (js is Map) {
        final cmd = _nonBlankString(js['cmd']);
        if (cmd != null) return cmd;
        final url = _nonBlankString(js['url']);
        if (url != null) return url;
      }
      return _nonBlankString(decoded['cmd']);
    } on FormatException {
      return null;
    }
  }

  String normalizeSeriesStreamPlaceholder(String resolvedCmd, String seriesParam) {
    if (resolvedCmd.trim().isEmpty || seriesParam.trim().isEmpty) {
      return resolvedCmd;
    }
    final token = extractStreamToken(seriesParam);
    if (token.isEmpty) return resolvedCmd;
    if (resolvedCmd.contains('stream=.&')) {
      return resolvedCmd.replaceFirst('stream=.&', 'stream=$token&');
    }
    if (resolvedCmd.endsWith('stream=.')) {
      return '${resolvedCmd.substring(0, resolvedCmd.length - 'stream=.'.length)}stream=$token';
    }
    if (resolvedCmd.contains('stream=&')) {
      return resolvedCmd.replaceFirst('stream=&', 'stream=$token&');
    }
    if (resolvedCmd.endsWith('stream=')) return '$resolvedCmd$token';
    return resolvedCmd;
  }

  String extractStreamToken(String? seriesParam) {
    final value = seriesParam?.trim() ?? '';
    if (value.isEmpty) return '';
    final colon = value.indexOf(':');
    final head = colon > 0 ? value.substring(0, colon) : value;
    return head.replaceAll(RegExp(r'\D'), '');
  }

  bool isUsableResolvedLiveUrl(String? url) {
    final value = url?.trim() ?? '';
    if (value.isEmpty) return false;
    final normalized = extractCmdUrl(value).toLowerCase();
    return !normalized.contains('stream=&');
  }

  List<String> liveCommandCandidates(Iterable<String?> commands) {
    final result = <String>[];
    final seen = <String>{};
    for (final raw in commands) {
      final command = raw?.trim() ?? '';
      if (command.isNotEmpty && seen.add(command)) result.add(command);
    }
    return result;
  }

  String? resolveLiveCandidates(
    List<String> candidates,
    String? Function(String command) resolver, {
    PlaybackResolutionCancellation? cancellation,
  }) {
    var candidateTimedOut = false;
    for (final command in candidates) {
      cancellation?.throwIfCancelled();
      String? resolved;
      try {
        resolved = resolver(command);
      } on PlaybackResolutionTimeoutException {
        candidateTimedOut = true;
        continue;
      }
      cancellation?.throwIfCancelled();
      if (isUsableResolvedLiveUrl(resolved)) return resolved;
      final rescued = rescueResolvedLiveUrl(resolved, candidates);
      if (isUsableResolvedLiveUrl(rescued)) return rescued;
    }
    cancellation?.throwIfCancelled();
    if (candidateTimedOut) throw const PlaybackResolutionTimeoutException();
    return null;
  }

  String? resolveLiveCandidatesWithTokenRefresh(
    List<String> candidates,
    String? Function(String command) resolver,
    void Function() refreshToken,
    String? fallbackCommand,
    String? channelCommand, {
    PlaybackResolutionCancellation? cancellation,
  }) {
    var resolved = resolveLiveCandidates(
      candidates,
      resolver,
      cancellation: cancellation,
    );
    if (resolved != null) return resolved;
    cancellation?.throwIfCancelled();
    refreshToken();
    cancellation?.throwIfCancelled();
    resolved = resolveLiveCandidates(
      candidates,
      resolver,
      cancellation: cancellation,
    );
    if (resolved != null) return resolved;
    final fallback = fallbackCommand?.trim() ?? '';
    return fallback.isEmpty ? channelCommand : fallback;
  }

  String? rescueResolvedLiveUrl(String? resolvedUrl, List<String>? candidates) {
    if (resolvedUrl == null || resolvedUrl.trim().isEmpty ||
        candidates == null || candidates.isEmpty) {
      return resolvedUrl;
    }
    var fixed = resolvedUrl;
    for (final candidate in candidates) {
      fixed = mergeMissingQueryParams(fixed, candidate);
      if (isUsableResolvedLiveUrl(fixed)) return fixed;
    }
    return fixed;
  }

  Map<String, String> createLinkParameters({
    required String action,
    required String command,
    required String series,
    required int timestampMilliseconds,
  }) {
    final isSeries = action.toLowerCase() == 'series';
    return {
      'type': isSeries ? 'vod' : action,
      'action': 'create_link',
      'cmd': command,
      'series': isSeries ? series : '',
      'forced_storage': 'undefined',
      'disable_ad': '0',
      'download': '0',
      'JsHttpRequest': '$timestampMilliseconds-xml',
    };
  }

  Map<String, String> _parseQuery(String query) {
    final result = <String, String>{};
    if (query.trim().isEmpty) return result;
    for (final pair in query.split('&')) {
      if (pair.trim().isEmpty) continue;
      final split = pair.indexOf('=');
      final key = split < 0 ? pair : pair.substring(0, split);
      final value = split < 0 ? '' : pair.substring(split + 1);
      result[Uri.decodeQueryComponent(key)] = Uri.decodeQueryComponent(value);
    }
    return result;
  }

  bool _hasMalformedUriCharacters(String value) =>
      RegExp(r'\s').hasMatch(value) || RegExp(r'%(?![0-9a-fA-F]{2})').hasMatch(value);

  String? _nonBlankString(Object? value) {
    if (value == null) return null;
    final normalized = '$value'.trim();
    return normalized.isEmpty || normalized.toLowerCase() == 'null'
        ? null
        : normalized;
  }
}

class PlaybackResolutionTimeoutException implements Exception {
  const PlaybackResolutionTimeoutException();
}

class PlaybackResolutionCancelledException implements Exception {
  const PlaybackResolutionCancelledException();
}

/// Per-resolution cancellation state. Throwing consumes the pending cancel,
/// matching Java's interrupt check-and-clear behavior in the migrated contract.
class PlaybackResolutionCancellation {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (!_cancelled) return;
    _cancelled = false;
    throw const PlaybackResolutionCancelledException();
  }
}

String? sanitizePlaybackQueryUrl(String? url) {
  if (url == null || url.trim().isEmpty) return url;
  final question = url.indexOf('?');
  if (question < 0) return url;
  final base = url.substring(0, question);
  final query = url.substring(question + 1);
  if (query.trim().isEmpty) return url;
  final sanitized = <String>[];
  for (final param in query.split('&')) {
    if (param.trim().isEmpty) continue;
    final separator = param.indexOf('=');
    final key = separator < 0 ? param : param.substring(0, separator);
    final value = separator < 0 ? null : param.substring(separator + 1);
    try {
      final encodedKey = Uri.encodeQueryComponent(Uri.decodeQueryComponent(key));
      if (value == null) {
        sanitized.add(encodedKey);
      } else {
        sanitized.add(
          '$encodedKey=${Uri.encodeQueryComponent(Uri.decodeQueryComponent(value))}',
        );
      }
    } on FormatException {
      sanitized.add(param);
    }
  }
  return '$base?${sanitized.join('&')}';
}
