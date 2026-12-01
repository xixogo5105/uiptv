import 'dart:convert';

import 'package:desktop_flutter/backend/watching_now_http.dart';
import 'package:test/test.dart';

void main() {
  test('HttpWatchingNowSeriesEpisodesJsonServerTest handle_fallsBackToWatchingNowSnapshotWhenEpisodeCacheIsMissing', () {
    const accountId = 'account-row';
    const categoryId = 'series-cat';
    const seriesId = 'series-1';
    const snapshot = [
      (
        channelId: 'ep-1',
        name: 'Episode One',
        command: 'http://stream/ep-1',
        season: '1',
        episodeNumber: '1',
      ),
      (
        channelId: 'ep-2',
        name: 'Episode Two',
        command: 'http://stream/ep-2',
        season: '1',
        episodeNumber: '2',
      ),
    ];
    final handler = WatchingNowSeriesEpisodesHttpHandler(
      cachedEpisodes: (_, _, _) => const [],
      snapshotEpisodes:
          (receivedAccountId, receivedCategoryId, receivedSeriesId) {
            expect(receivedAccountId, accountId);
            expect(receivedCategoryId, categoryId);
            expect(receivedSeriesId, seriesId);
            return snapshot;
          },
      isWatched: (_, _, _, episode) => episode.channelId == 'ep-2',
    );

    final response = handler.handle(
      '/watchingNowSeriesEpisodes?accountId=$accountId&categoryId=$categoryId&seriesId=$seriesId',
    );

    expect(response.statusCode, 200);
    final episodes = jsonDecode(response.body) as List<dynamic>;
    expect(episodes, hasLength(2));
    expect(episodes[0]['channelId'], 'ep-1');
    expect(episodes[0]['watched'], '0');
    expect(episodes[1]['channelId'], 'ep-2');
    expect(episodes[1]['watched'], '1');
  });
}
