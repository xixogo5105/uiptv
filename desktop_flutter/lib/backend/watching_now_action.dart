import 'dart:convert';

class WatchingNowActionResponse {
  const WatchingNowActionResponse(this.statusCode);

  final int statusCode;
}

class WatchingNowVodActionState {
  const WatchingNowVodActionState({
    required this.accountId,
    required this.categoryId,
    required this.vodId,
    required this.vodName,
    required this.vodCommand,
    required this.vodLogo,
  });

  final String accountId;
  final String categoryId;
  final String vodId;
  final String vodName;
  final String vodCommand;
  final String vodLogo;
}

class WatchingNowVodActionHandler {
  const WatchingNowVodActionHandler({
    required this.accountExists,
    required this.save,
    required this.remove,
  });

  final bool Function(String accountId) accountExists;
  final void Function(WatchingNowVodActionState state) save;
  final void Function(String accountId, String categoryId, String vodId) remove;

  WatchingNowActionResponse handle({
    required String method,
    required String body,
  }) {
    final normalizedMethod = method.toUpperCase();
    if (normalizedMethod == 'POST') {
      final values = _decodeActionBody(body);
      final accountId = _actionValue(values, 'accountId');
      final vodId = _actionValue(values, 'vodId');
      if (accountId.isEmpty || vodId.isEmpty) {
        return const WatchingNowActionResponse(400);
      }
      if (!accountExists(accountId)) {
        return const WatchingNowActionResponse(404);
      }
      save(
        WatchingNowVodActionState(
          accountId: accountId,
          categoryId: _actionValue(values, 'categoryId'),
          vodId: vodId,
          vodName: _actionValue(values, 'vodName'),
          vodCommand: _actionValue(values, 'vodCmd'),
          vodLogo: _actionValue(values, 'vodLogo'),
        ),
      );
      return const WatchingNowActionResponse(200);
    }
    if (normalizedMethod == 'DELETE') {
      final values = _decodeActionBody(body);
      final accountId = _actionValue(values, 'accountId');
      final vodId = _actionValue(values, 'vodId');
      if (accountId.isEmpty || vodId.isEmpty) {
        return const WatchingNowActionResponse(400);
      }
      remove(accountId, _actionValue(values, 'categoryId'), vodId);
      return const WatchingNowActionResponse(200);
    }
    return const WatchingNowActionResponse(405);
  }
}

class WatchingNowSeriesActionRequest {
  const WatchingNowSeriesActionRequest({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.episodeId,
    required this.episodeName,
    required this.season,
    required this.episodeNumber,
    required this.categoryDbId,
    required this.seriesTitle,
    required this.seriesPoster,
    required this.episodes,
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String episodeId;
  final String episodeName;
  final String season;
  final String episodeNumber;
  final String categoryDbId;
  final String seriesTitle;
  final String seriesPoster;
  final List<String> episodes;
}

class WatchingNowSeriesActionState {
  const WatchingNowSeriesActionState({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.episodeId,
    required this.episodeName,
    required this.season,
    required this.episodeNumber,
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String episodeId;
  final String episodeName;
  final String season;
  final String episodeNumber;
}

class WatchingNowSeriesActionSnapshot {
  const WatchingNowSeriesActionSnapshot({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.categoryDbId,
    required this.seriesTitle,
    required this.seriesPoster,
    required this.episodes,
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String categoryDbId;
  final String seriesTitle;
  final String seriesPoster;
  final List<String> episodes;
}

class WatchingNowSeriesActionHandler {
  const WatchingNowSeriesActionHandler({
    required this.accountExists,
    required this.save,
    required this.remove,
  });

  final bool Function(String accountId) accountExists;
  final void Function(
    WatchingNowSeriesActionState state,
    WatchingNowSeriesActionSnapshot snapshot,
  )
  save;
  final void Function(String accountId, String categoryId, String seriesId)
  remove;

  WatchingNowActionResponse handle({
    required String method,
    required String body,
  }) {
    final normalizedMethod = method.toUpperCase();
    if (normalizedMethod == 'POST') {
      final values = _decodeActionBody(body);
      final accountId = _actionValue(values, 'accountId');
      final seriesId = _actionValue(values, 'seriesId');
      final episodeId = _actionValue(values, 'episodeId');
      if (accountId.isEmpty || seriesId.isEmpty || episodeId.isEmpty) {
        return const WatchingNowActionResponse(400);
      }
      if (!accountExists(accountId)) {
        return const WatchingNowActionResponse(404);
      }
      save(
        WatchingNowSeriesActionState(
          accountId: accountId,
          categoryId: _actionValue(values, 'categoryId'),
          seriesId: seriesId,
          episodeId: episodeId,
          episodeName: _actionValue(values, 'episodeName'),
          season: _actionValue(values, 'season'),
          episodeNumber: _actionValue(values, 'episodeNum'),
        ),
        WatchingNowSeriesActionSnapshot(
          accountId: accountId,
          categoryId: _actionValue(values, 'categoryId'),
          seriesId: seriesId,
          categoryDbId: _actionValue(values, 'categoryDbId'),
          seriesTitle: _actionValue(values, 'seriesTitle'),
          seriesPoster: _actionValue(values, 'seriesPoster'),
          episodes: _parseEpisodeSnapshots(values['episodes']),
        ),
      );
      return const WatchingNowActionResponse(200);
    }
    if (normalizedMethod == 'DELETE') {
      final values = _decodeActionBody(body);
      final accountId = _actionValue(values, 'accountId');
      final seriesId = _actionValue(values, 'seriesId');
      if (accountId.isEmpty || seriesId.isEmpty) {
        return const WatchingNowActionResponse(400);
      }
      remove(accountId, _actionValue(values, 'categoryId'), seriesId);
      return const WatchingNowActionResponse(200);
    }
    return const WatchingNowActionResponse(405);
  }
}

Map<String, Object?> _decodeActionBody(String body) {
  if (body.trim().isEmpty) return const {};
  final decoded = jsonDecode(body);
  if (decoded is! Map) {
    throw const FormatException('Expected a JSON object request body');
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

String _actionValue(Map<String, Object?> values, String key) {
  final value = values[key];
  return value == null ? '' : value.toString().trim();
}

List<String> _parseEpisodeSnapshots(Object? rawEpisodes) {
  if (rawEpisodes is! List) return const [];
  final episodes = <String>[];
  for (final raw in rawEpisodes) {
    if (raw == null) continue;
    final encoded = raw is String ? raw : jsonEncode(raw);
    try {
      if (jsonDecode(encoded) is Map) episodes.add(encoded);
    } on FormatException {
      // Java's Channel.fromJson discards entries it cannot decode.
    }
  }
  return episodes;
}
