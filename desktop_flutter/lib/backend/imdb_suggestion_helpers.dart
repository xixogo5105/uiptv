import 'dart:convert';

import 'imdb_metadata_json_mappers.dart';
import 'imdb_metadata_text_utils.dart';
import 'imdb_metadata_request_utils.dart';

typedef ImdbSuggestionGet = String Function(String url);

/// Candidate mapping and best-effort IMDb suggestion lookup helpers.
class ImdbSuggestionHelpers {
  const ImdbSuggestionHelpers._();

  static Map<String, Object?> searchBestCandidate(
    List<String>? queryTitles, {
    required ImdbSuggestionGet get,
  }) {
    if (queryTitles == null || queryTitles.isEmpty) return {};
    try {
      final primary = ImdbMetadataTextUtils.normalizeTitle(queryTitles.first);
      if (primary.isEmpty) return {};
      Map<String, Object?> best = {};
      var bestScore = -0x7fffffff;
      for (final query in queryTitles) {
        final normalized = ImdbMetadataTextUtils.normalizeTitle(query);
        if (normalized.isEmpty) continue;
        final candidates = querySuggestions(normalized, get: get);
        if (candidates == null) continue;
        final candidate = findBestInSuggestions(candidates, normalized);
        if (_string(candidate['tmdb']).trim().isEmpty) continue;
        var score = ImdbMetadataJsonMappers.scoreCandidate(
          primary,
          _string(candidate['name']),
          _string(candidate['genre']),
        );
        if (normalized == primary) score += 5;
        if (score > bestScore) {
          best = candidate;
          bestScore = score;
        }
      }
      return best;
    } catch (_) {
      return {};
    }
  }

  static Map<String, Object?>? findCandidateMatch(
    String primary,
    String query, {
    required ImdbSuggestionGet get,
  }) {
    final normalized = ImdbMetadataTextUtils.normalizeTitle(query);
    if (normalized.isEmpty) return null;
    final candidates = querySuggestions(normalized, get: get);
    if (candidates == null) return null;
    final result = findBestInSuggestions(candidates, normalized);
    return _string(result['tmdb']).trim().isEmpty ? null : result;
  }

  static List<Map<String, Object?>>? querySuggestions(
    String query, {
    required ImdbSuggestionGet get,
  }) {
    if (query.trim().isEmpty) return null;
    final first = query.substring(0, 1).toLowerCase();
    final bucket = RegExp(r'^[a-z0-9]$').hasMatch(first) ? first : 'x';
    final url =
        'https://v2.sg.media-imdb.com/suggestion/$bucket/'
        '${Uri.encodeComponent(query)}.json';
    try {
      final body = httpGet(url, get: get);
      if (body.trim().isEmpty) return null;
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['d'] is! List) return null;
      return (decoded['d'] as List)
          .whereType<Map>()
          .map((row) => Map<String, Object?>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  static String httpGet(String url, {required ImdbSuggestionGet get}) {
    try {
      return ImdbMetadataRequestUtils.limitBody(get(url));
    } catch (_) {
      return '';
    }
  }

  static Map<String, Object?> findBestInSuggestions(
    List<Map<String, Object?>>? candidates,
    String desiredTitle,
  ) {
    if (candidates == null || candidates.isEmpty) return {};
    Map<String, Object?> best = {};
    var bestScore = -0x7fffffff;
    for (final candidate in candidates) {
      final id = _string(candidate['id']);
      final name = _string(candidate['l']);
      if (id.trim().isEmpty || name.trim().isEmpty) continue;
      final score = ImdbMetadataJsonMappers.scoreCandidate(
        desiredTitle,
        name,
        _string(candidate['q']),
      );
      if (score > bestScore) {
        bestScore = score;
        best = mapSuggestionCandidate(candidate);
      }
    }
    return best;
  }

  static Map<String, Object?> mapSuggestionCandidate(
    Map<String, Object?> candidate,
  ) {
    final mapped = <String, Object?>{
      'tmdb': _string(candidate['id']),
      'name': _string(candidate['l']),
      'genre': _string(candidate['q']),
      'releaseDate': _string(candidate['y']),
      'cast': _string(candidate['s']),
    };
    final image = candidate['i'];
    if (image is Map) {
      mapped['cover'] = _string(image['imageUrl']);
    }
    return mapped;
  }
}

String _string(Object? value) => value == null ? '' : '$value';
