import 'dart:convert';

import 'sqlite_database.dart';

/// Reads and mutates the bounded Java-compatible local playback history.
class SqliteRecentBookmarkStore {
  const SqliteRecentBookmarkStore({required this.database});

  static const int maxItems = 25;

  final SqliteDatabase database;

  List<Map<String, Object?>> list() {
    final rows = database.query(
      'SELECT id, accountName, accountAction, channelId, snapshotJson '
      'FROM BookmarkPlayHistory '
      'ORDER BY playCount DESC, lastPlayedAt DESC, id DESC LIMIT ?',
      [maxItems],
    );
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      final accountName = '${row['accountName'] ?? ''}';
      final accountAction = '${row['accountAction'] ?? 'itv'}';
      final channelId = '${row['channelId'] ?? ''}';
      final saved = database.query(
        'SELECT id, categoryTitle, channelName, logo, cmd, categoryId '
        'FROM Bookmark WHERE accountName = ? AND channelId = ? '
        "AND COALESCE(NULLIF(accountAction, ''), 'itv') = ? "
        'ORDER BY CAST(id AS INTEGER) LIMIT 1',
        [accountName, channelId, accountAction],
      );

      final snapshot = _decodeSnapshot(row['snapshotJson']);
      final savedBookmark = saved.isNotEmpty;
      final current = savedBookmark ? saved.single : snapshot;
      if (current == null) continue;
      final currentId = savedBookmark
          ? '${current['id'] ?? ''}'
          : 'recent:${row['id']}';
      result.add({
        'dbId': currentId,
        'categoryId': '${current['categoryId'] ?? ''}',
        'channelName': '${current['channelName'] ?? ''}',
        'categoryTitle': '${current['categoryTitle'] ?? ''}',
        'accountName': accountName,
        'logo': '${current['logo'] ?? ''}',
        'isBookmarked': savedBookmark,
        'playable': '${current['cmd'] ?? ''}'.trim().isNotEmpty,
        'mode': accountAction.toLowerCase(),
      });
    }
    return result;
  }

  void clear() {
    database.execute('DELETE FROM BookmarkPlayHistory');
  }

  bool remove(String recentBookmarkId) {
    if (!recentBookmarkId.startsWith('recent:')) return false;
    final id = int.tryParse(recentBookmarkId.substring('recent:'.length));
    if (id == null || id <= 0) return false;
    return database.execute('DELETE FROM BookmarkPlayHistory WHERE id = ?', [
          id,
        ]) >
        0;
  }

  Map<String, Object?>? _decodeSnapshot(Object? raw) {
    try {
      final value = jsonDecode('${raw ?? ''}');
      return value is Map ? Map<String, Object?>.from(value) : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}
