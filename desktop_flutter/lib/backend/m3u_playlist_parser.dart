import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Parses local and remote M3U playlists into channel or category entries.
class M3uPlaylistParser {
  const M3uPlaylistParser();

  /// Parses an already-read playlist without opening a file or making a request.
  List<M3uPlaylistEntry> parseContent(String content) =>
      _parseChannelContent(content);

  /// Streams entries from already-read content without persisting a cache.
  Stream<M3uPlaylistEntry> streamContent(String content) async* {
    for (final entry in _parseChannelLines(content.split(RegExp(r'\r?\n')))) {
      yield entry;
    }
  }

  /// Extracts playlist categories from already-read content.
  List<M3uPlaylistEntry> parseCategoryContent(String content) =>
      _parseCategoryContent(content);

  Future<List<M3uPlaylistEntry>> parseChannels(
    String? source, {
    http.Client? client,
  }) async {
    if (source == null || source.trim().isEmpty) return const [];
    return streamChannels(source, client: client).toList();
  }

  Future<List<M3uPlaylistEntry>> parseCategories(
    String source, {
    http.Client? client,
  }) async {
    final parser = _M3uCategoryParser();
    await for (final line in _readSourceLines(source, client: client)) {
      parser.addLine(line);
    }
    return parser.finish();
  }

  Stream<M3uPlaylistEntry> streamChannels(
    String source, {
    http.Client? client,
  }) async* {
    final parser = _M3uChannelParser();
    await for (final line in _readSourceLines(source, client: client)) {
      for (final entry in parser.addLine(line)) {
        yield entry;
      }
    }
  }

  Stream<String> _readSourceLines(String source, {http.Client? client}) async* {
    final normalized = source.trim();
    final uri = Uri.tryParse(normalized);
    final scheme = uri?.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https') {
      final ownedClient = client == null ? http.Client() : null;
      try {
        final request = http.Request('GET', uri!)
          ..headers['User-Agent'] = 'UIPTV';
        final response = await (client ?? ownedClient!).send(request);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException(
            'M3U playlist request failed with HTTP ${response.statusCode}',
            uri: uri,
          );
        }
        yield* response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter());
      } catch (error) {
        if (error is IOException) rethrow;
        throw HttpException(
          'Unable to parse M3U playlist from URL: $error',
          uri: uri,
        );
      } finally {
        ownedClient?.close();
      }
      return;
    }

    try {
      final file = scheme == 'file' ? File.fromUri(uri!) : File(normalized);
      yield* file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
    } on FileSystemException catch (error) {
      throw FileSystemException(
        'Unable to parse M3U playlist from file: ${error.message}',
        normalized,
        error.osError,
      );
    } on FormatException catch (error) {
      throw FileSystemException(
        'Unable to parse M3U playlist: $error',
        normalized,
      );
    }
  }

  List<M3uPlaylistEntry> _parseChannelContent(String content) {
    return _parseChannelLines(content.split(RegExp(r'\r?\n'))).toList();
  }

  Iterable<M3uPlaylistEntry> _parseChannelLines(Iterable<String> lines) sync* {
    final parser = _M3uChannelParser();
    for (final line in lines) {
      yield* parser.addLine(line);
    }
  }

  List<M3uPlaylistEntry> _parseCategoryContent(String content) {
    final parser = _M3uCategoryParser();
    for (final line in content.split(RegExp(r'\r?\n'))) {
      parser.addLine(line);
    }
    return parser.finish();
  }
}

class _M3uCategoryParser {
  final Map<String, M3uPlaylistEntry> result = {
    'All': M3uPlaylistEntry(
      id: 'All',
      group: 'All',
      title: null,
      sourceUrl: null,
      logo: null,
    ),
  };
  List<String> activeGroups = <String>[];
  String? pendingLine;
  List<String> pendingGroups = [];
  bool hasUncategorized = false;

  void addLine(String rawLine) {
    final line = rawLine.trim();
    if (line.startsWith('#EXTGRP:')) {
      activeGroups = _splitGroups(line.substring('#EXTGRP:'.length));
      if (pendingLine != null &&
          (_attribute(pendingLine!, 'group-title') ?? '').trim().isEmpty) {
        pendingGroups = activeGroups;
      }
    } else if (line.startsWith('#EXTINF')) {
      _addPending();
      pendingLine = line;
      final explicitGroups = _splitGroups(
        _attribute(line, 'group-title') ?? '',
      );
      if (explicitGroups.isNotEmpty) activeGroups = [];
      pendingGroups = explicitGroups.isNotEmpty ? [] : activeGroups;
    }
  }

  void _addPending() {
    final line = pendingLine;
    if (line == null) return;
    final id = _attribute(line, 'tvg-id') ?? '';
    var groups = _splitGroups(_attribute(line, 'group-title') ?? '');
    if (groups.isEmpty) groups = pendingGroups;
    if (groups.isEmpty) {
      hasUncategorized = true;
    } else {
      for (final group in groups) {
        if (group.toLowerCase() == 'uncategorized') hasUncategorized = true;
        if (group.isNotEmpty && group.toLowerCase() != 'all') {
          result.putIfAbsent(
            group,
            () => M3uPlaylistEntry(
              id: id.isEmpty ? null : id,
              group: group,
              title: group,
              sourceUrl: null,
              logo: null,
            ),
          );
        }
      }
    }
    pendingLine = null;
    pendingGroups = [];
  }

  List<M3uPlaylistEntry> finish() {
    _addPending();
    if (hasUncategorized &&
        !result.keys.any((key) => key.toLowerCase() == 'uncategorized')) {
      result['Uncategorized'] = M3uPlaylistEntry(
        id: 'Uncategorized',
        group: 'Uncategorized',
        title: 'Uncategorized',
        sourceUrl: null,
        logo: null,
      );
    }
    return result.values.toList(growable: false);
  }
}

class _M3uChannelParser {
  List<String> activeGroups = <String>[];
  _EntryHeader? header;
  _EntryState? state;

  List<M3uPlaylistEntry> addLine(String rawLine) {
    final line = rawLine.replaceAll('\uFEFF', '').trim();
    if (line.startsWith('#EXTGRP:') && header == null) {
      activeGroups = _splitGroups(line.substring('#EXTGRP:'.length));
      return const [];
    }
    if (line.startsWith('#EXTINF')) {
      header = _EntryHeader.fromLine(line);
      state = _EntryState(directiveGroups: activeGroups);
      if (header!.groupTitles.isNotEmpty) activeGroups = [];
      return const [];
    }
    final currentHeader = header;
    final currentState = state;
    if (currentHeader == null || currentState == null) return const [];

    if (line.startsWith('#EXTGRP:')) {
      currentState.directiveGroups = _splitGroups(
        line.substring('#EXTGRP:'.length),
      );
      activeGroups = currentState.directiveGroups;
      currentState.metadata['extgrp'] = line
          .substring('#EXTGRP:'.length)
          .trim();
      return const [];
    }
    if (line.startsWith('#EXTVLCOPT:')) {
      _addProperty(
        currentState.metadata,
        'extvlcopt',
        line.substring('#EXTVLCOPT:'.length),
      );
      return const [];
    }
    if (line.startsWith('#WEBPROP:')) {
      _addProperty(
        currentState.metadata,
        'webprop',
        line.substring('#WEBPROP:'.length),
      );
      return const [];
    }
    if (line.startsWith('#EXT-X-PLAYLIST-TYPE:') ||
        line.startsWith('#PLAYLIST-TYPE:')) {
      currentState.metadata['playlistType'] = line
          .substring(line.indexOf(':') + 1)
          .trim();
      return const [];
    }
    if (line.startsWith('#EXT-X-KEY')) {
      final keyFormat = _attribute(line, 'KEYFORMAT');
      if (keyFormat?.toLowerCase() == 'com.widevine.alpha') {
        currentState.drmType = 'com.widevine.alpha';
      }
      currentState.drmLicenseUrl = _attribute(line, 'URI');
      return const [];
    }
    if (line.startsWith('#KODIPROP:inputstreamaddon=')) {
      currentState.inputStreamAddon = line
          .substring('#KODIPROP:inputstreamaddon='.length)
          .trim();
      return const [];
    }
    if (line.startsWith('#KODIPROP:inputstream.adaptive.manifest_type=')) {
      currentState.manifestType = line
          .substring('#KODIPROP:inputstream.adaptive.manifest_type='.length)
          .trim();
      return const [];
    }
    if (line.startsWith('#KODIPROP:inputstream.adaptive.license_type=')) {
      currentState.drmType = _normalizeLicenseType(
        line
            .substring('#KODIPROP:inputstream.adaptive.license_type='.length)
            .trim(),
        currentState.drmType,
      );
      return const [];
    }
    if (line.startsWith('#KODIPROP:inputstream.adaptive.license_key=')) {
      _applyLicenseKey(
        currentState,
        line
            .substring('#KODIPROP:inputstream.adaptive.license_key='.length)
            .trim(),
      );
      return const [];
    }
    if (line.startsWith('#KODIPROP:')) {
      _addProperty(
        currentState.metadata,
        'kodiprop',
        line.substring('#KODIPROP:'.length),
      );
      return const [];
    }
    if (line.isEmpty || line.startsWith('#')) return const [];

    final candidate = _normalizePotentialUrl(line);
    if (!_isLikelyStreamUrl(candidate)) return const [];
    currentState.sourceUrl = _separateUrlHeaders(candidate, currentState);
    final groups = currentHeader.groupTitles.isEmpty
        ? currentState.directiveGroups
        : currentHeader.groupTitles;
    final entries = <M3uPlaylistEntry>[];
    for (final group in groups.isEmpty ? ['Uncategorized'] : groups) {
      final metadata = <String, Object?>{
        ...currentHeader.attributes,
        ...currentState.metadata,
      };
      entries.add(
        M3uPlaylistEntry(
          id: currentHeader.id,
          group: group,
          title: currentHeader.title,
          sourceUrl: currentState.sourceUrl,
          logo: currentHeader.logo,
          drmType: currentState.drmType,
          drmLicenseUrl: currentState.drmLicenseUrl,
          clearKeys: currentState.clearKeys == null
              ? null
              : Map.unmodifiable(currentState.clearKeys!),
          inputStreamAddon: currentState.inputStreamAddon,
          manifestType: currentState.manifestType,
          metadata: metadata.isEmpty ? null : Map.unmodifiable(metadata),
        ),
      );
    }
    header = null;
    state = null;
    return entries;
  }
}

class M3uPlaylistEntry {
  M3uPlaylistEntry({
    required this.id,
    required this.group,
    required this.title,
    required this.sourceUrl,
    required this.logo,
    this.drmType,
    this.drmLicenseUrl,
    this.clearKeys,
    this.inputStreamAddon,
    this.manifestType,
    this.metadata,
  });

  final String? id;
  final String? group;
  final String? title;
  String? sourceUrl;
  final String? logo;
  final String? drmType;
  final String? drmLicenseUrl;
  final Map<String, String>? clearKeys;
  final String? inputStreamAddon;
  final String? manifestType;
  final Map<String, Object?>? metadata;

  String get groupTitle =>
      group == null || group!.trim().isEmpty ? 'All' : group!;

  String? get playlistEntry => sourceUrl;

  set playlistEntry(String? source) => sourceUrl = source;
}

class _EntryHeader {
  const _EntryHeader({
    required this.id,
    required this.groupTitles,
    required this.title,
    required this.logo,
    required this.attributes,
  });

  final String? id;
  final List<String> groupTitles;
  final String? title;
  final String? logo;
  final Map<String, Object?> attributes;

  factory _EntryHeader.fromLine(String line) {
    final attributes = _parseAttributes(line);
    final comma = line.lastIndexOf(',');
    var title = comma >= 0 && comma < line.length - 1
        ? line.substring(comma + 1).trim()
        : '';
    if (title.isEmpty) title = _attribute(line, 'tvg-name') ?? '';
    return _EntryHeader(
      id: _attribute(line, 'tvg-id'),
      groupTitles: _splitGroups(_attribute(line, 'group-title') ?? ''),
      title: title,
      logo: _attribute(line, 'tvg-logo'),
      attributes: attributes,
    );
  }
}

class _EntryState {
  _EntryState({required this.directiveGroups});

  List<String> directiveGroups;
  final Map<String, Object?> metadata = {};
  String? sourceUrl;
  String? drmType;
  String? drmLicenseUrl;
  Map<String, String>? clearKeys;
  String? inputStreamAddon;
  String? manifestType;
}

String? _attribute(String line, String key) {
  final pattern = RegExp(
    '(?:^|[\\s,])${RegExp.escape(key)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s,]+))',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(line);
  return match?.group(1) ?? match?.group(2) ?? match?.group(3);
}

Map<String, Object?> _parseAttributes(String line) {
  final attributes = <String, Object?>{};
  final pattern = RegExp(
    r'(?:^|\s)([\w-]+)\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\s,]+))',
  );
  for (final match in pattern.allMatches(line)) {
    final value = match.group(2) ?? match.group(3) ?? match.group(4);
    if (value != null) attributes[match.group(1)!.toLowerCase()] = value;
  }
  return attributes;
}

List<String> _splitGroups(String raw) {
  final groups = <String>[];
  for (final candidate in raw.split(';')) {
    final group = candidate.trim();
    if (group.isNotEmpty && !groups.contains(group)) groups.add(group);
  }
  return groups;
}

void _addProperty(Map<String, Object?> metadata, String key, String raw) {
  final separator = raw.indexOf('=');
  final name = (separator < 0 ? raw : raw.substring(0, separator)).trim();
  final value = separator < 0 ? '' : raw.substring(separator + 1).trim();
  if (name.isEmpty) return;
  final properties = metadata.putIfAbsent(key, () => <String, String>{});
  if (properties is Map<String, String>) properties[name] = value;
}

String? _normalizeLicenseType(String type, String? current) {
  if (type.toLowerCase() == 'com.widevine.alpha') return 'com.widevine.alpha';
  if ({
    'clearkey',
    'org.w3.clearkey',
    'com.clearkey.alpha',
  }.contains(type.toLowerCase())) {
    return 'org.w3.clearkey';
  }
  return current;
}

void _applyLicenseKey(_EntryState state, String key) {
  if (state.drmType?.toLowerCase() == 'org.w3.clearkey') {
    state.clearKeys ??= <String, String>{};
    final normalized = key.trim();
    if (normalized.startsWith('{') && normalized.endsWith('}')) {
      try {
        final decoded = jsonDecode(normalized);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            state.clearKeys![entry.key.toString()] = entry.value.toString();
          }
          return;
        }
      } on FormatException {
        // Malformed JSON falls through to the legacy key:value form.
      }
    }
    for (final pair in normalized.split(';')) {
      final separator = pair.indexOf(':');
      if (separator > 0 && pair.indexOf(':', separator + 1) < 0) {
        state.clearKeys![pair.substring(0, separator)] = pair.substring(
          separator + 1,
        );
      }
    }
  } else {
    state.drmLicenseUrl = key;
  }
}

String _normalizePotentialUrl(String value) => value
    .trim()
    .replaceAll(r'\/', '/')
    .replaceAll(RegExp(r'\\u002f', caseSensitive: false), '/')
    .replaceAll(RegExp(r'\\u003a', caseSensitive: false), ':')
    .replaceAll(RegExp(r'\\u003f', caseSensitive: false), '?')
    .replaceAll(RegExp(r'\\u003d', caseSensitive: false), '=')
    .replaceAll(RegExp(r'\\u0026', caseSensitive: false), '&');

bool _isLikelyStreamUrl(String value) {
  if (value.isEmpty || value.startsWith('#')) return false;
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(value)) return true;
  if (value.startsWith('//') ||
      value.startsWith('/') ||
      value.startsWith('./') ||
      value.startsWith('../')) {
    return true;
  }
  if (RegExp(r'^[a-zA-Z]:\\.*').hasMatch(value) || value.contains('/')) {
    return true;
  }
  return RegExp(
    r'^[^.]+\.(m3u8|mpd|ts|aac|mp3|mp4|m4s)(\?.*)?$',
    caseSensitive: false,
  ).hasMatch(value);
}

String _separateUrlHeaders(String candidate, _EntryState state) {
  final delimiter = candidate.indexOf('|');
  if (delimiter < 0 || delimiter == candidate.length - 1) return candidate;
  final headers = <String, String>{};
  final vlcOptions = <String, String>{};
  for (final pair in candidate.substring(delimiter + 1).split('&')) {
    final separator = pair.indexOf('=');
    if (separator <= 0) continue;
    final name = pair.substring(0, separator).trim();
    final value = pair.substring(separator + 1).trim();
    if (name.isEmpty || value.isEmpty) continue;
    headers[name] = value;
    switch (name.toLowerCase()) {
      case 'user-agent':
        vlcOptions['http-user-agent'] = value;
      case 'referer':
      case 'referrer':
        vlcOptions['http-referrer'] = value;
      case 'origin':
        vlcOptions['http-origin'] = value;
      case 'cookie':
        vlcOptions['http-cookie'] = value;
    }
  }
  if (headers.isNotEmpty) state.metadata['urlHeaders'] = headers;
  if (vlcOptions.isNotEmpty) {
    final options = state.metadata.putIfAbsent(
      'extvlcopt',
      () => <String, String>{},
    );
    if (options is Map<String, String>) options.addAll(vlcOptions);
  }
  return candidate.substring(0, delimiter);
}
