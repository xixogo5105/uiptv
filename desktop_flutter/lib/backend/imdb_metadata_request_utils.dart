import 'dart:convert';

typedef ImdbMetadataRawGet = ({int statusCode, String body}) Function(
  String url,
  Map<String, String> headers,
);

class ImdbMetadataRequestUtils {
  const ImdbMetadataRequestUtils._();

  static const maxSearchQueries = 8;
  static const maxQueryCharacters = 160;
  static const maxEpisodeRows = 500;
  static const maxTmdbSeasons = 24;
  static const maxMetadataBodyCharacters = 2 * 1024 * 1024;

  static String resolveBearerToken(Object? configuration) {
    if (configuration is! Map) return '';
    final token = configuration['tmdbReadAccessToken'];
    return token == null ? '' : '$token'.trim();
  }

  static bool isSuccessfulResponse(int statusCode, String? body) =>
      statusCode == 200 && (body?.trim().isNotEmpty ?? false);

  static String resolveTmdbMediaId(
    Map<String, Object?>? primary,
    Map<String, Object?>? secondary,
  ) => _firstNonBlank([
    _string(primary?['tmdbMediaId']),
    _string(secondary?['tmdbMediaId']),
  ]);

  static String safeNumeric(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    try {
      return int.parse(digits).toString();
    } on FormatException {
      return '';
    }
  }

  static String stripHtml(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return value
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String buildAcceptLanguageHeader([String languageTag = 'en-US']) {
    final tag = languageTag.trim();
    if (tag.isEmpty) return 'en-US,en;q=0.8';
    final language = tag.split(RegExp(r'[-_]')).first;
    if (language.isEmpty) return 'en-US,en;q=0.8';
    return '$tag,$language;q=0.9,en-US;q=0.8,en;q=0.7';
  }

  static String withLanguageQuery(String? url, [String languageTag = 'en-US']) {
    if (url == null || url.trim().isEmpty) return '';
    final tag = languageTag.trim();
    if (tag.isEmpty) return url;
    final separator = url.contains('?') ? '&' : '?';
    return '$url${separator}language=${Uri.encodeQueryComponent(tag)}';
  }

  static bool canFetchLocalizedDetails(String? tmdbId, String? mediaType) =>
      (tmdbId?.trim().isNotEmpty ?? false) &&
      (mediaType?.trim().isNotEmpty ?? false);

  static String buildLocalizedUrl(
    String tmdbId,
    String mediaType,
    String languageTag,
  ) =>
      'https://api.themoviedb.org/3/${Uri.encodeComponent(mediaType)}/'
      '${Uri.encodeComponent(tmdbId)}?language='
      '${Uri.encodeQueryComponent(languageTag)}';

  static Map<String, String> buildHeaders(
    String bearerToken, [
    String languageTag = 'en-US',
  ]) => {
    'User-Agent': 'Mozilla/5.0',
    'Accept-Language': buildAcceptLanguageHeader(languageTag),
    'Authorization': 'Bearer ${bearerToken.trim()}',
  };

  static String posterUrl(String? path) {
    if (path == null || path.trim().isEmpty) return '';
    return 'https://image.tmdb.org/t/p/w500$path';
  }

  static List<T> trimRows<T>(List<T>? rows, int maxRows) {
    if (rows == null || maxRows <= 0) return const [];
    return List.unmodifiable(rows.take(maxRows));
  }

  static Set<String> collectTmdbSeasons(Iterable<String> episodeKeys) {
    final seasons = <String>{};
    for (final key in episodeKeys) {
      final delimiter = key.indexOf(':');
      if (delimiter <= 0) continue;
      final season = key.substring(0, delimiter);
      if (!RegExp(r'^\d+$').hasMatch(season)) continue;
      seasons.add(season);
      if (seasons.length >= maxTmdbSeasons) break;
    }
    return seasons;
  }

  static String limitBody(String? body) {
    if (body == null || body.length > maxMetadataBodyCharacters) return '';
    return body;
  }

  static Map<String, Object?> fetchLocalizedDetails({
    required String tmdbId,
    required String mediaType,
    required String bearerToken,
    required String languageTag,
    required ImdbMetadataRawGet send,
  }) {
    if (!canFetchLocalizedDetails(tmdbId, mediaType) ||
        bearerToken.trim().isEmpty) {
      return {};
    }
    try {
      final response = send(
        buildLocalizedUrl(tmdbId, mediaType, languageTag),
        buildHeaders(bearerToken, languageTag),
      );
      if (!isSuccessfulResponse(response.statusCode, response.body)) return {};
      final decoded = jsonDecode(limitBody(response.body));
      if (decoded is! Map) return {};
      return Map<String, Object?>.from(decoded);
    } catch (_) {
      return {};
    }
  }

  static List<Map<String, Object?>> fetchSeasonEpisodes({
    required String tmdbId,
    required String season,
    required String bearerToken,
    required String languageTag,
    required ImdbMetadataRawGet send,
  }) {
    if (tmdbId.trim().isEmpty ||
        season.trim().isEmpty ||
        bearerToken.trim().isEmpty) {
      return const [];
    }
    try {
      final url =
          'https://api.themoviedb.org/3/tv/'
          '${Uri.encodeComponent(tmdbId)}/season/'
          '${Uri.encodeComponent(season)}?language='
          '${Uri.encodeQueryComponent(languageTag)}';
      final response = send(url, buildHeaders(bearerToken, languageTag));
      if (!isSuccessfulResponse(response.statusCode, response.body)) {
        return const [];
      }
      final decoded = jsonDecode(limitBody(response.body));
      if (decoded is! Map || decoded['episodes'] is! List) return const [];
      return (decoded['episodes'] as List)
          .whereType<Map>()
          .take(maxEpisodeRows)
          .map((row) => Map<String, Object?>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static String _firstNonBlank(List<String> values) {
    for (final value in values) {
      if (value.trim().isNotEmpty) return value;
    }
    return '';
  }

  static String _string(Object? value) => value == null ? '' : '$value';
}
