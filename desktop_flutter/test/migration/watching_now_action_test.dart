import 'dart:convert';

import 'package:desktop_flutter/backend/watching_now_action.dart';
import 'package:test/test.dart';

void main() {
  group('HttpWatchingNowVodActionServerTest', () {
    test('handle_rejectsUnsupportedMethod', () {
      final handler = WatchingNowVodActionHandler(
        accountExists: (_) => false,
        save: (_) {},
        remove: (_, _, _) {},
      );

      final response = handler.handle(method: 'GET', body: '');

      expect(response.statusCode, 405);
    });

    test('handle_postAndDelete_roundTripWorks', () {
      const accountId = 'account-row-1';
      final accounts = {accountId};
      final states = <WatchingNowVodActionState>[];
      final handler = WatchingNowVodActionHandler(
        accountExists: accounts.contains,
        save: (state) {
          states.removeWhere(
            (saved) =>
                saved.accountId == state.accountId &&
                saved.categoryId == state.categoryId &&
                saved.vodId == state.vodId,
          );
          states.add(state);
        },
        remove: (receivedAccountId, categoryId, vodId) {
          states.removeWhere(
            (saved) =>
                saved.accountId == receivedAccountId &&
                saved.categoryId == categoryId &&
                saved.vodId == vodId,
          );
        },
      );

      final missing = handler.handle(method: 'POST', body: jsonEncode({}));
      expect(missing.statusCode, 400);

      final notFound = handler.handle(
        method: 'POST',
        body: jsonEncode({'accountId': 'missing', 'vodId': 'vod-1'}),
      );
      expect(notFound.statusCode, 404);

      final create = handler.handle(
        method: 'POST',
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'vod-cat',
          'vodId': 'vod-1',
          'vodName': 'Movie One',
          'vodCmd': 'http://vod/1',
          'vodLogo': 'http://img/1.png',
        }),
      );
      expect(create.statusCode, 200);
      final saved = states.single;
      expect(saved.accountId, accountId);
      expect(saved.categoryId, 'vod-cat');
      expect(saved.vodId, 'vod-1');
      expect(saved.vodName, 'Movie One');

      final deleteMissing = handler.handle(
        method: 'DELETE',
        body: jsonEncode({'accountId': accountId}),
      );
      expect(deleteMissing.statusCode, 400);

      final delete = handler.handle(
        method: 'DELETE',
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'vod-cat',
          'vodId': 'vod-1',
        }),
      );
      expect(delete.statusCode, 200);
      expect(states, isEmpty);
    });
  });

  group('HttpWatchingNowSeriesActionServerTest', () {
    test('handle_rejectsUnsupportedMethod', () {
      final handler = WatchingNowSeriesActionHandler(
        accountExists: (_) => false,
        save: (_, _) {},
        remove: (_, _, _) {},
      );

      final response = handler.handle(method: 'GET', body: '');

      expect(response.statusCode, 405);
    });

    test('handle_postAndDelete_roundTripWorks', () {
      const accountId = 'account-row-2';
      final accounts = {accountId};
      final states = <WatchingNowSeriesActionState>[];
      final snapshots = <WatchingNowSeriesActionSnapshot>[];
      final handler = WatchingNowSeriesActionHandler(
        accountExists: accounts.contains,
        save: (state, snapshot) {
          states.removeWhere(
            (saved) =>
                saved.accountId == state.accountId &&
                saved.categoryId == state.categoryId &&
                saved.seriesId == state.seriesId,
          );
          snapshots.removeWhere(
            (saved) =>
                saved.accountId == snapshot.accountId &&
                saved.categoryId == snapshot.categoryId &&
                saved.seriesId == snapshot.seriesId,
          );
          states.add(state);
          snapshots.add(snapshot);
        },
        remove: (receivedAccountId, categoryId, seriesId) {
          states.removeWhere(
            (saved) =>
                saved.accountId == receivedAccountId &&
                saved.categoryId == categoryId &&
                saved.seriesId == seriesId,
          );
          snapshots.removeWhere(
            (saved) =>
                saved.accountId == receivedAccountId &&
                saved.categoryId == categoryId &&
                saved.seriesId == seriesId,
          );
        },
      );

      final missing = handler.handle(method: 'POST', body: jsonEncode({}));
      expect(missing.statusCode, 400);

      final notFound = handler.handle(
        method: 'POST',
        body: jsonEncode({
          'accountId': 'missing',
          'seriesId': 'series-1',
          'episodeId': 'ep-1',
        }),
      );
      expect(notFound.statusCode, 404);

      final create = handler.handle(
        method: 'POST',
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'series-cat',
          'seriesId': 'series-1',
          'episodeId': 'ep-1',
          'episodeName': 'Episode One',
          'season': '1',
          'episodeNum': '1',
          'categoryDbId': 'series-cat-db',
          'seriesTitle': 'Series One',
          'seriesPoster': 'http://img/series-1.png',
          'episodes': [
            jsonEncode({
              'channelId': 'ep-1',
              'name': 'Episode One',
              'cmd': 'http://stream/ep-1',
              'season': '1',
              'episodeNum': '1',
            }),
          ],
        }),
      );
      expect(create.statusCode, 200);
      expect(states, hasLength(1));
      expect(states.single.episodeId, 'ep-1');
      expect(snapshots, hasLength(1));
      expect(snapshots.single.seriesTitle, 'Series One');
      expect(snapshots.single.categoryDbId, 'series-cat-db');
      expect(snapshots.single.episodes, hasLength(1));

      final deleteMissing = handler.handle(
        method: 'DELETE',
        body: jsonEncode({'accountId': accountId}),
      );
      expect(deleteMissing.statusCode, 400);

      final delete = handler.handle(
        method: 'DELETE',
        body: jsonEncode({
          'accountId': accountId,
          'categoryId': 'series-cat',
          'seriesId': 'series-1',
        }),
      );
      expect(delete.statusCode, 200);
      expect(states, isEmpty);
      expect(snapshots, isEmpty);
    });
  });
}
