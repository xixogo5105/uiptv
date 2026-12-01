import 'dart:convert';

import 'imdb_metadata_json_mappers.dart';
import 'imdb_metadata_text_utils.dart';

typedef ImdbRemoteGet = String Function(String url);

/// Best-effort JSON-LD, Cinemeta, and TVMaze response parsing.
class ImdbRemoteMetadataParsers {
  const ImdbRemoteMetadataParsers._();

  static Map<String, Object?> parseImdbTitleDetails(String? html) {
    if (html == null || html.trim().isEmpty) return {};
    final jsonLd = ImdbMetadataJsonMappers.extractJsonLd(html);
    if (jsonLd.isEmpty) return {};
    try {
      final decoded = jsonDecode(jsonLd);
      if (decoded is! Map) return {};
      final data = Map<String, Object?>.from(decoded);
      final result = <String, Object?>{
        'name': _string(data['name']),
        'cover': _string(data['image']),
        'plot': _string(data['description']),
        'releaseDate': _string(data['datePublished']),
      };
      final rating = data['aggregateRating'];
      if (rating is Map) {
        final value = _string(rating['ratingValue']);
        if (value.trim().isNotEmpty) result['rating'] = _formatRating(value);
      }
      ImdbMetadataJsonMappers.applyImdbGenre(result, data['genre']);
      result['cast'] = ImdbMetadataJsonMappers.joinPersonNames(
        (data['actor'] as List?)?.cast<Object?>(),
      );
      result['director'] = ImdbMetadataJsonMappers.joinPersonNames(
        (data['director'] as List?)?.cast<Object?>(),
        max: 4,
      );
      return result;
    } catch (_) {
      return {};
    }
  }

  static Map<String, Object?> parseCinemetaDetails(
    String? body, {
    required bool series,
  }) {
    if (body == null || body.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['meta'] is! Map) return {};
      final meta = Map<String, Object?>.from(decoded['meta'] as Map);
      final result = <String, Object?>{
        'name': _string(meta['name']),
        'cover': _string(meta['poster']),
        'plot': _string(meta['description']),
        'imdbUrl': _string(meta['imdb_id']).trim().isEmpty
            ? ''
            : 'https://www.imdb.com/title/${_string(meta['imdb_id'])}/',
      };
      if (meta.containsKey('moviedb_id')) {
        result['tmdbMediaId'] = _string(meta['moviedb_id']);
      }
      final genres = meta['genres'];
      result['genre'] = genres is List
          ? ImdbMetadataJsonMappers.joinStringArray(genres, 6)
          : _string(meta['genre']);
      final cast = meta['cast'];
      result['cast'] = cast is List
          ? ImdbMetadataJsonMappers.joinStringArray(cast, 8)
          : _string(cast);
      final director = meta['director'];
      result['director'] = director is List
          ? ImdbMetadataJsonMappers.joinStringArray(director, 4)
          : _string(director);
      final releaseInfo = _string(meta['releaseInfo']);
      final released = _string(meta['released']);
      if (releaseInfo.trim().isNotEmpty) {
        result['releaseDate'] = releaseInfo;
      } else if (released.trim().isNotEmpty) {
        result['releaseDate'] = released.substring(
          0,
          released.length < 10 ? released.length : 10,
        );
      }
      final rating = _string(meta['imdbRating']);
      if (rating.trim().isNotEmpty) result['rating'] = _formatRating(rating);

      final videos = meta['videos'];
      if (series && videos is List && videos.isNotEmpty) {
        final episodes = <Map<String, Object?>>[];
        for (final value in videos.take(500)) {
          if (value is! Map) continue;
          final video = Map<String, Object?>.from(value);
          episodes.add({
            'title': ImdbMetadataTextUtils.sanitizeEpisodeTitle(
              _string(video['title']),
            ),
            'plot': _string(video['overview']),
            'logo': _string(video['thumbnail']),
            'releaseDate': _string(video['released']),
            'season': '${_integer(video['season'])}',
            'episodeNum': '${_integer(video['episode'])}',
          });
        }
        result['episodesMeta'] = episodes;
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  static int resolveTvMazeShowId({
    required String imdbId,
    required String seriesName,
    required ImdbRemoteGet get,
  }) {
    if (seriesName.trim().isEmpty) return -1;
    try {
      final body = get(
        'https://api.tvmaze.com/search/shows?q=${Uri.encodeQueryComponent(seriesName)}',
      );
      if (body.trim().isEmpty) return -1;
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty) return -1;
      final rows = decoded.whereType<Map>().toList();
      for (final row in rows) {
        final show = row['show'];
        if (show is! Map) continue;
        final externals = show['externals'];
        if (externals is Map &&
            imdbId.toLowerCase() == _string(externals['imdb']).toLowerCase()) {
          return _integer(show['id'], fallback: -1);
        }
      }
      var bestId = -1;
      var bestScore = -0x7fffffff;
      final desired = ImdbMetadataTextUtils.normalizeTitle(seriesName);
      for (final row in rows) {
        final show = row['show'];
        if (show is! Map) continue;
        final score = ImdbMetadataJsonMappers.scoreCandidate(
          desired,
          _string(show['name']),
          _string(show['type']),
        );
        if (score > bestScore) {
          bestScore = score;
          bestId = _integer(show['id'], fallback: -1);
        }
      }
      return bestId;
    } catch (_) {
      return -1;
    }
  }

  static List<Map<String, Object?>> fetchTvMazeEpisodes({
    required String imdbId,
    required String seriesName,
    required ImdbRemoteGet get,
  }) {
    try {
      final showId = resolveTvMazeShowId(
        imdbId: imdbId,
        seriesName: seriesName,
        get: get,
      );
      if (showId <= 0) return const [];
      final body = get('https://api.tvmaze.com/shows/$showId/episodes');
      final decoded = jsonDecode(body);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .take(500)
          .map((row) => Map<String, Object?>.from(row))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static String _formatRating(String value) {
    final number = num.tryParse(value);
    return number == null ? value : number.toStringAsFixed(1);
  }

  static int _integer(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(_string(value)) ?? fallback;
  }

  static String _string(Object? value) => value == null ? '' : '$value';
}
