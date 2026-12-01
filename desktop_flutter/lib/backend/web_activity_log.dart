import 'dart:io';

typedef DesktopWebActivityListener = void Function(String entry);

class DesktopWebActivityLog {
  DesktopWebActivityLog({required this.logFilePath});

  static const _maxLines = 2000;
  static const _maxValueLength = 160;
  final String Function() logFilePath;
  final List<String> _entries = [];
  final Set<DesktopWebActivityListener> _listeners = {};

  void recordRequest(
    String? method,
    String? path,
    String? query,
    String? ip,
    int status,
    int durationMs, [
    String? resolvedDescription,
  ]) {
    final supplied = _safeValue(resolvedDescription);
    final action = supplied.isNotEmpty
        ? supplied
        : describeRequest(method, path, query);
    if (action.isEmpty) return;
    final now = DateTime.now();
    final timestamp =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    final safeIp = _safeValue(ip);
    final requestIp = safeIp.isEmpty ? 'unknown' : safeIp;
    final result =
        '$timestamp | IP $requestIp | $action | Result: '
        '${_describeResult(status)} | ${durationMs < 0 ? 0 : durationMs} ms';
    _appendEntry(result);
    for (final listener in _listeners.toList()) {
      try {
        listener(result);
      } catch (_) {
        // A listener must not prevent the activity entry from being recorded.
      }
    }
  }

  String describeRequest(String? method, String? path, String? query) {
    final normalizedPath = _normalizePath(path);
    if (_shouldIgnore(normalizedPath)) return '';
    final params = _queryToMap(query);
    final requestMethod = method?.trim().isNotEmpty == true
        ? method!.trim().toUpperCase()
        : 'GET';
    final action = _describePath(normalizedPath, params);
    if (requestMethod != 'GET' &&
        !action.startsWith('$requestMethod request')) {
      return '$requestMethod request - $action';
    }
    return action;
  }

  String describeBingeWatchPlaylist(
    String? episode,
    String? season,
    String? episodeNumber,
    int episodeCount,
  ) {
    final target = _episodeTarget(episode, season, episodeNumber);
    final count = episodeCount > 0
        ? ' containing $episodeCount '
              '${episodeCount == 1 ? 'episode' : 'episodes'}'
        : '';
    return 'Downloaded a binge-watch playlist'
        '${target.isNotEmpty ? ' starting with $target' : ''}$count';
  }

  String describeBingeWatchEpisode(
    String? episode,
    String? season,
    String? episodeNumber,
  ) {
    final target = _episodeTarget(episode, season, episodeNumber);
    return 'Played binge-watch episode${target.isNotEmpty ? ' $target' : ''}';
  }

  String describePublishedM3uEntry(
    String? entry,
    String? account,
    String? category,
  ) {
    final result = StringBuffer('Played published M3U entry');
    if (_isNotBlank(entry)) result.write(' "${_safeValue(entry)}"');
    if (_isNotBlank(account)) {
      result.write(' from account "${_safeValue(account)}"');
    }
    if (_isNotBlank(category)) {
      result.write(' in category "${_safeValue(category)}"');
    }
    return result.toString();
  }

  void clear() {
    _entries.clear();
    try {
      File(logFilePath()).deleteSync();
    } on FileSystemException {
      // Missing or unavailable log files do not prevent clearing memory.
    }
  }

  String readAllText() {
    if (_entries.isNotEmpty) return '${_entries.join('\n')}\n';
    try {
      final file = File(logFilePath());
      return file.existsSync() ? file.readAsStringSync() : '';
    } on FileSystemException {
      return '';
    }
  }

  void registerListener(DesktopWebActivityListener? listener) {
    if (listener != null) _listeners.add(listener);
  }

  void unregisterListener(DesktopWebActivityListener? listener) {
    if (listener != null) _listeners.remove(listener);
  }

  void _appendEntry(String entry) {
    _entries.add(entry);
    final trimmed = _entries.length > _maxLines;
    if (trimmed) _entries.removeAt(0);
    try {
      final file = File(logFilePath());
      file.parent.createSync(recursive: true);
      if (trimmed) {
        file.writeAsStringSync('${_entries.join('\n')}\n');
      } else {
        file.writeAsStringSync('$entry\n', mode: FileMode.append, flush: true);
      }
    } on FileSystemException {
      // Activity logging is best effort and must not change HTTP behavior.
    }
  }

  String _describePath(String path, Map<String, String> params) {
    switch (path) {
      case '/':
      case '/index.html':
      case '/drm.html':
        return 'Opened the UIPTV web app';
      case '/playlist.m3u8':
        return 'Downloaded a playlist file: playlist.m3u8'
            '${_describePlaylistScope(params)}';
      case '/bookmarks.m3u8':
        return 'Downloaded the bookmarks M3U playlist';
      case '/iptv.m3u8':
      case '/iptv.m3u':
        return 'Accessed the published M3U playlist: ${_fileName(path)}';
      case '/bookmarkEntry.ts':
        return 'Played a local M3U playlist entry';
      case '/bingewatch.m3u8':
        return 'Downloaded a binge-watch playlist';
    }
    if (path.startsWith('/player')) return _describePlayer(path, params);
    if (path.startsWith('/bingwatch')) {
      return 'Opened a binge-watch episode stream';
    }
    if (path.startsWith('/proxy-stream')) {
      return 'Streamed media through the web player'
          '${_sourceSummary(params['src'])}';
    }
    final remote = _describeRemoteSync(path);
    if (remote.isNotEmpty) return remote;
    final appData = _describeAppData(path);
    if (appData.isNotEmpty) return appData;
    return 'Opened $path';
  }

  String _describePlayer(String path, Map<String, String> params) {
    final name = _safeValue(params['name']);
    final target = name.isNotEmpty ? ' "$name"' : '';
    final mode =
        _firstNonBlank(params['mode'], _modeFromPath(path)).toLowerCase();
    switch (mode) {
      case 'itv':
      case 'live':
        return 'Played live channel$target in the web player';
      case 'vod':
        return 'Played movie or video$target in the web player';
      case 'series':
        return 'Played series episode$target in the web player';
      default:
        return _isNotBlank(params['bookmarkId'])
            ? 'Played a bookmarked item in the web player'
            : 'Started web playback$target';
    }
  }

  String _describeRemoteSync(String path) {
    if (path.startsWith('/remote-sync/download')) {
      return 'Downloaded a remote sync database snapshot';
    }
    if (path.startsWith('/remote-sync/upload')) {
      return 'Uploaded a remote sync database snapshot';
    }
    if (path.startsWith('/remote-sync/request')) {
      return 'Requested remote sync access';
    }
    if (path.startsWith('/remote-sync/status')) {
      return 'Checked remote sync status';
    }
    if (path.startsWith('/remote-sync/complete')) {
      return 'Completed a remote sync session';
    }
    return '';
  }

  String _describeAppData(String path) {
    if (path.startsWith('/accounts')) return 'Loaded accounts in the web app';
    if (path.startsWith('/categories')) {
      return 'Loaded categories in the web app';
    }
    if (path.startsWith('/channels')) return 'Loaded channels in the web app';
    if (path.startsWith('/seriesEpisodes')) {
      return 'Loaded series episodes in the web app';
    }
    if (path.startsWith('/seriesDetails')) {
      return 'Loaded series details in the web app';
    }
    if (path.startsWith('/vodDetails')) {
      return 'Loaded movie details in the web app';
    }
    if (path.startsWith('/watchingNow')) {
      return 'Updated the watching-now list in the web app';
    }
    if (path.startsWith('/bookmarks')) return 'Used bookmarks in the web app';
    if (path.startsWith('/config')) return 'Loaded web app configuration';
    return '';
  }

  String _describePlaylistScope(Map<String, String> params) {
    if (_isNotBlank(params['channelId'])) return ' for one channel';
    if (_isNotBlank(params['categoryId'])) return ' for one category';
    if (_isNotBlank(params['accountId'])) return ' for one account';
    return '';
  }

  String _sourceSummary(String? source) {
    if (!_isNotBlank(source)) return '';
    try {
      final uri = Uri.parse(source!);
      final host = uri.host;
      final file = _fileName(uri.path);
      if (host.isNotEmpty && file.isNotEmpty) {
        return ' from ${_safeValue('$host/$file')}';
      }
      if (host.isNotEmpty) return ' from ${_safeValue(host)}';
    } on FormatException {
      // A relative or malformed source falls back to its final path segment.
    }
    return ' from ${_safeValue(_fileName(source!))}';
  }

  String _episodeTarget(String? episode, String? season, String? number) {
    final details = <String>[];
    if (_isNotBlank(season)) details.add('Season ${_safeValue(season)}');
    if (_isNotBlank(number)) details.add('Episode ${_safeValue(number)}');
    if (_isNotBlank(episode)) {
      final name = '"${_safeValue(episode)}"';
      return details.isEmpty ? name : '$name (${details.join(', ')})';
    }
    return details.join(', ');
  }

  Map<String, String> _queryToMap(String? query) {
    if (!_isNotBlank(query)) return {};
    final values = <String, String>{};
    for (final item in query!.split('&')) {
      if (item.trim().isEmpty) continue;
      final separator = item.indexOf('=');
      final key = _decode(separator < 0 ? item : item.substring(0, separator));
      final value = separator < 0 ? '' : _decode(item.substring(separator + 1));
      values[key] = value;
    }
    return values;
  }

  String _decode(String value) {
    try {
      return Uri.decodeQueryComponent(value);
    } on FormatException {
      return value;
    }
  }

  String _fileName(String path) {
    final query = path.indexOf('?');
    final clean = query < 0 ? path : path.substring(0, query);
    final slash = clean.lastIndexOf('/');
    return _safeValue(_decode(slash < 0 ? clean : clean.substring(slash + 1)));
  }

  String _modeFromPath(String path) {
    if (path.endsWith('/live')) return 'live';
    if (path.endsWith('/vod')) return 'vod';
    if (path.endsWith('/series') || path.endsWith('/bingewatch')) {
      return 'series';
    }
    return '';
  }

  String _normalizePath(String? path) {
    if (!_isNotBlank(path)) return '/';
    final value = path!.trim();
    return value.startsWith('/') ? value : '/$value';
  }

  bool _shouldIgnore(String path) =>
      path.startsWith('/css') ||
      path.startsWith('/javascript') ||
      path.startsWith('/js') ||
      path == '/icon.ico' ||
      path == '/manifest.json' ||
      path == '/sw.js';

  String _firstNonBlank(String? first, String second) =>
      _isNotBlank(first) ? first!.trim() : second;

  bool _isNotBlank(String? value) => value != null && value.trim().isNotEmpty;

  String _safeValue(String? value) {
    if (value == null) return '';
    final normalized = String.fromCharCodes(
      value.runes.map((rune) => rune < 0x20 || rune == 0x7f ? 0x20 : rune),
    ).trim();
    return normalized.length <= _maxValueLength
        ? normalized
        : '${normalized.substring(0, _maxValueLength)}...';
  }

  String _describeResult(int status) {
    if (status >= 200 && status < 300) return 'completed';
    if (status >= 300 && status < 400) return 'redirected';
    if (status == 404) return 'not found';
    if (status >= 400 && status < 500) return 'rejected ($status)';
    if (status >= 500) return 'failed ($status)';
    return 'unknown';
  }
}
