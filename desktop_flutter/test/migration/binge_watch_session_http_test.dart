import 'dart:convert';

import 'package:desktop_flutter/backend/binge_watch_session_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpBingeWatchSessionJsonServerTest', () {
    test('rejectsUnsupportedMethodsAndIncompletePayloads', () {
      final handler = _handler(
        accountExists: (_) => true,
        createSession: ({
          required String accountId,
          required String seriesId,
          required String categoryId,
          required String season,
          required List<BingeWatchEpisodeInput> episodes,
          required String? lastWatchedEpisodeId,
        }) => 'token',
      );

      final get = handler.handle(method: 'GET', body: '');
      expect(get.statusCode, 405);

      final missing = handler.handle(method: 'POST', body: jsonEncode({}));
      expect(missing.statusCode, 400);
    });

    test('reportsMissingAccountsAndFailedSessionPreparation', () {
      var createCalls = 0;
      final handler = _handler(
        accountExists: (_) => false,
        createSession:
            ({
              required String accountId,
              required String seriesId,
              required String categoryId,
              required String season,
              required List<BingeWatchEpisodeInput> episodes,
              required String? lastWatchedEpisodeId,
            }) {
              createCalls++;
              return 'token';
            },
      );

      final response = handler.handle(
        method: 'POST',
        body: _requestBody(
          accountId: 'missing',
          seriesId: 'series',
          season: '1',
        ),
      );

      expect(response.statusCode, 404);
      expect(createCalls, 0);
    });

    test('createsSessionAndReturnsPlaylistUrl', () {
      final received = <String, Object?>{};
      final handler = _handler(
        accountExists: (id) => id == 'account-1',
        lastWatchedEpisode: (_, _, _) => null,
        createSession:
            ({
              required String accountId,
              required String seriesId,
              required String categoryId,
              required String season,
              required List<BingeWatchEpisodeInput> episodes,
              required String? lastWatchedEpisodeId,
            }) {
              received.addAll({
                'accountId': accountId,
                'seriesId': seriesId,
                'categoryId': categoryId,
                'season': season,
                'episodes': episodes,
                'lastWatchedEpisodeId': lastWatchedEpisodeId,
              });
              return 'token';
            },
        buildPlaylistUrl: (token) =>
            'http://localhost/bingewatch.m3u8?token=$token',
      );

      final response = handler.handle(
        method: 'POST',
        body: _requestBody(
          accountId: 'account-1',
          seriesId: 'series',
          season: '1',
          categoryId: 'category',
          episode: _episode('episode-1', 'Episode 1'),
        ),
      );

      expect(response.statusCode, 200);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      expect(body['status'], 'ok');
      expect(body['token'], 'token');
      expect(
        body['playlistUrl'],
        'http://localhost/bingewatch.m3u8?token=token',
      );
      expect(received['accountId'], 'account-1');
      expect(received['seriesId'], 'series');
      expect(received['categoryId'], 'category');
      expect(received['season'], '1');
      expect(received['lastWatchedEpisodeId'], isNull);
      final episodes = received['episodes'] as List<BingeWatchEpisodeInput>;
      expect(episodes.single.channelId, 'episode-1');
      expect(episodes.single.name, 'Episode 1');
    });

    test('reportsWhenTheServiceCannotCreateASession', () {
      final handler = _handler(
        accountExists: (_) => true,
        createSession: ({
          required String accountId,
          required String seriesId,
          required String categoryId,
          required String season,
          required List<BingeWatchEpisodeInput> episodes,
          required String? lastWatchedEpisodeId,
        }) => '',
      );

      final response = handler.handle(
        method: 'POST',
        body: _requestBody(
          accountId: 'account-2',
          seriesId: 'series',
          season: '1',
          categoryId: '',
          episode: _episode('episode-2', 'Episode 2'),
        ),
      );

      expect(response.statusCode, 422);
    });
  });
}

BingeWatchSessionHttpHandler _handler({
  required bool Function(String accountId) accountExists,
  required String Function({
    required String accountId,
    required String seriesId,
    required String categoryId,
    required String season,
    required List<BingeWatchEpisodeInput> episodes,
    required String? lastWatchedEpisodeId,
  })
  createSession,
  String? Function(String, String, String)? lastWatchedEpisode,
  String Function(String token)? buildPlaylistUrl,
}) => BingeWatchSessionHttpHandler(
  accountExists: accountExists,
  lastWatchedEpisode: lastWatchedEpisode ?? (_, _, _) => null,
  createSession: createSession,
  buildPlaylistUrl:
      buildPlaylistUrl ??
      (token) => 'http://localhost/bingewatch.m3u8?token=$token',
);

String _requestBody({
  required String accountId,
  required String seriesId,
  required String season,
  String categoryId = 'category',
  BingeWatchEpisodeInput? episode,
}) => jsonEncode({
  'accountId': accountId,
  'seriesId': seriesId,
  'season': season,
  'categoryId': categoryId,
  'episodes': [
    jsonEncode((episode ?? _episode('episode', 'Episode')).toJson()),
  ],
});

BingeWatchEpisodeInput _episode(String channelId, String name) => (
  channelId: channelId,
  name: name,
  season: '1',
  episodeNumber: '',
  command: 'cmd://$channelId',
);

extension on BingeWatchEpisodeInput {
  Map<String, String> toJson() => {
    'channelId': channelId,
    'name': name,
    'season': season,
    'episodeNum': episodeNumber,
    'cmd': command,
  };
}
