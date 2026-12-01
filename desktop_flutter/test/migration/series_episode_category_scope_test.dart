import 'package:desktop_flutter/backend/watch_state_repositories.dart';
import 'package:test/test.dart';

void main() {
  test('SeriesEpisodeDbCategoryScopeTest episodesAreIsolatedByCategoryForSameSeries', () {
    const accountId = 'series-episode-cache-scope';
    const repository = SeriesEpisodeRepository();
    repository.saveAll(
      accountId: accountId,
      categoryId: 'cat-a',
      seriesId: 'series-1',
      episodes: const [
        SeriesEpisode(
          channelId: 'ep-a-1',
          name: 'Category A Episode 1',
          command: 'http://127.0.0.1/a1.m3u8',
          season: '1',
          episodeNumber: '1',
        ),
      ],
    );
    repository.saveAll(
      accountId: accountId,
      categoryId: 'cat-b',
      seriesId: 'series-1',
      episodes: const [
        SeriesEpisode(
          channelId: 'ep-b-1',
          name: 'Category B Episode 1',
          command: 'http://127.0.0.1/b1.m3u8',
          season: '1',
          episodeNumber: '1',
        ),
      ],
    );

    final catA = repository.getEpisodes(
      accountId: accountId,
      categoryId: 'cat-a',
      seriesId: 'series-1',
    );
    final catB = repository.getEpisodes(
      accountId: accountId,
      categoryId: 'cat-b',
      seriesId: 'series-1',
    );

    expect(catA, hasLength(1));
    expect(catB, hasLength(1));
    expect(catA.first.channelId, 'ep-a-1');
    expect(catB.first.channelId, 'ep-b-1');
    expect(
      repository.isFresh(
        accountId: accountId,
        categoryId: 'cat-a',
        seriesId: 'series-1',
        maxAgeMilliseconds: 60000,
      ),
      isTrue,
    );
    expect(
      repository.isFresh(
        accountId: accountId,
        categoryId: 'cat-b',
        seriesId: 'series-1',
        maxAgeMilliseconds: 60000,
      ),
      isTrue,
    );
  });
}
