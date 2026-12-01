import 'package:desktop_flutter/backend/http_json_handlers.dart';
import 'package:test/test.dart';

void main() {
  const handlers = HttpJsonHandlers();

  test('categoryServer_returnsCategoriesForAccount', () {
    final response = handlers.categoryServer(
      accountId: 'account-1',
      categories: const [
        JsonApiCategory(
          dbId: '10',
          providerId: 'sports',
          accountId: 'account-1',
          title: 'Sports',
          mode: 'live',
        ),
        JsonApiCategory(
          dbId: '11',
          providerId: 'movies',
          accountId: 'account-1',
          title: 'Movies',
          mode: 'live',
        ),
      ],
    );

    expect(response.statusCode, 200);
    final body = response.body as List<Map<String, Object?>>;
    expect(body, hasLength(3));
    expect(body.first['title'], 'All');
    expect(response.headers['Content-Type'], contains('application/json'));
  });

  test('channelServer_allCategory_aggregatesChannelsAcrossCategories', () {
    final response = handlers.channelServer(
      accountId: 'account-1',
      categoryId: 'All',
      mode: 'live',
      categories: const [
        JsonApiCategory(
          dbId: 'sports-row',
          providerId: 'sports',
          accountId: 'account-1',
          title: 'Sports',
          mode: 'live',
        ),
        JsonApiCategory(
          dbId: 'movies-row',
          providerId: 'movies',
          accountId: 'account-1',
          title: 'Movies',
          mode: 'live',
        ),
      ],
      channels: const [
        JsonApiChannel(
          channelId: 'c1',
          name: 'Sports One',
          accountId: 'account-1',
          categoryDbId: 'sports-row',
          categoryId: 'sports',
          mode: 'live',
        ),
        JsonApiChannel(
          channelId: 'c2',
          name: 'Movie One',
          accountId: 'account-1',
          categoryDbId: 'movies-row',
          categoryId: 'movies',
          mode: 'live',
        ),
      ],
      watchStates: const [],
    );

    expect(response.statusCode, 200);
    expect(response.body, hasLength(2));
  });

  test(
    'channelServer_allCategory_withOnlyAllCategory_returnsAllCategoryChannels',
    () {
      final response = handlers.channelServer(
        accountId: 'account-1',
        categoryId: 'All',
        mode: 'live',
        categories: const [
          JsonApiCategory(
            dbId: 'all-row',
            providerId: 'all',
            accountId: 'account-1',
            title: 'All',
            mode: 'live',
          ),
        ],
        channels: const [
          JsonApiChannel(
            channelId: 'c-all',
            name: 'All One',
            accountId: 'account-1',
            categoryDbId: 'all-row',
            categoryId: 'all',
            mode: 'live',
          ),
        ],
        watchStates: const [],
      );

      expect(response.statusCode, 200);
      expect(response.body, hasLength(1));
      expect(
        (response.body as List<Map<String, Object?>>).single['name'],
        'All One',
      );
    },
  );

  test('webChannelServer_allCategory_withOnlyAllCategory_returnsAllCategoryChannels', () {
    final response = handlers.webChannelServer(
      accountId: 'account-1',
      categoryId: 'All',
      page: 0,
      pageSize: 50,
      categories: const [
        JsonApiCategory(
          dbId: 'all-row',
          providerId: 'all',
          accountId: 'account-1',
          title: 'All',
          mode: 'live',
        ),
      ],
      channels: const [
        JsonApiChannel(
          channelId: 'c-web-all',
          name: 'Web All One',
          accountId: 'account-1',
          categoryDbId: 'all-row',
          categoryId: 'all',
          mode: 'live',
        ),
      ],
    );

    expect(response.statusCode, 200);
    final body = response.body as Map<String, Object?>;
    final items = body['items'] as List<Map<String, Object?>>;
    expect(items, hasLength(1));
    expect(items.single['name'], 'Web All One');
  });

  test('channelServer_specificCategory_returnsOnlyCategoryChannels', () {
    final response = handlers.channelServer(
      accountId: 'account-1',
      categoryId: 'sports-row',
      mode: 'live',
      categories: const [
        JsonApiCategory(
          dbId: 'sports-row',
          providerId: 'sports',
          accountId: 'account-1',
          title: 'Sports',
          mode: 'live',
        ),
      ],
      channels: const [
        JsonApiChannel(
          channelId: 'c1',
          name: 'Sports One',
          accountId: 'account-1',
          categoryDbId: 'sports-row',
          categoryId: 'sports',
          mode: 'live',
        ),
        JsonApiChannel(
          channelId: 'c2',
          name: 'Sports Two',
          accountId: 'account-1',
          categoryDbId: 'sports-row',
          categoryId: 'sports',
          mode: 'live',
        ),
        JsonApiChannel(
          channelId: 'other',
          name: 'Other',
          accountId: 'account-1',
          categoryDbId: 'other-row',
          categoryId: 'other',
          mode: 'live',
        ),
      ],
      watchStates: const [],
    );

    expect(response.statusCode, 200);
    final body = response.body as List<Map<String, Object?>>;
    expect(body, hasLength(2));
    expect(body.first['name'], 'Sports One');
  });

  test('channelServer_seriesRows_includeWatchedFlagFromSeriesWatchState', () {
    final response = handlers.channelServer(
      accountId: 'account-1',
      categoryId: 'series-row',
      mode: 'series',
      categories: const [
        JsonApiCategory(
          dbId: 'series-row',
          providerId: '201',
          accountId: 'account-1',
          title: 'Series',
          mode: 'series',
        ),
      ],
      channels: const [
        JsonApiChannel(
          channelId: 's-1',
          name: 'Series One',
          accountId: 'account-1',
          categoryDbId: 'series-row',
          categoryId: '201',
          mode: 'series',
        ),
        JsonApiChannel(
          channelId: 's-2',
          name: 'Series Two',
          accountId: 'account-1',
          categoryDbId: 'series-row',
          categoryId: '201',
          mode: 'series',
        ),
      ],
      watchStates: const [
        JsonApiWatchState(
          accountId: 'account-1',
          categoryId: '201',
          seriesId: 's-2',
          episodeId: 'ep-22',
          season: '1',
        ),
      ],
    );

    expect(response.statusCode, 200);
    final body = response.body as List<Map<String, Object?>>;
    expect(body, hasLength(2));
    final watchedBySeriesId = {
      for (final row in body) row['channelId']: _isWatched(row),
    };
    expect(watchedBySeriesId['s-1'], isFalse);
    expect(watchedBySeriesId['s-2'], isTrue);
  });

  test('seriesEpisodesServer_cachedEpisodes_includeWatchedFlagFromSeriesWatchState', () {
    final response = handlers.seriesEpisodesServer(
      accountId: 'account-1',
      seriesId: 'series-901',
      categoryId: 'series-category-901',
      episodes: const [
        JsonApiChannel(
          channelId: 'ep-1',
          name: 'Episode 1',
          accountId: 'account-1',
          categoryDbId: 'series-category-901',
          categoryId: 'series-category-901',
          mode: 'series',
          season: '1',
          episodeNum: '1',
        ),
        JsonApiChannel(
          channelId: 'ep-2',
          name: 'Episode 2',
          accountId: 'account-1',
          categoryDbId: 'series-category-901',
          categoryId: 'series-category-901',
          mode: 'series',
          season: '1',
          episodeNum: '2',
        ),
      ],
      watchStates: const [
        JsonApiWatchState(
          accountId: 'account-1',
          categoryId: 'series-category-901',
          seriesId: 'series-901',
          episodeId: 'ep-2',
          season: '1',
        ),
      ],
    );

    expect(response.statusCode, 200);
    final body = response.body as List<Map<String, Object?>>;
    expect(body, hasLength(2));
    final watchedByEpisodeId = {
      for (final row in body) row['channelId']: _isWatched(row),
    };
    expect(watchedByEpisodeId['ep-1'], isFalse);
    expect(watchedByEpisodeId['ep-2'], isTrue);
  });

  test('seriesEpisodesServer_duplicateEpisodeIdAcrossSeasons_marksOnlyMatchingSeason', () {
    final response = handlers.seriesEpisodesServer(
      accountId: 'account-1',
      seriesId: 'series-902',
      categoryId: 'series-category-902',
      episodes: const [
        JsonApiChannel(
          channelId: '10',
          name: 'Episode 10 S1',
          accountId: 'account-1',
          categoryDbId: 'series-category-902',
          categoryId: 'series-category-902',
          mode: 'series',
          season: '1',
          episodeNum: '10',
        ),
        JsonApiChannel(
          channelId: '10',
          name: 'Episode 10 S2',
          accountId: 'account-1',
          categoryDbId: 'series-category-902',
          categoryId: 'series-category-902',
          mode: 'series',
          season: '2',
          episodeNum: '10',
        ),
      ],
      watchStates: const [
        JsonApiWatchState(
          accountId: 'account-1',
          categoryId: 'series-category-902',
          seriesId: 'series-902',
          episodeId: '10',
          season: '2',
        ),
      ],
    );

    expect(response.statusCode, 200);
    final body = response.body as List<Map<String, Object?>>;
    expect(body, hasLength(2));
    final watchedBySeason = {
      for (final row in body) row['season']: _isWatched(row),
    };
    expect(watchedBySeason['1'], isFalse);
    expect(watchedBySeason['2'], isTrue);
  });
}

bool _isWatched(Map<String, Object?> row) {
  final watched = row['watched'];
  if (watched is bool) return watched;
  final value = (watched ?? '').toString().trim().toLowerCase();
  return value == '1' || value == 'true';
}
