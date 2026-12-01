import 'imdb_metadata_text_utils.dart';

/// JSON projection helpers for IMDb, Cinemeta, TMDB, and TVMaze metadata.
class ImdbMetadataJsonMappers {
  const ImdbMetadataJsonMappers._();

  static void applyLocalizedTmdbFields(
    Map<String, Object?> details,
    Map<String, Object?> localized,
  ) {
    for (final key in const ['name', 'plot', 'genre', 'releaseDate']) {
      _replaceIfPresent(details, localized, key);
    }
    _mergeMissing(details, localized, 'cover');
    _mergeMissing(details, localized, 'rating');
  }

  static Map<String, Object?> mapTmdbEpisode(Map<String, Object?>? episode) {
    if (episode == null) return <String, Object?>{};
    final name = _string(episode['name']);
    final mapped = <String, Object?>{
      'title': ImdbMetadataTextUtils.sanitizeEpisodeTitle(name),
      'plot': _string(episode['overview']),
      'releaseDate': _string(episode['air_date']),
    };
    final rating = _rating(episode['vote_average']);
    if (rating.isNotEmpty) mapped['rating'] = rating;
    final still = _string(episode['still_path']);
    if (still.trim().isNotEmpty) {
      mapped['logo'] = 'https://image.tmdb.org/t/p/w500$still';
    }
    return mapped;
  }

  static List<String> extractTmdbGenres(List<Object?>? genres) {
    if (genres == null) return const [];
    final names = <String>[];
    for (final item in genres) {
      if (item is! Map) continue;
      final name = _string(item['name']);
      if (name.trim().isNotEmpty) names.add(name);
      if (names.length >= 6) break;
    }
    return List.unmodifiable(names);
  }

  static String joinNonBlankArray(List<Object?>? values) =>
      (values ?? const <Object?>[])
          .map(_string)
          .where((value) => value.trim().isNotEmpty)
          .join(', ');

  static String joinStringArray(List<Object?>? values, int max) {
    if (values == null || max <= 0) return '';
    final result = <String>[];
    for (final item in values) {
      final value = _string(item);
      if (value.trim().isNotEmpty) result.add(value);
      if (result.length >= max) break;
    }
    return result.join(', ');
  }

  static int scoreCandidate(String desired, String candidateName, String type) {
    final normalizedDesired = ImdbMetadataTextUtils.normalizeTitle(desired);
    final normalizedCandidate = ImdbMetadataTextUtils.normalizeTitle(
      candidateName,
    );
    var score = 0;
    if (normalizedDesired == normalizedCandidate) score += 100;
    if (normalizedCandidate.contains(normalizedDesired) ||
        normalizedDesired.contains(normalizedCandidate)) {
      score += 40;
    }
    for (final token in normalizedDesired.split(' ')) {
      if (token.isNotEmpty && normalizedCandidate.contains(token)) score += 10;
    }
    final normalizedType = type.toLowerCase();
    if (normalizedType.contains('tv')) score += 8;
    if (normalizedType.contains('series')) score += 8;
    if (normalizedType.contains('episode')) score -= 5;
    return score;
  }

  static void applyImdbGenre(Map<String, Object?> result, Object? genreValue) {
    if (genreValue is List) {
      result['genre'] = joinNonBlankArray(genreValue.cast<Object?>());
    } else if (genreValue is String) {
      result['genre'] = genreValue;
    }
  }

  static String joinPersonNames(List<Object?>? people, {int max = 8}) {
    if (people == null || max <= 0) return '';
    final names = <String>[];
    for (final person in people) {
      if (person is! Map) continue;
      final name = _string(person['name']);
      if (name.trim().isNotEmpty) names.add(name);
      if (names.length >= max) break;
    }
    return names.join(', ');
  }

  static void mergeIfPresent(
    Map<String, Object?> target,
    Map<String, Object?> source,
    String key,
  ) => _replaceIfPresent(target, source, key);

  static void mergeMissing(
    Map<String, Object?> target,
    Map<String, Object?> source,
    String key,
  ) => _mergeMissing(target, source, key);

  static void replaceIfPresent(
    Map<String, Object?> target,
    Map<String, Object?> source,
    String key,
  ) => _replaceIfPresent(target, source, key);

  static bool hasAnyEpisodePlot(List<Object?>? episodes) =>
      (episodes ?? const <Object?>[]).any(
        (episode) =>
            episode is Map && _string(episode['plot']).trim().isNotEmpty,
      );

  static String extractJsonLd(String html) {
    final scriptTag = RegExp(r'<script\b[^>]*>', caseSensitive: false);
    for (final match in scriptTag.allMatches(html)) {
      final openingTag = match.group(0)!.toLowerCase();
      if (!openingTag.contains('type="application/ld+json"')) continue;
      final closingIndex = html.toLowerCase().indexOf('</script>', match.end);
      if (closingIndex >= 0) {
        return html.substring(match.end, closingIndex).trim();
      }
    }
    return '';
  }

  static void populateTmdbLocalizedDetails(
    Map<String, Object?> result,
    Map<String, Object?> payload,
  ) {
    result['name'] = _firstNonBlank([
      _string(payload['name']),
      _string(payload['title']),
    ]);
    result['plot'] = _string(payload['overview']);
    result['rating'] = _rating(payload['vote_average']);
    result['releaseDate'] = _firstNonBlank([
      _string(payload['release_date']),
      _string(payload['first_air_date']),
    ]);
    final genres = extractTmdbGenres(
      (payload['genres'] as List?)?.cast<Object?>(),
    );
    if (genres.isNotEmpty) result['genre'] = genres.join(', ');
    final poster = _string(payload['poster_path']);
    if (poster.trim().isNotEmpty) {
      result['cover'] = 'https://image.tmdb.org/t/p/w500$poster';
    }
  }

  static void mergeCinemetaEpisodeRows(
    Map<String, Object?> details,
    Map<String, Object?> metadata,
    bool replaceEpisodes,
  ) {
    if (metadata.containsKey('episodesMeta') &&
        (replaceEpisodes || !details.containsKey('episodesMeta'))) {
      final rows = metadata['episodesMeta'];
      details['episodesMeta'] = rows is List ? List<Object?>.of(rows) : rows;
    }
  }

  static void mergeLocalizedEpisode(
    Map<String, Map<String, Object?>> bySeasonEpisode,
    String season,
    Map<String, Object?>? episode,
  ) {
    if (episode == null) return;
    final number = _safeNumeric(episode['episode_number']);
    final normalizedSeason = _safeNumeric(season);
    final target = bySeasonEpisode['$normalizedSeason:$number'];
    if (target == null || normalizedSeason.isEmpty || number.isEmpty) return;
    final mapped = mapTmdbEpisode(episode);
    for (final key in const ['title', 'plot', 'releaseDate', 'rating']) {
      _replaceIfPresent(target, mapped, key);
    }
    _mergeMissing(target, mapped, 'logo');
  }

  static void _replaceIfPresent(
    Map<String, Object?> target,
    Map<String, Object?> source,
    String key,
  ) {
    final value = _string(source[key]);
    if (value.trim().isNotEmpty) target[key] = value;
  }

  static void _mergeMissing(
    Map<String, Object?> target,
    Map<String, Object?> source,
    String key,
  ) {
    if (_string(target[key]).trim().isEmpty) {
      _replaceIfPresent(target, source, key);
    }
  }

  static String _safeNumeric(Object? value) {
    final text = _string(value).trim();
    return RegExp(r'^\d+$').hasMatch(text) ? text : '';
  }

  static String _rating(Object? value) {
    final number = value is num ? value : num.tryParse(_string(value));
    return number == null || number <= 0 ? '' : number.toStringAsFixed(1);
  }

  static String _firstNonBlank(List<String> values) {
    for (final value in values) {
      if (value.trim().isNotEmpty) return value;
    }
    return '';
  }

  static String _string(Object? value) => value == null ? '' : '$value';
}
