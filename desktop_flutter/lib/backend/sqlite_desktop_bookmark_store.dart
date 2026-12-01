import 'dart:convert';

import 'bookmark_resolver.dart';
import 'sqlite_database.dart';

/// Durable saved-bookmark operations with Java's ordering and DTO contract.
class SqliteDesktopBookmarkStore {
  const SqliteDesktopBookmarkStore({required this.database});

  final SqliteDatabase database;

  List<Map<String, Object?>> page({
    required int offset,
    required int limit,
    String? categoryId,
  }) {
    final category = categoryId?.trim() ?? '';
    final rows = database.query(
      'SELECT b.id, b.categoryId, b.channelId, b.channelName, b.categoryTitle, '
      'b.accountName, b.logo, b.cmd, b.serverPortalUrl, b.drmType, '
      'b.drmLicenseUrl, b.clearKeysJson, b.inputstreamaddon, b.manifestType, '
      'b.categoryJson, b.channelJson, b.vodJson, b.seriesJson, '
      'COALESCE(NULLIF(b.accountAction, \'\'), \'itv\') AS accountAction '
      'FROM Bookmark b LEFT JOIN '
      '(SELECT bookmark_db_id, MIN(display_order) AS display_order '
      'FROM BookmarkOrder GROUP BY bookmark_db_id) bo '
      'ON b.id = bo.bookmark_db_id '
      '${category.isEmpty ? '' : 'WHERE b.categoryId = ? '}'
      'ORDER BY CASE WHEN bo.display_order IS NULL THEN 1 ELSE 0 END, '
      'bo.display_order ASC, b.id ASC LIMIT ? OFFSET ?',
      [if (category.isNotEmpty) category, limit + 1, offset],
    );
    final resolved = SqliteBookmarkResolutionService(database: database)
        .resolveRows(rows);
    return [
      for (final row in resolved)
        {
          'dbId': '${row['id'] ?? ''}',
          'categoryId': '${row['categoryId'] ?? ''}',
          'channelName': '${row['channelName'] ?? ''}',
          'categoryTitle': '${row['categoryTitle'] ?? ''}',
          'accountName': '${row['accountName'] ?? ''}',
          'logo': '${row['logo'] ?? ''}',
          'isBookmarked': true,
          'playable': '${row['cmd'] ?? ''}'.trim().isNotEmpty,
          'mode': '${row['accountAction'] ?? 'itv'}'.toLowerCase(),
        },
    ];
  }

  bool moveToCategory(String bookmarkId, String categoryId) {
    if (bookmarkId.startsWith('recent:')) {
      return _promoteRecentToCategory(bookmarkId, categoryId);
    }
    final id = int.tryParse(bookmarkId.trim());
    if (id == null || id <= 0) return false;
    final existing = database.query(
      'SELECT id FROM Bookmark WHERE id = ? LIMIT 1',
      [id],
    );
    if (existing.isEmpty) return false;
    final category = categoryId.trim();
    if (category.isNotEmpty &&
        database.query('SELECT id FROM BookmarkCategory WHERE id = ? LIMIT 1', [
          int.tryParse(category) ?? -1,
        ]).isEmpty) {
      return false;
    }
    database.execute('UPDATE Bookmark SET categoryId = ? WHERE id = ?', [
      category.isEmpty ? null : category,
      id,
    ]);
    return true;
  }

  bool delete(String bookmarkId) {
    if (bookmarkId.startsWith('recent:')) {
      final recentId = int.tryParse(bookmarkId.substring('recent:'.length));
      if (recentId == null || recentId <= 0) return false;
      return database.execute('DELETE FROM BookmarkPlayHistory WHERE id = ?', [
            recentId,
          ]) >
          0;
    }
    final id = int.tryParse(bookmarkId.trim());
    if (id == null || id <= 0) return false;
    final exists = database.query(
      'SELECT id FROM Bookmark WHERE id = ? LIMIT 1',
      [id],
    );
    if (exists.isEmpty) return false;
    database.transaction(() {
      database.execute('DELETE FROM Bookmark WHERE id = ?', [id]);
      database.execute('DELETE FROM BookmarkOrder WHERE bookmark_db_id = ?', [
        bookmarkId,
      ]);
    });
    return true;
  }

  bool _promoteRecentToCategory(String recentBookmarkId, String categoryId) {
    final recentId = int.tryParse(recentBookmarkId.substring('recent:'.length));
    if (recentId == null || recentId <= 0) return false;
    final category = categoryId.trim();
    if (category.isNotEmpty &&
        database.query('SELECT id FROM BookmarkCategory WHERE id = ? LIMIT 1', [
          int.tryParse(category) ?? -1,
        ]).isEmpty) {
      return false;
    }
    final rows = database.query(
      'SELECT accountName, accountAction, channelId, snapshotJson '
      'FROM BookmarkPlayHistory WHERE id = ? LIMIT 1',
      [recentId],
    );
    if (rows.isEmpty) return false;
    Map<String, Object?> snapshot;
    try {
      final decoded = jsonDecode('${rows.single['snapshotJson'] ?? ''}');
      if (decoded is! Map) return false;
      snapshot = Map<String, Object?>.from(decoded);
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
    final accountName = '${rows.single['accountName'] ?? ''}';
    final channelId = '${rows.single['channelId'] ?? ''}';
    final accountAction = '${rows.single['accountAction'] ?? 'itv'}';
    if (accountName.isEmpty || channelId.isEmpty) return false;
    final matches = database.query(
      'SELECT id FROM Bookmark WHERE accountName = ? AND channelId = ? '
      "AND COALESCE(NULLIF(accountAction, ''), 'itv') = ? "
      'ORDER BY CAST(id AS INTEGER) LIMIT 1',
      [accountName, channelId, accountAction],
    );
    if (matches.isNotEmpty) {
      database.execute('UPDATE Bookmark SET categoryId = ? WHERE id = ?', [
        category.isEmpty ? null : category,
        matches.single['id'],
      ]);
      return true;
    }
    final newBookmark = <String, Object?>{
      'accountName': accountName,
      'categoryTitle': snapshot['categoryTitle'] ?? '',
      'channelId': channelId,
      'channelName': snapshot['channelName'] ?? '',
      'logo': snapshot['logo'] ?? '',
      'cmd': snapshot['cmd'] ?? '',
      'serverPortalUrl': snapshot['serverPortalUrl'] ?? '',
      'categoryId': category.isEmpty ? null : category,
      'accountAction': accountAction,
      'drmType': snapshot['drmType'] ?? '',
      'drmLicenseUrl': snapshot['drmLicenseUrl'] ?? '',
      'clearKeysJson': snapshot['clearKeysJson'] ?? '',
      'inputstreamaddon': snapshot['inputstreamaddon'] ?? '',
      'manifestType': snapshot['manifestType'] ?? '',
      'categoryJson': snapshot['categoryJson'] ?? '',
      'channelJson': snapshot['channelJson'] ?? '',
      'vodJson': snapshot['vodJson'] ?? '',
      'seriesJson': snapshot['seriesJson'] ?? '',
    };
    const columns = [
      'accountName',
      'categoryTitle',
      'channelId',
      'channelName',
      'logo',
      'cmd',
      'serverPortalUrl',
      'categoryId',
      'accountAction',
      'drmType',
      'drmLicenseUrl',
      'clearKeysJson',
      'inputstreamaddon',
      'manifestType',
      'categoryJson',
      'channelJson',
      'vodJson',
      'seriesJson',
    ];
    database.execute(
      'INSERT INTO Bookmark (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')})',
      [for (final column in columns) newBookmark[column]],
    );
    final id =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    final maxOrder = database
        .query(
          'SELECT COALESCE(MAX(display_order), 0) AS maxOrder FROM BookmarkOrder',
        )
        .single['maxOrder'];
    database.execute(
      'INSERT INTO BookmarkOrder(bookmark_db_id, category_id, display_order) '
      'VALUES (?, ?, ?)',
      [id, category.isEmpty ? null : category, (maxOrder as int) + 1],
    );
    return true;
  }

  Map<String, Object?>? addCachedLiveChannel({
    required String accountId,
    required String categoryDbId,
    required String channelDbId,
    required String bookmarkCategoryId,
  }) {
    final accountKey = int.tryParse(accountId.trim());
    final categoryKey = int.tryParse(categoryDbId.trim());
    final channelKey = int.tryParse(channelDbId.trim());
    if (accountKey == null || categoryKey == null || channelKey == null) {
      return null;
    }
    final accountRows = database.query(
      'SELECT accountName, type, cacheEnabled, serverPortalUrl, url '
      'FROM Account WHERE id = ? LIMIT 1',
      [accountKey],
    );
    if (accountRows.isEmpty) return null;
    final account = accountRows.single;
    final cacheEnabled = const {
      '1',
      'true',
    }.contains('${account['cacheEnabled']}'.toLowerCase());
    if (!cacheEnabled) return null;
    final categoryRows = database.query(
      'SELECT id, categoryId, title FROM Category '
      'WHERE id = ? AND accountId = ? AND accountType = ? LIMIT 1',
      [categoryKey, '$accountKey', 'itv'],
    );
    final channelRows = database.query(
      'SELECT id, channelId, categoryId, name, cmd, logo, drmType, '
      'drmLicenseUrl, clearKeysJson, inputstreamaddon, manifestType '
      'FROM Channel WHERE id = ? AND categoryId = ? LIMIT 1',
      [channelKey, '$categoryKey'],
    );
    if (categoryRows.isEmpty || channelRows.isEmpty) return null;
    final favoriteCategoryId = bookmarkCategoryId.trim();
    if (favoriteCategoryId.isNotEmpty &&
        database.query('SELECT id FROM BookmarkCategory WHERE id = ? LIMIT 1', [
          int.tryParse(favoriteCategoryId) ?? -1,
        ]).isEmpty) {
      return null;
    }
    final channel = channelRows.single;
    final providerChannelId = '${channel['channelId'] ?? ''}'.trim();
    final title = '${channel['name'] ?? ''}'.trim();
    if (providerChannelId.isEmpty || title.isEmpty) return null;
    final accountName = '${account['accountName'] ?? ''}';
    final duplicate = database.query(
      'SELECT id FROM Bookmark WHERE accountName = ? AND channelId = ? '
      "AND COALESCE(NULLIF(accountAction, ''), 'itv') = 'itv' LIMIT 1",
      [accountName, providerChannelId],
    );
    if (duplicate.isNotEmpty) {
      return {'action': 'exists', 'bookmarkId': '${duplicate.single['id']}'};
    }
    final category = categoryRows.single;
    database.execute(
      'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, serverPortalUrl, categoryId, accountAction, drmType, drmLicenseUrl, clearKeysJson, inputstreamaddon, manifestType, categoryJson, channelJson) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        accountName,
        '${category['title'] ?? ''}',
        providerChannelId,
        title,
        '${channel['logo'] ?? ''}',
        '${channel['cmd'] ?? ''}',
        '${account['serverPortalUrl'] ?? account['url'] ?? ''}',
        favoriteCategoryId.isEmpty ? null : favoriteCategoryId,
        'itv',
        '${channel['drmType'] ?? ''}',
        '${channel['drmLicenseUrl'] ?? ''}',
        '${channel['clearKeysJson'] ?? ''}',
        '${channel['inputstreamaddon'] ?? ''}',
        '${channel['manifestType'] ?? ''}',
        jsonEncode({
          'categoryId': '${category['categoryId'] ?? ''}',
          'title': '${category['title'] ?? ''}',
        }),
        jsonEncode({
          'channelId': providerChannelId,
          'name': title,
          'cmd': '${channel['cmd'] ?? ''}',
          'logo': '${channel['logo'] ?? ''}',
          'drmType': '${channel['drmType'] ?? ''}',
          'drmLicenseUrl': '${channel['drmLicenseUrl'] ?? ''}',
          'clearKeysJson': '${channel['clearKeysJson'] ?? ''}',
          'inputstreamaddon': '${channel['inputstreamaddon'] ?? ''}',
          'manifestType': '${channel['manifestType'] ?? ''}',
        }),
      ],
    );
    final bookmarkId =
        '${database.query('SELECT last_insert_rowid() AS id').single['id']}';
    final maxOrder = database
        .query(
          'SELECT COALESCE(MAX(display_order), 0) AS maxOrder FROM BookmarkOrder',
        )
        .single['maxOrder'];
    database.execute(
      'INSERT INTO BookmarkOrder(bookmark_db_id, category_id, display_order) VALUES (?, ?, ?)',
      [
        bookmarkId,
        favoriteCategoryId.isEmpty ? null : favoriteCategoryId,
        (maxOrder as int) + 1,
      ],
    );
    return {'action': 'saved', 'bookmarkId': bookmarkId};
  }
}
