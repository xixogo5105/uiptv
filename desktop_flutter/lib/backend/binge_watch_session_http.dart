import 'dart:convert';

typedef BingeWatchEpisodeInput = ({
  String channelId,
  String name,
  String season,
  String episodeNumber,
  String command,
});
typedef BingeWatchSessionResponse = ({int statusCode, String body});

class BingeWatchSessionHttpHandler {
  const BingeWatchSessionHttpHandler({
    required this.accountExists,
    required this.lastWatchedEpisode,
    required this.createSession,
    required this.buildPlaylistUrl,
  });

  final bool Function(String accountId) accountExists;
  final String? Function(String accountId, String categoryId, String seriesId)
  lastWatchedEpisode;
  final String Function({
    required String accountId,
    required String seriesId,
    required String categoryId,
    required String season,
    required List<BingeWatchEpisodeInput> episodes,
    required String? lastWatchedEpisodeId,
  })
  createSession;
  final String Function(String token) buildPlaylistUrl;

  BingeWatchSessionResponse handle({
    required String method,
    required String body,
  }) {
    if (method.toUpperCase() != 'POST') {
      return (statusCode: 405, body: '');
    }

    final request = _readObject(body);
    final accountId = _string(request['accountId']);
    final categoryId = _string(request['categoryId']);
    final seriesId = _string(request['seriesId']);
    final season = _string(request['season']);
    final episodes = _parseEpisodes(request['episodes']);
    if (accountId.isEmpty ||
        seriesId.isEmpty ||
        season.isEmpty ||
        episodes.isEmpty) {
      return _json(400, {
        'status': 'error',
        'message': 'accountId, seriesId, season and episodes are required',
      });
    }

    if (!accountExists(accountId)) {
      return _json(404, {'status': 'error', 'message': 'account not found'});
    }

    final lastWatched = lastWatchedEpisode(accountId, categoryId, seriesId);
    final token = createSession(
      accountId: accountId,
      seriesId: seriesId,
      categoryId: categoryId,
      season: season,
      episodes: episodes,
      lastWatchedEpisodeId: lastWatched,
    );
    if (token.trim().isEmpty) {
      return _json(422, {
        'status': 'error',
        'message': 'unable to prepare binge watch session',
      });
    }

    return _json(200, {
      'status': 'ok',
      'token': token,
      'playlistUrl': buildPlaylistUrl(token),
    });
  }

  Map<String, Object?> _readObject(String body) {
    if (body.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } on FormatException {
      return const {};
    } on TypeError {
      return const {};
    }
    return const {};
  }

  List<BingeWatchEpisodeInput> _parseEpisodes(Object? value) {
    if (value is! List) return const [];
    final episodes = <BingeWatchEpisodeInput>[];
    for (final item in value) {
      try {
        final Object? decoded = item is String ? jsonDecode(item) : item;
        if (decoded is! Map) continue;
        final episode = Map<String, Object?>.from(decoded);
        episodes.add((
          channelId: _string(episode['channelId']),
          name: _string(episode['name']),
          season: _string(episode['season']),
          episodeNumber: _string(
            episode['episodeNum'] ?? episode['episodeNumber'],
          ),
          command: _string(episode['cmd'] ?? episode['command']),
        ));
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return episodes;
  }

  String _string(Object? value) => value?.toString().trim() ?? '';

  BingeWatchSessionResponse _json(int statusCode, Object value) =>
      (statusCode: statusCode, body: jsonEncode(value));
}
