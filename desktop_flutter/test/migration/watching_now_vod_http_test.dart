import 'package:desktop_flutter/backend/watching_now_vod_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpWatchingNowVodJsonServerTest', () {
    test('handle_returnsSortedVodRows_withProviderMetadata', () {
      const states = [
        WatchingNowVodState(
          vodId: 'vod-1',
          vodName: 'Fallback One',
          vodLogo: 'https://img/vod-1.png',
          command: 'http://vod/vod-1',
          updatedAt: 100,
        ),
        WatchingNowVodState(
          vodId: 'vod-2',
          vodName: 'Fallback Two',
          vodLogo: 'https://img/vod-2.png',
          command: 'http://vod/vod-2',
          updatedAt: 200,
        ),
      ];
      const providers = [
        WatchingNowVodProviderItem(
          vodId: 'vod-1',
          name: 'Provider One',
          logo: 'https://img/one.png',
          plot: 'Plot One',
          releaseDate: '2021',
          rating: '7.1',
          duration: '101',
        ),
        WatchingNowVodProviderItem(
          vodId: 'vod-2',
          name: 'Provider Two',
          logo: 'https://img/two.png',
          plot: 'Plot Two',
          releaseDate: '2022',
          rating: '8.2',
          duration: '120',
        ),
      ];

      final response = const WatchingNowVodHttpHandler().handle(
        method: 'GET',
        states: states,
        providerItems: providers,
      );

      expect(response.statusCode, 200);
      expect(response.rows, hasLength(2));
      final first = response.rows.first;
      expect(first['vodId'], 'vod-2');
      expect(first['vodName'], 'Fallback Two');
      expect(first['vodLogo'], 'https://img/vod-2.png');
      expect(first['plot'], 'Plot Two');
      expect(first['releaseDate'], '2022');
      expect(first['rating'], '8.2');
      expect(first['duration'], '120');
      expect(first['updatedAt'], 200);
      expect(first, contains('playItem'));
      final second = response.rows[1];
      expect(second['vodId'], 'vod-1');
      expect(second['vodName'], 'Fallback One');
    });

    test('handle_keepsFallbackRows_whenProviderMissing_andRejectsNonGet', () {
      const states = [
        WatchingNowVodState(
          vodId: 'vod-missing',
          vodName: 'Missing Title',
          vodLogo: 'https://img/vod-missing.png',
          command: 'http://vod/vod-missing',
          updatedAt: 50,
        ),
      ];
      const handler = WatchingNowVodHttpHandler();

      final getResponse = handler.handle(
        method: 'GET',
        states: states,
        providerItems: const [],
      );
      expect(getResponse.statusCode, 200);
      expect(getResponse.rows, hasLength(1));
      expect(getResponse.rows.single['vodId'], 'vod-missing');
      expect(getResponse.rows.single['vodName'], 'Missing Title');
      expect(getResponse.rows.single, contains('playItem'));

      final postResponse = handler.handle(
        method: 'POST',
        states: states,
        providerItems: const [],
      );
      expect(postResponse.statusCode, 405);
    });
  });
}
