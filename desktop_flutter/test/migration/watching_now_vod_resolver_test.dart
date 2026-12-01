import 'package:desktop_flutter/backend/watching_now_vod_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('WatchingNowVodResolverTest', () {
    test('resolve_prefersProviderMetadata', () {
      final rows = const WatchingNowVodResolver().resolveForAccount(
        states: const [
          WatchingNowVodResolverState(
            categoryId: 'cat-db-1',
            vodId: '100',
            vodName: 'Fallback Movie',
            vodLogo: 'https://img/fallback.png',
            command: 'http://vod/100',
            updatedAt: 100,
          ),
        ],
        providerItems: const [
          WatchingNowVodProviderItem(
            vodId: '100',
            name: 'Provider Movie',
            logo: 'https://img/provider.png',
            plot: 'Plot',
            releaseDate: '2020-01-01',
            rating: '7.5',
            duration: '120',
          ),
        ],
      );

      final row = rows.first;
      expect(row.displayTitle, 'Fallback Movie');
      expect(row.metadata.logo, 'https://img/fallback.png');
      expect(row.metadata.plot, 'Plot');
      expect(row.metadata.releaseDate, '2020-01-01');
      expect(row.metadata.rating, '7.5');
      expect(row.metadata.duration, '120');
      expect(row.playbackChannelName, 'Fallback Movie');
    });

    test('resolve_fallsBackToStateWhenProviderMissing', () {
      final rows = const WatchingNowVodResolver().resolveForAccount(
        states: const [
          WatchingNowVodResolverState(
            categoryId: 'cat-db-1',
            vodId: '200',
            vodName: 'Fallback Movie',
            vodLogo: 'https://img/fallback.png',
            command: 'http://vod/200',
            updatedAt: 200,
          ),
        ],
        providerItems: const [],
      );

      final row = rows.first;
      expect(row.displayTitle, 'Fallback Movie');
      expect(row.metadata.logo, 'https://img/fallback.png');
      expect(row.playbackChannelName, 'Fallback Movie');
    });
  });
}
