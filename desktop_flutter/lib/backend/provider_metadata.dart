import 'dart:convert';

/// Discards provider-only channel metadata before it enters the cache.
class ChannelExtraJsonCompactor {
  const ChannelExtraJsonCompactor();

  static const Set<String> _channelFields = {
    'xmltv_id',
    'epg_id',
    'tvg-id',
    'epg_channel_id',
    'name',
    'o_name',
    'description',
    'plot',
    'overview',
    'releaseDate',
    'release_date',
    'released',
    'year',
    'rating_imdb',
    'rating',
    'duration',
    'runtime',
    'time',
    'genre',
    'imdbUrl',
    'stream_icon',
    'cover_big',
    'cover',
    'screenshot_uri',
    'movie_image',
    'thumbnail',
    'still_path',
    'image',
    'poster',
    'category',
    'category_name',
    'genre_name',
    'tv_genre',
  };

  String compactJson(String? source) {
    if (source == null || source.trim().isEmpty) return '{}';
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return '{}';
      return compactObject(Map<String, Object?>.from(decoded));
    } on FormatException {
      return '{}';
    } on JsonUnsupportedObjectError {
      return '{}';
    }
  }

  String compactObject(Map<String, Object?>? source) {
    if (source == null) return '{}';
    final compact = <String, Object?>{};
    for (final field in _channelFields) {
      final value = source[field];
      if (value is String || value is num || value is bool) {
        compact[field] = value;
      }
    }
    final m3u = source['m3u'];
    if (m3u is Map) {
      compact['m3u'] = jsonDecode(jsonEncode(m3u));
    }
    return jsonEncode(compact);
  }
}

String? decodeProviderHtmlEntities(String? value) {
  if (value == null || value.isEmpty) return value;
  const named = <String, String>{
    'amp': '&',
    'apos': "'",
    'gt': '>',
    'lt': '<',
    'nbsp': '\u00a0',
    'quot': '"',
    'rsquo': '\u2019',
    'lsquo': '\u2018',
    'rdquo': '\u201d',
    'ldquo': '\u201c',
    'ndash': '\u2013',
    'mdash': '\u2014',
  };
  final entityPattern = RegExp(
    r'&(?:#(?:(\d+)|[xX]([0-9a-fA-F]+))|([A-Za-z][A-Za-z0-9]+));',
  );
  String decoded = value;
  for (var pass = 0; pass < 4; pass++) {
    final next = decoded.replaceAllMapped(entityPattern, (match) {
      if (match[3] != null) return named[match[3]] ?? match[0]!;
      try {
        final codePoint = match[1] != null
            ? int.parse(match[1]!)
            : int.parse(match[2]!, radix: 16);
        if (codePoint < 0 ||
            codePoint > 0x10ffff ||
            (codePoint >= 0xd800 && codePoint <= 0xdfff)) {
          return match[0]!;
        }
        return String.fromCharCode(codePoint);
      } on FormatException {
        return match[0]!;
      }
    });
    if (next == decoded) return decoded;
    decoded = next;
  }
  return decoded;
}

String normalizeProviderImageUrl(
  String? image, {
  String? accountUrl,
  String? portalUrl,
  Uri? localServerUrl,
}) {
  if (image == null || image.trim().isEmpty) return '';
  var value = image.trim().replaceAll(r'\/', '/');
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.isEmpty) return '';
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(value) ||
      value.startsWith('data:') ||
      value.startsWith('blob:') ||
      value.startsWith('file:')) {
    return value;
  }

  final base = _imageBaseUri(portalUrl) ?? _imageBaseUri(accountUrl);
  final scheme = base?.scheme.isNotEmpty == true ? base!.scheme : 'https';
  final host = base?.host ?? '';
  final port = base?.hasPort == true ? base!.port : null;
  if (value.startsWith('//')) return '$scheme:$value';

  final origin = host.isEmpty
      ? null
      : '$scheme://$host${port == null ? '' : ':$port'}';
  if (value.startsWith('/')) {
    return origin == null
        ? _localImageOrigin(localServerUrl) + value
        : '$origin$value';
  }

  if (host.isEmpty &&
      RegExp(r'^[a-zA-Z0-9.-]+(?::\d+)?/.*').hasMatch(value)) {
    final slash = value.indexOf('/');
    final hostCandidate = slash > 0 ? value.substring(0, slash) : value;
    if (hostCandidate.contains('.') ||
        hostCandidate.toLowerCase() == 'localhost') {
      return '$scheme://$value';
    }
  }

  final relative = value.startsWith('./') ? value.substring(2) : value;
  return origin == null
      ? '${_localImageOrigin(localServerUrl)}/$relative'
      : '$origin/$relative';
}

Uri? _imageBaseUri(String? candidate) {
  if (candidate == null || candidate.trim().isEmpty) return null;
  final value = candidate.trim();
  final parsed = Uri.tryParse(value);
  if (parsed != null && parsed.host.isNotEmpty) return parsed;
  if (parsed != null && parsed.scheme.isEmpty) {
    final withScheme = Uri.tryParse('http://$value');
    if (withScheme != null && withScheme.host.isNotEmpty) return withScheme;
  }
  return null;
}

String _localImageOrigin(Uri? localServerUrl) {
  if (localServerUrl == null) return 'http://127.0.0.1:8888';
  final value = localServerUrl.toString();
  return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

/// Formats episode titles and recognizes provider placeholders in a locale.
class EpisodeTitleFormatter {
  const EpisodeTitleFormatter();

  String displayTitle(
    String season,
    String episode,
    String title, {
    required String languageTag,
  }) {
    final normalizedSeason = season.trim().isEmpty ? '1' : season.trim();
    final seasonLabel = _seasonLabel(normalizedSeason, languageTag);
    final episodeLabel = _episodeLabel(episode, languageTag);
    var cleanTitle = title.trim();
    if (_isGenericTitle(cleanTitle, languageTag) ||
        _matchesDisplayLabel(
          normalizedSeason,
          episode,
          cleanTitle,
          languageTag,
        )) {
      cleanTitle = '';
    } else {
      cleanTitle = _stripLeadingMarker(
        normalizedSeason,
        episode,
        cleanTitle,
      );
    }
    if (cleanTitle.isEmpty) return '$seasonLabel - $episodeLabel';
    return '$seasonLabel - $episodeLabel: $cleanTitle';
  }

  bool isGenericTitle(String title, {required String languageTag}) {
    return _isGenericTitle(title, languageTag);
  }

  bool _isGenericTitle(String title, String languageTag) {
    final normalized = _normalizeWords(title);
    if (normalized.isEmpty) return true;
    if (RegExp(r'^episode\s+\d+$').hasMatch(normalized) ||
        RegExp(r'^ep\s+\d+$').hasMatch(normalized) ||
        RegExp(r'^e\d+$').hasMatch(normalized)) {
      return true;
    }
    final parts = normalized.split(' ');
    const ordinalPrefixes = {
      'pehla', 'pehli', 'doosra', 'doosri', 'teesra', 'teesri', 'chautha',
      'chauthi', 'paanchva', 'paanchvi', 'paanchwa', 'paanchwi', 'chhata',
      'chhati', 'saatva', 'saatvi', 'aathva', 'aathvi', 'nauva', 'nauvi',
      'dasva', 'dasvi',
    };
    const episodeWords = {'qist', 'kist', 'episode', 'ep', 'kadi'};
    if (parts.length == 4 &&
        parts[1] == 'season' &&
        episodeWords.contains(parts[2]) &&
        ordinalPrefixes.contains(parts[0]) &&
        _digitsOnly(parts[3])) {
      return true;
    }
    if (parts.length == 4 &&
        parts[0] == 'season' &&
        _digitsOnly(parts[1]) &&
        episodeWords.contains(parts[2]) &&
        _digitsOnly(parts[3])) {
      return true;
    }
    final localizedWord = _episodeLabel('11', languageTag)
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .lastOrNull;
    return localizedWord != null &&
        RegExp('^${RegExp.escape(_normalizeWords(localizedWord))}\\s+\\d+\$')
            .hasMatch(normalized);
  }

  String _seasonLabel(String season, String languageTag) {
    if (languageTag.toLowerCase().startsWith('ur')) {
      if (season.trim() == '2') return 'دوسرا سیزن';
      return 'سیزن ${_normalizeDigits(season)}';
    }
    return 'Season ${_normalizeDigits(season)}';
  }

  String _episodeLabel(String episode, String languageTag) {
    if (episode.trim().isEmpty) return 'Episode -';
    if (languageTag.toLowerCase().startsWith('ur')) {
      if (_normalizeDigits(episode) == '11') return 'گیارہویں قسط';
      return 'قسط ${_normalizeDigits(episode)}';
    }
    return 'Episode ${_normalizeDigits(episode)}';
  }

  bool _matchesDisplayLabel(
    String season,
    String episode,
    String title,
    String languageTag,
  ) {
    final normalizedTitle = _normalizeComparison(title);
    if (normalizedTitle.isEmpty) return true;
    final seasonLabel = _seasonLabel(season, languageTag);
    final episodeLabel = _episodeLabel(episode, languageTag);
    final numericSeason = languageTag.toLowerCase().startsWith('ur')
        ? 'سیزن ${_normalizeDigits(season)}'
        : 'Season ${_normalizeDigits(season)}';
    final numericEpisode = languageTag.toLowerCase().startsWith('ur')
        ? 'قسط ${_normalizeDigits(episode)}'
        : 'Episode ${_normalizeDigits(episode)}';
    final labels = <String>[
      '$seasonLabel - $episodeLabel',
      '$seasonLabel: $episodeLabel',
      '$seasonLabel $episodeLabel',
      episodeLabel,
      '$seasonLabel - $numericEpisode',
      '$seasonLabel: $numericEpisode',
      '$seasonLabel $numericEpisode',
      '$numericSeason - $numericEpisode',
      '$numericSeason: $numericEpisode',
      '$numericSeason $numericEpisode',
      '$numericSeason - $episodeLabel',
      '$numericSeason: $episodeLabel',
      '$numericSeason $episodeLabel',
      numericEpisode,
    ];
    return labels.any((label) => _normalizeComparison(label) == normalizedTitle);
  }

  String _stripLeadingMarker(String season, String episode, String title) {
    final seasonDigits = _normalizeDigits(season).replaceAll(RegExp(r'\D+'), '');
    final episodeDigits = _normalizeDigits(episode).replaceAll(RegExp(r'\D+'), '');
    if (episodeDigits.isEmpty) return title.trim();
    var result = title.trim();
    final separator = r'\s*[-:]*\s*';
    if (seasonDigits.isNotEmpty) {
      result = result.replaceFirst(
        RegExp('^\\s*season\\s*$seasonDigits\\s*(?:episode|ep|e)\\s*$episodeDigits\\b$separator', caseSensitive: false),
        '',
      );
      result = result.replaceFirst(
        RegExp('^\\s*s\\s*$seasonDigits\\s*e\\s*$episodeDigits\\b$separator', caseSensitive: false),
        '',
      );
      result = result.replaceFirst(
        RegExp('^\\s*$seasonDigits\\s*x\\s*$episodeDigits\\b$separator', caseSensitive: false),
        '',
      );
    }
    result = result.replaceFirst(
      RegExp('^\\s*(?:episode|ep|e)\\s*$episodeDigits\\b$separator', caseSensitive: false),
      '',
    );
    return result.trim();
  }

  String _normalizeWords(String value) => _normalizeDigits(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[.:-]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _normalizeComparison(String value) => _normalizeDigits(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _normalizeDigits(String value) => String.fromCharCodes(
    value.runes.map((codePoint) {
      if (codePoint >= 0x0660 && codePoint <= 0x0669) {
        return codePoint - 0x0660 + 0x30;
      }
      if (codePoint >= 0x06f0 && codePoint <= 0x06f9) {
        return codePoint - 0x06f0 + 0x30;
      }
      return codePoint;
    }),
  );

  bool _digitsOnly(String value) =>
      value.isNotEmpty && RegExp(r'^\d+$').hasMatch(value);
}

/// A catalogue row used by the offline metadata-rebuild contract.
class MetadataCatalogueRow {
  const MetadataCatalogueRow({required this.table, required this.columns});

  final String table;
  final Map<String, Object?> columns;
}

/// Rebuilds a disposable catalogue while compacting only provider metadata.
class ProviderMetadataCatalogueCompactor {
  const ProviderMetadataCatalogueCompactor();

  List<MetadataCatalogueRow> compactRows({
    required Map<String, String> accountTypes,
    required Map<String, String> categoryAccounts,
    required List<MetadataCatalogueRow> rows,
  }) {
    const compactor = ChannelExtraJsonCompactor();
    return rows.map((row) {
      final columns = Map<String, Object?>.of(row.columns);
      if (columns.containsKey('extraJson') &&
          _isProviderCatalogueChannel(row, accountTypes, categoryAccounts)) {
        columns['extraJson'] = compactor.compactJson(
          columns['extraJson'] as String?,
        );
      }
      return MetadataCatalogueRow(table: row.table, columns: columns);
    }).toList();
  }

  bool _isProviderCatalogueChannel(
    MetadataCatalogueRow row,
    Map<String, String> accountTypes,
    Map<String, String> categoryAccounts,
  ) {
    if (!const {'Channel', 'VodChannel', 'SeriesChannel'}.contains(row.table)) {
      return false;
    }
    final accountId = row.table == 'Channel'
        ? categoryAccounts[row.columns['categoryId']]
        : row.columns['accountId'] as String?;
    return const {'STALKER_PORTAL', 'XTREME_API'}.contains(
      accountTypes[accountId],
    );
  }
}
