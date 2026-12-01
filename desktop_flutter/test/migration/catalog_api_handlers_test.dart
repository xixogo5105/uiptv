import 'dart:convert';

import 'package:desktop_flutter/backend/catalog_api_handlers.dart';
import 'package:test/test.dart';

void main() {
  group('HttpCategoryJsonServerTest', () {
    test('handle_returnsEmptyArrayWhenFacadeReturnsNoCategories', () {
      var receivedAccount = '';
      var receivedMode = CatalogRequestMode.vod;
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (accountId, mode) {
          receivedAccount = accountId;
          receivedMode = mode;
          return const [];
        },
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
      );

      final response = handlers.handleCategory('/category?accountId=404');
      expect(response.statusCode, 200);
      expect(response.body, '[]');
      expect(receivedAccount, '404');
      expect(receivedMode, CatalogRequestMode.itv);
    });

    test('handle_parsesModeAndPassesItToFacade', () {
      final requestedModes = <CatalogRequestMode>[];
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (accountId, mode) {
          expect(accountId, '1');
          requestedModes.add(mode);
          return [
            (
              categoryId: mode == CatalogRequestMode.series ? '10' : '20',
              title: mode == CatalogRequestMode.series ? 'Series' : 'Live',
              alias: mode == CatalogRequestMode.series ? 'series' : 'live',
              activeSub: false,
              censored: 0,
            ),
          ];
        },
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
      );

      final validMode = handlers.handleCategory(
        '/category?accountId=1&mode=SERIES',
      );
      expect(requestedModes, [CatalogRequestMode.series]);
      expect(validMode.body, contains('Series'));

      final invalidMode = handlers.handleCategory(
        '/category?accountId=1&mode=not-a-mode',
      );
      expect(requestedModes, [
        CatalogRequestMode.series,
        CatalogRequestMode.itv,
      ]);
      expect(invalidMode.body, contains('Live'));
    });
  });

  group('HttpChannelJsonServerTest', () {
    test('handle_serializesFacadeChannels', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels:
            ({
              required accountId,
              required mode,
              required categoryId,
              required movieId,
            }) {
              expect(accountId, '1');
              expect(mode, CatalogRequestMode.vod);
              expect(categoryId, 'cat-1');
              expect(movieId, '');
              return const [
                {'channelId': 'ch-1', 'name': 'News'},
              ];
            },
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
      );

      final response = handlers.handleChannels(
        '/channels?accountId=1&mode=vod&categoryId=cat-1&movieId=',
      );
      expect(response.statusCode, 200);
      expect(response.body, contains('News'));
      expect(response.body, contains('ch-1'));
    });
  });

  group('HttpSeriesDetailsJsonServerTest', () {
    test('handle_serializesFacadeResult', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails:
            ({
              required accountId,
              required categoryId,
              required seriesId,
              required seriesName,
            }) {
              expect(accountId, 'acc-1');
              expect(categoryId, 'cat-1');
              expect(seriesId, 'series-1');
              expect(seriesName, 'Show (2021)');
              return (
                seasonInfo: const {
                  'name': 'Series Title',
                  'releaseDate': '2021',
                },
                episodes: const [
                  {'channelId': 'ep-1', 'name': 'Episode 1'},
                ],
                episodesMeta: const [
                  {'season': '1', 'episodeNum': '1'},
                ],
              );
            },
        getVodDetails: _emptyVodDetails,
      );

      final response = handlers.handleSeriesDetails(
        '/seriesDetails?accountId=acc-1&seriesId=series-1&categoryId=cat-1&seriesName=Show%20(2021)',
      );
      final json = jsonDecode(response.body) as Map<String, Object?>;
      expect((json['seasonInfo']! as Map)['name'], 'Series Title');
      expect((json['seasonInfo']! as Map)['releaseDate'], '2021');
      expect(json['episodes'], hasLength(1));
      expect(json['episodesMeta'], isNotEmpty);
    });
  });

  group('HttpVodDetailsJsonServerTest', () {
    test('handle_serializesFacadeResult', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails:
            ({
              required accountId,
              required categoryId,
              required channelId,
              required vodName,
            }) {
              expect(accountId, '1');
              expect(categoryId, 'cat-1');
              expect(channelId, 'vod-9');
              expect(vodName, 'Movie Nine');
              return (
                name: 'Movie Nine',
                cover: 'https://img/provider.png',
                plot: 'IMDB Plot',
                rating: '8.7',
                releaseDate: '2024-06-01',
                imdbUrl: 'https://www.imdb.com/title/tt1234567/',
              );
            },
      );

      final response = handlers.handleVodDetails(
        '/vodDetails?accountId=1&categoryId=cat-1&channelId=vod-9&vodName=Movie+Nine',
      );
      expect(response.statusCode, 200);
      final vod = (jsonDecode(response.body) as Map)['vodInfo'] as Map;
      expect(vod['name'], 'Movie Nine');
      expect(vod['cover'], 'https://img/provider.png');
      expect(vod['plot'], 'IMDB Plot');
      expect(vod['rating'], '8.7');
      expect(vod['releaseDate'], '2024-06-01');
      expect(vod['imdbUrl'], 'https://www.imdb.com/title/tt1234567/');
    });
  });

  group('HttpSeriesEpisodesJsonServerTest', () {
    test('handle_serializesEpisodesFromFacade', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
        listSeriesEpisodes:
            ({required accountId, required categoryId, required seriesId}) {
              expect(accountId, '1');
              expect(categoryId, 'cat-1');
              expect(seriesId, 'series-21');
              return const [
                {
                  'channelId': 'ep-21',
                  'name': 'Episode 21',
                  'season': '2',
                  'episodeNum': '1',
                  'watched': '1',
                },
              ];
            },
      );

      final response = handlers.handleSeriesEpisodes(
        '/seriesEpisodes?accountId=1&categoryId=cat-1&seriesId=series-21',
      );
      expect(response.statusCode, 200);
      expect(response.body, contains('Episode 21'));
      expect(response.body, contains('"watched":"1"'));
    });

    test('handle_returnsEmptyArrayWhenFacadeReturnsNoEpisodes', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
        listSeriesEpisodes:
            ({required accountId, required categoryId, required seriesId}) {
              expect(accountId, 'missing');
              expect(categoryId, '');
              expect(seriesId, '');
              return const [];
            },
      );

      final response = handlers.handleSeriesEpisodes(
        '/seriesEpisodes?accountId=missing&categoryId=&seriesId=',
      );
      expect(response.statusCode, 200);
      expect(response.body, '[]');
    });
  });

  group('HttpWebChannelJsonServerTest', () {
    test('handle_serializesPagedFacadeResult', () {
      final handlers = DesktopCatalogApiHandlers(
        listCategories: (_, _) => const [],
        listChannels: ({
          required accountId,
          required mode,
          required categoryId,
          required movieId,
        }) => const [],
        getSeriesDetails: _emptySeriesDetails,
        getVodDetails: _emptyVodDetails,
        listWebChannels:
            ({
              required accountId,
              required mode,
              required categoryId,
              required movieId,
              required page,
              required pageSize,
              required prefetchPages,
              required apiOffset,
            }) {
              expect(accountId, '1');
              expect(mode, CatalogRequestMode.series);
              expect(categoryId, 'cat-1');
              expect(page, 0);
              expect(pageSize, 120);
              expect(prefetchPages, 3);
              expect(apiOffset, 0);
              return (
                items: const [
                  {'channelId': 'series-a', 'name': 'Series A'},
                ],
                nextPage: 1,
                hasMore: true,
                apiOffset: 0,
              );
            },
      );

      final response = handlers.handleWebChannels(
        '/channels?accountId=1&mode=series&categoryId=cat-1&page=0&pageSize=120&prefetchPages=3&apiOffset=0',
      );
      final json = jsonDecode(response.body) as Map<String, Object?>;
      expect((json['items']! as List), hasLength(1));
      expect(((json['items']! as List).single as Map)['name'], 'Series A');
      expect(json['nextPage'], 1);
      expect(json['hasMore'], isTrue);
    });
  });
}

DesktopApiSeriesDetails _emptySeriesDetails({
  required String accountId,
  required String categoryId,
  required String seriesId,
  required String seriesName,
}) => (seasonInfo: const {}, episodes: const [], episodesMeta: const []);

DesktopApiVodDetails _emptyVodDetails({
  required String accountId,
  required String categoryId,
  required String channelId,
  required String vodName,
}) => (name: '', cover: '', plot: '', rating: '', releaseDate: '', imdbUrl: '');
