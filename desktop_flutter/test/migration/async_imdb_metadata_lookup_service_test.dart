import 'dart:convert';

import 'package:desktop_flutter/backend/async_imdb_metadata_lookup_service.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  group('AsyncImdbMetadataLookupService', () {
    test('resolves and localizes movie metadata through async HTTP', () async {
      final requests = <({Uri uri, Map<String, String> headers})>[];
      final service = AsyncImdbMetadataLookupService(
        get: (uri, headers) async {
          requests.add((uri: uri, headers: headers));
          if (uri.host == 'v2.sg.media-imdb.com') {
            return http.Response(
              jsonEncode({
                'd': [
                  {
                    'id': 'tt7654321',
                    'l': 'Harbor Film',
                    'q': 'movie',
                    'y': 2024,
                    's': 'Lead Actor',
                  },
                ],
              }),
              200,
            );
          }
          if (uri.host == 'www.imdb.com') {
            return http.Response(
              '<script type="application/ld+json">'
              '{"name":"Harbor Film","description":"IMDb plot",'
              '"datePublished":"2024-01-02","aggregateRating":{"ratingValue":"7.6"}}'
              '</script>',
              200,
            );
          }
          if (uri.host == 'v3-cinemeta.strem.io' && uri.path.endsWith('/movie/tt7654321.json')) {
            return http.Response(
              jsonEncode({
                'meta': {
                  'name': 'Harbor Film',
                  'description': 'Cinemeta plot',
                  'moviedb_id': '778',
                  'genres': ['Drama'],
                  'imdbRating': '7.3',
                },
              }),
              200,
            );
          }
          if (uri.host == 'api.themoviedb.org' && uri.path == '/3/movie/778') {
            return http.Response(
              jsonEncode({
                'title': 'Harbor Film Local',
                'overview': 'Translated plot',
                'release_date': '2024-01-02',
                'vote_average': 8.1,
                'genres': [
                  {'name': 'Drama'},
                ],
                'poster_path': '/local-poster.jpg',
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        },
      );

      final result = await service.findBestEffortMovieDetails(
        'Harbor Film',
        '',
        thumbnailsEnabled: true,
        languageTag: 'fr-FR',
        tmdbBearerToken: 'private-token',
      );

      expect(result['tmdb'], 'tt7654321');
      expect(result['imdbUrl'], 'https://www.imdb.com/title/tt7654321/');
      expect(result['name'], 'Harbor Film Local');
      expect(result['plot'], 'Translated plot');
      expect(result['cover'], 'https://image.tmdb.org/t/p/w500/local-poster.jpg');
      expect(result['rating'], '7.6');
      expect(result.toString(), isNot(contains('private-token')));
      expect(
        requests.any(
          (request) => request.headers['Authorization'] == 'Bearer private-token',
        ),
        isTrue,
      );
    });

    test('does not make external requests when thumbnails are disabled', () async {
      var requests = 0;
      final service = AsyncImdbMetadataLookupService(
        get: (uri, headers) async {
          requests++;
          return http.Response('{}', 200);
        },
      );

      final result = await service.findBestEffortDetails(
        'Disabled Film',
        '',
        thumbnailsEnabled: false,
      );

      expect(result, isEmpty);
      expect(requests, 0);
    });
  });
}
