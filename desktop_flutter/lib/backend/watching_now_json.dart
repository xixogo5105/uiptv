import 'dart:convert';

class WatchingNowJsonRow {
  const WatchingNowJsonRow({
    required this.accountId,
    required this.accountName,
    required this.accountType,
    required this.categoryId,
    required this.categoryDatabaseId,
    required this.seriesId,
    required this.episodeId,
    required this.episodeName,
    required this.season,
    required this.episodeNumber,
    required this.seriesTitle,
    required this.seriesPoster,
    required this.updatedAt,
  });

  final String accountId;
  final String accountName;
  final String accountType;
  final String categoryId;
  final String categoryDatabaseId;
  final String seriesId;
  final String episodeId;
  final String episodeName;
  final String season;
  final int episodeNumber;
  final String seriesTitle;
  final String seriesPoster;
  final int updatedAt;
}

typedef WatchingNowJsonResponse = ({int statusCode, String body});

class WatchingNowJsonHandler {
  const WatchingNowJsonHandler({required this.listSeriesRows});

  final List<WatchingNowJsonRow> Function() listSeriesRows;

  WatchingNowJsonResponse handle() {
    final latestByKey = <String, WatchingNowJsonRow>{};
    for (final row in listSeriesRows()) {
      final key = '${row.accountId}|${row.seriesId}';
      final current = latestByKey[key];
      if (current == null || row.updatedAt > current.updatedAt) {
        latestByKey[key] = row;
      }
    }
    final rows = latestByKey.values.toList()
      ..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    return (
      statusCode: 200,
      body: jsonEncode(rows.map(_toJson).toList(growable: false)),
    );
  }

  Map<String, Object?> _toJson(WatchingNowJsonRow row) => {
    'key': '${row.accountId}|${row.seriesId}',
    'accountId': row.accountId,
    'accountName': row.accountName,
    'accountType': row.accountType,
    'categoryId': row.categoryId,
    'categoryDbId': row.categoryDatabaseId,
    'seriesId': row.seriesId,
    'episodeId': row.episodeId,
    'episodeName': row.episodeName,
    'season': row.season,
    'episodeNum': row.episodeNumber,
    'seriesTitle': row.seriesTitle,
    'seriesPoster': row.seriesPoster,
    'updatedAt': row.updatedAt,
  };
}
