import 'dart:convert';

class M3uParserEdgeEntry {
  const M3uParserEdgeEntry(this.title, this.url);

  final String title;
  final String url;
}

class M3uPlaylistParserEdgeContract {
  const M3uPlaylistParserEdgeContract();

  List<String> categoriesAfterReadFailure() => const ['All'];

  bool processCategoryLineSafely(String line, List<String> groups) {
    final attributes = _attributes(line);
    final title = attributes['group-title']?.toString() ?? '';
    final effective = _groups(title.isNotEmpty ? title : groups.join(';'));
    return effective.isEmpty || effective.any(_isUncategorized);
  }

  String parseTitle(String line) {
    final comma = line.lastIndexOf(',');
    return comma >= 0 && comma < line.length - 1
        ? line.substring(comma + 1).trim()
        : '';
  }

  String? parseDrmType(String line) {
    final keyFormat = RegExp(r'KEYFORMAT="(.*?)"').firstMatch(line)?.group(1);
    return keyFormat?.toLowerCase() == 'com.widevine.alpha'
        ? 'com.widevine.alpha'
        : null;
  }

  Map<String, String> parseClearKeys(String line) {
    if (line.trim().isEmpty) return {};
    final normalized = line.trim();
    if (normalized.startsWith('{') && normalized.endsWith('}')) {
      try {
        final decoded = jsonDecode(normalized);
        if (decoded is Map) {
          return decoded.map(
            (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
          );
        }
      } on FormatException {
        // Match Java's malformed-JSON fallback to legacy key:value pairs.
      }
    }
    final result = <String, String>{};
    for (final pair in normalized.split(';')) {
      final parts = pair.split(':');
      while (parts.isNotEmpty && parts.last.isEmpty) {
        parts.removeLast();
      }
      if (parts.length == 2) result[parts[0]] = parts[1];
    }
    return result;
  }

  String? normalizeLicenseType(String? licenseType, String? fallback) {
    switch (licenseType?.toLowerCase()) {
      case 'com.widevine.alpha':
        return 'com.widevine.alpha';
      case 'clearkey':
      case 'org.w3.clearkey':
      case 'com.clearkey.alpha':
        return 'org.w3.clearkey';
      default:
        return fallback;
    }
  }

  String normalizePotentialUrl(String? value) => (value ?? '')
      .trim()
      .replaceAll(r'\/', '/')
      .replaceAll(RegExp(r'\\u002f', caseSensitive: false), '/')
      .replaceAll(RegExp(r'\\u003a', caseSensitive: false), ':')
      .replaceAll(RegExp(r'\\u003f', caseSensitive: false), '?')
      .replaceAll(RegExp(r'\\u003d', caseSensitive: false), '=')
      .replaceAll(RegExp(r'\\u0026', caseSensitive: false), '&');

  bool isLikelyStreamUrl(String? value) {
    final candidate = value?.trim() ?? '';
    if (candidate.isEmpty || candidate.startsWith('#')) return false;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(candidate)) {
      return true;
    }
    if (candidate.startsWith('//') ||
        candidate.startsWith('/') ||
        candidate.startsWith('./') ||
        candidate.startsWith('../') ||
        RegExp(r'^[a-zA-Z]:\\.*').hasMatch(candidate)) {
      return true;
    }
    if (candidate.contains('/')) return true;
    return RegExp(
      r'^[^.]+\.(m3u8|mpd|ts|aac|mp3|mp4|m4s)(\?.*)?$',
      caseSensitive: false,
    ).hasMatch(candidate);
  }

  List<String> effectiveGroupTitles(List<String>? values) =>
      values == null || values.isEmpty ? const ['Uncategorized'] : values;

  String? buildCategoryEntry(String id, String title) =>
      title.trim().isEmpty || title.toLowerCase() == 'all' ? null : id;

  bool isHttpUri(String? value) {
    final scheme = Uri.tryParse(value ?? '')?.scheme.toLowerCase() ?? '';
    return scheme.startsWith('http');
  }

  bool isHttpSource(String? value) {
    final source = value?.trim().toLowerCase() ?? '';
    return source.startsWith('http://') || source.startsWith('https://');
  }

  String normalizeSource(String? value) => value?.trim() ?? '';

  void openUriReader(String? value) {
    if (value == null) throw ArgumentError('Source URI cannot be null');
  }

  List<M3uParserEdgeEntry> parseEntryLines(List<String> lines) {
    final result = <M3uParserEdgeEntry>[];
    String? title;
    for (final raw in lines) {
      final line = raw.replaceAll('\uFEFF', '').trim();
      if (line.startsWith('#EXTINF')) {
        title = parseTitle(line);
        if (title.isEmpty) title = _attributes(line)['tvg-name']?.toString();
      } else if (title != null && line.isNotEmpty && !line.startsWith('#')) {
        if (isLikelyStreamUrl(normalizePotentialUrl(line))) {
          result.add(M3uParserEdgeEntry(title, normalizePotentialUrl(line)));
        }
        title = null;
      }
    }
    return result;
  }

  static Map<String, Object?> _attributes(String line) {
    final result = <String, Object?>{};
    final pattern = RegExp(
      r'(?:^|\s)([\w-]+)\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\s,]+))',
    );
    for (final match in pattern.allMatches(line)) {
      result[match.group(1)!.toLowerCase()] =
          match.group(2) ?? match.group(3) ?? match.group(4);
    }
    return result;
  }

  static List<String> _groups(String raw) => raw
      .split(';')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toSet()
      .toList();

  static bool _isUncategorized(String value) =>
      value.trim().isEmpty || value.toLowerCase() == 'uncategorized';
}
