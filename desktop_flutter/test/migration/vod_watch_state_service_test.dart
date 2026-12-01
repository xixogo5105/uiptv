import 'package:desktop_flutter/backend/watch_state_repositories.dart';
import 'package:test/test.dart';

void main() {
  group('VodWatchStateServiceTest', () {
    test('saveAndRemove_areScopedByCategory', () {
      const accountId = 'vod-watch-state';
      const service = VodWatchStateService();
      service.save(
        accountId,
        'movies',
        _vod('vod-1', 'Movie One', 'http://vod/1.mp4'),
      );
      service.save(
        accountId,
        'shows',
        _vod('vod-1', 'Movie One Duplicate', 'http://vod/1b.mp4'),
      );

      final movies = service.getVod(accountId, 'movies', 'vod-1');
      final shows = service.getVod(accountId, 'shows', 'vod-1');
      expect(movies, isNotNull);
      expect(shows, isNotNull);
      expect(movies!.vodName, 'Movie One');
      expect(shows!.vodName, 'Movie One Duplicate');

      service.remove(accountId, 'movies', 'vod-1');
      expect(service.getByVod(accountId, 'movies', 'vod-1'), isNull);
      expect(service.getVod(accountId, 'shows', 'vod-1'), isNotNull);
    });

    test('getVod_fallsBackToLatestAcrossCategoryVariants', () {
      const accountId = 'vod-watch-fallback';
      const service = VodWatchStateService();
      service.save(
        accountId,
        'portal-cat-1',
        _vod('vod-2', 'Movie Two', 'http://vod/2.mp4'),
      );

      final state = service.getVod(accountId, 'db-cat-77', 'vod-2');
      expect(state, isNotNull);
      expect(state!.vodId, 'vod-2');
      expect(service.isSaved(accountId, 'db-cat-77', 'vod-2'), isTrue);
    });

    test('save_normalizesColonDelimitedVodIds', () {
      const accountId = 'vod-watch-normalize';
      const service = VodWatchStateService();
      service.save(
        accountId,
        'movies',
        _vod('123:123', 'Movie Colon', 'http://vod/123.mp4'),
      );

      final state = service.getVod(accountId, 'movies', '123');
      expect(state, isNotNull);
      expect(state!.vodId, '123');
    });
  });
}

WatchedVod _vod(String id, String name, String command) => WatchedVod(
  vodId: id,
  name: name,
  command: command,
  logo: 'https://img/$id.png',
);
