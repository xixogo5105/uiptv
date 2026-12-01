import 'imdb_metadata_text_utils.dart';

/// Season, episode number, and title matching for TVMaze episode metadata.
class ImdbTvmazeEpisodeIndex {
  ImdbTvmazeEpisodeIndex._(this.bySeasonEpisode, this.byTitle);

  final Map<String, Map<String, Object?>> bySeasonEpisode;
  final Map<String, Map<String, Object?>> byTitle;

  factory ImdbTvmazeEpisodeIndex.fromRows(List<Object?>? rows) {
    final bySeasonEpisode = <String, Map<String, Object?>>{};
    final byTitle = <String, Map<String, Object?>>{};
    for (final value in rows ?? const <Object?>[]) {
      if (value is! Map<String, Object?>) continue;
      final season = _safeNumeric(value['season']);
      final episode = _safeNumeric(value['number']);
      if (season.isNotEmpty && episode.isNotEmpty) {
        bySeasonEpisode['$season:$episode'] = value;
      }
      final title = ImdbMetadataTextUtils.normalizeTitle(
        _string(value['name']),
      );
      if (title.isNotEmpty) byTitle[title] = value;
    }
    return ImdbTvmazeEpisodeIndex._(bySeasonEpisode, byTitle);
  }

  Map<String, Object?>? match(Map<String, Object?> row) {
    final season = _safeNumeric(row['season']);
    final episode = _safeNumeric(row['episodeNum']);
    if (season.isNotEmpty && episode.isNotEmpty) {
      final indexed = bySeasonEpisode['$season:$episode'];
      if (indexed != null) return indexed;
    }
    final title = ImdbMetadataTextUtils.normalizeTitle(_string(row['title']));
    return byTitle[title];
  }

  static void applyMatch(Map<String, Object?> row, Map<String, Object?> match) {
    final summary = stripHtml(_string(match['summary']));
    if (summary.trim().isNotEmpty) row['plot'] = summary;
    if (_string(row['releaseDate']).trim().isEmpty) {
      row['releaseDate'] = _string(match['airdate']);
    }
  }

  static Map<String, Map<String, Object?>> indexBySeasonEpisode(
    List<Object?>? rows,
  ) {
    final index = <String, Map<String, Object?>>{};
    for (final value in rows ?? const <Object?>[]) {
      if (value is! Map<String, Object?>) continue;
      final key = seasonEpisodeKey(value['season'], value['episodeNum']);
      if (key != null) index[key] = value;
    }
    return index;
  }

  static Set<String> collectSeasons(
    Map<String, Map<String, Object?>> episodes,
  ) => {
    for (final row in episodes.values)
      if (_safeNumeric(row['season']).isNotEmpty) _safeNumeric(row['season']),
  };

  static String? seasonEpisodeKey(Object? season, Object? episode) {
    final normalizedSeason = _safeNumeric(season);
    final normalizedEpisode = _safeNumeric(episode);
    if (normalizedSeason.isEmpty || normalizedEpisode.isEmpty) return null;
    return '$normalizedSeason:$normalizedEpisode';
  }

  static String stripHtml(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .trim();
}

String _safeNumeric(Object? value) {
  final text = _string(value).trim();
  return RegExp(r'^\d+$').hasMatch(text) ? text : '';
}

String _string(Object? value) => value == null ? '' : '$value';
