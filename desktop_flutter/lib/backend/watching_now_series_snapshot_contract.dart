import 'dart:convert';

class SnapshotEpisodeInfo {
  const SnapshotEpisodeInfo({
    this.movieImage,
    this.plot,
    this.releaseDate,
    this.rating,
    this.duration,
  });

  final String? movieImage;
  final String? plot;
  final String? releaseDate;
  final String? rating;
  final String? duration;
}

class SnapshotEpisode {
  const SnapshotEpisode({
    required this.id,
    required this.title,
    required this.command,
    required this.season,
    required this.episodeNumber,
    required this.info,
  });

  final String id;
  final String title;
  final String command;
  final String season;
  final String episodeNumber;
  final SnapshotEpisodeInfo info;
}

class SnapshotChannel {
  const SnapshotChannel({
    required this.name,
    required this.description,
    this.id,
    this.command,
    this.season,
    this.episodeNumber,
    this.info = const SnapshotEpisodeInfo(),
  });

  final String name;
  final String description;
  final String? id;
  final String? command;
  final String? season;
  final String? episodeNumber;
  final SnapshotEpisodeInfo info;
}

class SnapshotSeries {
  const SnapshotSeries({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.categoryDbId,
    required this.title,
    required this.poster,
    required this.episodes,
    required this.updatedAt,
    this.episodesJson,
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String categoryDbId;
  final String title;
  final String poster;
  final List<SnapshotEpisode> episodes;
  final int updatedAt;
  final String? episodesJson;
}

/// Isolated snapshot rows used as the future Dart database adapter's fixture.
class SeriesSnapshotDatabaseFixture {
  const SeriesSnapshotDatabaseFixture(this.rows);

  final List<SnapshotSeries> rows;
}

class SeriesSnapshotServiceContract {
  SeriesSnapshotServiceContract(SeriesSnapshotDatabaseFixture database)
    : database = database,
      _rows = List<SnapshotSeries>.of(database.rows);

  final SeriesSnapshotDatabaseFixture database;
  final List<SnapshotSeries> _rows;

  void save({
    required String? accountId,
    required String categoryId,
    required String seriesId,
    required String categoryDbId,
    required String title,
    required String poster,
    required List<SnapshotEpisode> episodes,
  }) {
    final account = _normalize(accountId);
    final rawSeries = _normalize(seriesId);
    if (account.isEmpty || rawSeries.isEmpty || episodes.isEmpty) return;

    final payload = <Map<String, Object?>>[];
    for (final episode in episodes) {
      if (_normalize(episode.id).isEmpty) continue;
      final episodeInfo = episode.info;
      final episodeJson = <String, Object?>{
        'id': episode.id,
        'title': episode.title,
        'cmd': episode.command,
        'season': episode.season,
        'episodeNum': episode.episodeNumber,
        'info': _infoToJson(episodeInfo),
      };
      payload.add({
        'channelId': episode.id,
        'name': episode.title,
        'cmd': episode.command,
        'season': episode.season,
        'episodeNum': episode.episodeNumber,
        'extraJson': jsonEncode(episodeJson),
        'logo': episodeInfo.movieImage,
        'description': episodeInfo.plot,
        'releaseDate': episodeInfo.releaseDate,
        'rating': episodeInfo.rating,
        'duration': episodeInfo.duration,
      });
    }
    if (payload.isEmpty) return;

    final normalizedCategory = _normalize(categoryId);
    final canonicalSeries = _canonicalSeriesId(rawSeries);
    final row = SnapshotSeries(
      accountId: account,
      categoryId: normalizedCategory,
      seriesId: canonicalSeries,
      categoryDbId: _normalize(categoryDbId),
      title: _normalize(title),
      poster: _normalize(poster),
      episodes: List<SnapshotEpisode>.unmodifiable(episodes),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      episodesJson: jsonEncode(payload),
    );
    final existing = _rows.indexWhere(
      (candidate) =>
          candidate.accountId == account &&
          candidate.categoryId == normalizedCategory &&
          candidate.seriesId == canonicalSeries,
    );
    if (existing < 0) {
      _rows.add(row);
    } else {
      _rows[existing] = row;
    }
  }

  void saveChannels({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required String categoryDbId,
    required String title,
    required String poster,
    required List<SnapshotChannel> channels,
  }) {
    if (channels.isEmpty) return;
    final episodes = <SnapshotEpisode>[];
    for (final channel in channels) {
      final id = _normalize(channel.id);
      if (id.isEmpty) continue;
      episodes.add(
        SnapshotEpisode(
          id: id,
          title: channel.name,
          command: channel.command ?? '',
          season: channel.season ?? '',
          episodeNumber: channel.episodeNumber ?? '',
          info: channel.info,
        ),
      );
    }
    save(
      accountId: accountId,
      categoryId: categoryId,
      seriesId: seriesId,
      categoryDbId: categoryDbId,
      title: title,
      poster: poster,
      episodes: episodes,
    );
  }

  SnapshotSeries? getSnapshot(
    String accountId,
    String categoryId,
    String seriesId,
  ) {
    if (_normalize(accountId).isEmpty || _normalize(seriesId).isEmpty) {
      return null;
    }
    final account = _normalize(accountId);
    final normalizedCategory = _normalize(categoryId);
    final candidates = _seriesIdCandidates(seriesId);
    for (final candidateId in candidates) {
      for (final row in _rows) {
        if (row.accountId == account &&
            row.categoryId == normalizedCategory &&
            row.seriesId == candidateId) {
          return row;
        }
      }
    }

    SnapshotSeries? latest;
    for (final candidateId in candidates) {
      for (final row in _rows) {
        if (row.accountId == account &&
            row.seriesId == candidateId &&
            (latest == null || row.updatedAt > latest.updatedAt)) {
          latest = row;
        }
      }
    }
    return latest;
  }

  List<SnapshotEpisode> loadEpisodeList(
    String accountId,
    String categoryId,
    String seriesId,
  ) {
    final snapshot = getSnapshot(accountId, categoryId, seriesId);
    final channels = _readChannels(snapshot);
    return channels.map(_channelToEpisode).whereType<SnapshotEpisode>().toList();
  }

  List<SnapshotChannel> loadChannels(
    String accountId,
    String categoryId,
    String seriesId,
  ) {
    return _readChannels(getSnapshot(accountId, categoryId, seriesId))
        .map((channel) => SnapshotChannel(
              name: _stringValue(channel['name']),
              description: _stringValue(channel['description']),
              id: _stringValue(channel['channelId']),
              command: _stringValue(channel['cmd']),
              season: _stringValue(channel['season']),
              episodeNumber: _stringValue(channel['episodeNum']),
              info: SnapshotEpisodeInfo(
                movieImage: _nullableString(channel['logo']),
                plot: _nullableString(channel['description']),
                releaseDate: _nullableString(channel['releaseDate']),
                rating: _nullableString(channel['rating']),
                duration: _nullableString(channel['duration']),
              ),
            ))
        .toList();
  }

  void clear(String accountId, String categoryId, String seriesId) =>
      _clear(accountId, categoryId, seriesId);

  void _clear(String accountId, String categoryId, String seriesId) {
    if (_normalize(accountId).isEmpty || _normalize(seriesId).isEmpty) return;
    final account = _normalize(accountId);
    final normalizedCategory = _normalize(categoryId);
    final candidates = _seriesIdCandidates(seriesId).toSet();
    _rows.removeWhere((row) =>
        row.accountId == account &&
        ((row.categoryId == normalizedCategory &&
                row.seriesId == _canonicalSeriesId(seriesId)) ||
            candidates.contains(row.seriesId)));
  }

  List<Map<String, Object?>> _readChannels(SnapshotSeries? snapshot) {
    final json = snapshot?.episodesJson;
    if (json == null || json.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List) return const [];
      final channels = <Map<String, Object?>>[];
      for (final item in decoded) {
        final value = item is String ? jsonDecode(item) : item;
        if (value is Map) {
          channels.add(Map<String, Object?>.from(value));
        }
      }
      return channels;
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  SnapshotEpisode? _channelToEpisode(Map<String, Object?> channel) {
    final extraJson = channel['extraJson'];
    Map<String, Object?>? parsed;
    if (extraJson is String && extraJson.trim().isNotEmpty) {
      try {
        final value = jsonDecode(extraJson);
        if (value is Map) parsed = Map<String, Object?>.from(value);
      } on FormatException {
        parsed = null;
      } on TypeError {
        parsed = null;
      }
    }
    final info = parsed?['info'];
    final parsedInfo = info is Map ? Map<String, Object?>.from(info) : const <String, Object?>{};
    final id = _stringValue(parsed?['id'] ?? channel['channelId']);
    if (id.trim().isEmpty) return null;
    return SnapshotEpisode(
      id: id,
      title: _stringValue(parsed?['title'] ?? channel['name']),
      command: _stringValue(parsed?['cmd'] ?? channel['cmd']),
      season: _stringValue(parsed?['season'] ?? channel['season']),
      episodeNumber: _stringValue(parsed?['episodeNum'] ?? channel['episodeNum']),
      info: SnapshotEpisodeInfo(
        movieImage: _nullableString(parsedInfo['movieImage'] ?? channel['logo']),
        plot: _nullableString(parsedInfo['plot'] ?? channel['description']),
        releaseDate: _nullableString(parsedInfo['releaseDate'] ?? channel['releaseDate']),
        rating: _nullableString(parsedInfo['rating'] ?? channel['rating']),
        duration: _nullableString(parsedInfo['duration'] ?? channel['duration']),
      ),
    );
  }

  Map<String, Object?> _infoToJson(SnapshotEpisodeInfo info) => {
        'movieImage': info.movieImage,
        'plot': info.plot,
        'releaseDate': info.releaseDate,
        'rating': info.rating,
        'duration': info.duration,
      };

  String _normalize(String? value) => value?.trim() ?? '';

  String _canonicalSeriesId(String value) {
    final raw = _normalize(value);
    if (!raw.contains(':')) return raw;
    for (final part in raw.split(':').reversed) {
      final normalized = _normalize(part);
      if (normalized.isNotEmpty) return normalized;
    }
    return raw;
  }

  List<String> _seriesIdCandidates(String value) {
    final raw = _normalize(value);
    if (raw.isEmpty) return const [];
    final candidates = <String>{_canonicalSeriesId(raw)};
    if (raw.contains(':')) {
      candidates.addAll(raw.split(':').map(_normalize).where((part) => part.isNotEmpty));
    } else {
      candidates.add('$raw:$raw');
    }
    candidates.add(raw);
    return candidates.toList();
  }

  String _stringValue(Object? value) => value == null ? '' : '$value';

  String? _nullableString(Object? value) => value == null ? null : '$value';
}
