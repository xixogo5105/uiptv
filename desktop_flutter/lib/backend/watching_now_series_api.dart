import 'dart:convert';

import 'playback_selection_store.dart';
import 'watching_now_json.dart';

class WatchingNowSeriesApi {
  const WatchingNowSeriesApi({
    this.playbackStore = const DesktopWatchingNowPlaybackStore(),
  });

  final DesktopWatchingNowPlaybackStore playbackStore;

  Map<String, Object?> list({
    required List<WatchingNowJsonRow> rows,
    required int offset,
    required int limit,
    String search = '',
  }) {
    if (offset < 0 || limit < 1 || limit > 200) {
      return const {'status': 400, 'series': <Object?>[], 'hasMoreSeries': false};
    }
    final latest = <String, WatchingNowJsonRow>{};
    for (final row in rows) {
      final key = '${row.accountId}|${row.seriesId}';
      final current = latest[key];
      if (current == null || row.updatedAt > current.updatedAt) latest[key] = row;
    }
    final normalizedSearch = search.trim().toLowerCase();
    final filtered = latest.values.where((row) {
      if (normalizedSearch.isEmpty) return true;
      return [row.seriesTitle, row.episodeName, row.accountName]
          .any((value) => value.toLowerCase().contains(normalizedSearch));
    }).toList()
      ..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    final hasMore = offset + limit < filtered.length;
    final page = offset >= filtered.length
        ? const <WatchingNowJsonRow>[]
        : filtered.skip(offset).take(limit).toList();
    final items = [
      for (final row in page)
        _safeSummary(row),
    ];
    return {
      'status': 200,
      'series': items,
      'hasMoreSeries': hasMore,
    };
  }

  Map<String, Object?> _safeSummary(WatchingNowJsonRow row) {
    final title = row.seriesTitle == row.seriesId ? '' : row.seriesTitle;
    final playbackId = playbackStore.registerSeries((
      accountId: row.accountId,
      accountName: row.accountName,
      accountType: row.accountType,
      categoryId: row.categoryId,
      categoryDbId: row.categoryDatabaseId,
      seriesId: row.seriesId,
      episodeId: row.episodeId,
      episodeName: row.episodeName,
      season: row.season,
      episodeNumber: row.episodeNumber.toString(),
      episodeNum: row.episodeNumber,
      seriesTitle: title,
      seriesPoster: row.seriesPoster,
      updatedAt: row.updatedAt,
    ));
    return {
      'accountName': row.accountName,
      'seriesTitle': title,
      'seriesPoster': row.seriesPoster,
      'episodeName': row.episodeName,
      'season': row.season,
      'episodeNum': row.episodeNumber,
      'updatedAt': row.updatedAt,
      if (playbackId.isNotEmpty) 'playbackId': playbackId,
    };
  }
}

String watchingNowSeriesResponseBody(Map<String, Object?> response) =>
    jsonEncode(response);
