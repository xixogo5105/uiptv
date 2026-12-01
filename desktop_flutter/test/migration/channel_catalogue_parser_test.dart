import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/channel_catalogue_parser.dart';
import 'package:test/test.dart';

void main() {
  const parser = StalkerCatalogueParser();

  group('ChannelAndCategoryParsingTest', () {
    test('getChannelOrSeriesParams_forSeries_setsSeriesSpecificFields', () {
      final params = parser.channelOrSeriesParams(
        'cat-1',
        3,
        AccountAction.series,
      );

      expect(params['type'], 'series');
      expect(params['action'], 'get_ordered_list');
      expect(params['genre'], 'cat-1');
      expect(params['category'], 'cat-1');
      expect(params['movie_id'], '0');
      expect(params['season_id'], '0');
      expect(params['episode_id'], '0');
      expect(params['p'], '3');
      expect(params['per_page'], '999');
      expect(params['JsHttpRequest'], isNotNull);
      expect(params['JsHttpRequest'], endsWith('-xml'));
    });

    test('parsePagination_readsFromPaginationObject', () {
      const json = '''
{
  "pagination": {
    "total_items": 120,
    "max_page_items": 25
  }
}
''';
      final pagination = parser.parsePagination(json);
      expect(pagination, isNotNull);
      expect(pagination!.maxPageItems, 120);
      expect(pagination.paginationLimit, 25);
      expect(pagination.pageCount, 5);
    });

    test('parsePagination_fallsBackToJsObject', () {
      const json = '''
{
  "js": {
    "total_items": 10,
    "max_page_items": 4
  }
}
''';
      final pagination = parser.parsePagination(json);
      expect(pagination, isNotNull);
      expect(pagination!.maxPageItems, 10);
      expect(pagination.paginationLimit, 4);
      expect(pagination.pageCount, 3);
    });

    test('parseItvChannels_parsesDataAndCategoryId', () {
      const json = '''
{
  "js": {
    "data": [
      {
        "id": "100",
        "name": "News HD",
        "number": "1",
        "cmd": "ffmpeg http://test/news",
        "cmd_1": "",
        "cmd_2": "",
        "cmd_3": "",
        "logo": "logo1",
        "censored": 0,
        "status": 1,
        "hd": 1,
        "tv_genre_id": "55"
      }
    ]
  }
}
''';
      final channels = parser.parseItvChannels(json);
      expect(channels, hasLength(1));
      expect(channels.single.channelId, '100');
      expect(channels.single.name, 'News HD');
      expect(channels.single.categoryId, '55');
      expect(channels.single.command, 'ffmpeg http://test/news');
    });

    test('parseVodChannels_seriesAction_expandsEpisodesAndSortsByEpisode', () {
      final account = Account(
        accountName: 'acc',
        dbId: null,
        token: null,
        portalUrl: 'http://x',
        action: AccountAction.series,
        cacheEnabled: true,
        providerSettings: const {'type': 'STALKER_PORTAL'},
      );
      const json = '''
{
  "js": {
    "data": [
      {
        "id": "7",
        "name": "",
        "o_name": "My Show",
        "cmd": "ffmpeg http://vod/stream",
        "tv_genre_id": "77",
        "series": [2, 1],
        "screenshot_uri": "shot"
      }
    ]
  }
}
''';

      final channels = parser.parseVodChannels(account, json);
      expect(channels, hasLength(2));
      expect(channels[0].name, 'My Show - Episode 1');
      expect(channels[1].name, 'My Show - Episode 2');
      expect(channels[0].categoryId, '77');
      expect(channels[0].command, 'ffmpeg http://vod/stream');
    });

    test('parseCategories_readsFieldsIncludingOptionalFlags', () {
      const json = '''
{
  "js": [
    {
      "id": "1",
      "title": "Sports",
      "alias": "sports",
      "active_sub": true,
      "censored": 0
    },
    {
      "id": "2",
      "title": "Adult",
      "alias": "adult",
      "active_sub": false,
      "censored": 1
    }
  ]
}
''';

      final categories = parser.parseCategories(json);
      expect(categories, hasLength(2));
      expect(categories[0].categoryId, '1');
      expect(categories[0].activeSub, isTrue);
      expect(categories[0].censored, 0);
      expect(categories[1].categoryId, '2');
      expect(categories[1].activeSub, isFalse);
      expect(categories[1].censored, 1);
    });
  });
}
