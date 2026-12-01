import 'sqlite_database.dart';

/// Persists Desktop publication selections in the Java baseline tables.
class SqliteDesktopPublicationStore {
  const SqliteDesktopPublicationStore({required SqliteDatabase database})
    : _database = database;

  static const bookmarksAccountId = '__bookmarks__';
  static const _modes = <String>{
    'original',
    'source-dash-category',
    'category-with-source',
    'multi-group',
  };

  final SqliteDatabase _database;

  Map<String, Object?> read() {
    final accounts = _database.query(
      "SELECT id, accountName FROM Account WHERE type IN ('M3U8_LOCAL', 'M3U8_URL') ORDER BY id",
    );
    final accountIds = _database.query(
      'SELECT accountId FROM PublishedM3uSelection ORDER BY id',
    );
    final categories = _database.query(
      'SELECT accountId, categoryName, selected FROM PublishedM3uCategorySelection ORDER BY id',
    );
    final channels = _database.query(
      'SELECT accountId, categoryName, channelId, selected FROM PublishedM3uChannelSelection ORDER BY id',
    );
    final configuration = _database.query(
      'SELECT publishedM3uCategoryMode FROM Configuration ORDER BY id LIMIT 1',
    );
    final configuredMode = configuration.isEmpty
        ? null
        : '${configuration.single['publishedM3uCategoryMode'] ?? ''}';
    return {
      'accounts': [
        {'id': bookmarksAccountId, 'name': 'Bookmarks'},
        for (final row in accounts)
          {'id': '${row['id']}', 'name': '${row['accountName'] ?? ''}'},
      ],
      'accountIds': [for (final row in accountIds) '${row['accountId']}'],
      'categories': [
        for (final row in categories)
          {
            'accountId': '${row['accountId']}',
            'category': '${row['categoryName']}',
            'selected': _asBool(row['selected']),
          },
      ],
      'channels': [
        for (final row in channels)
          {
            'accountId': '${row['accountId']}',
            'category': '${row['categoryName']}',
            'channelId': '${row['channelId']}',
            'selected': _asBool(row['selected']),
          },
      ],
      'modes': [
        for (final mode in _modes) {'id': mode, 'name': mode},
      ],
      'mode': _modes.contains(configuredMode)
          ? configuredMode
          : 'source-dash-category',
    };
  }

  List<Map<String, Object?>>? playlist(String accountId) {
    final id = accountId.trim();
    final account = _database.query(
      "SELECT id, cacheEnabled FROM Account WHERE id = ? AND type IN ('M3U8_LOCAL', 'M3U8_URL')",
      [int.tryParse(id) ?? -1],
    );
    if (account.isEmpty) return null;
    if (!_asBool(account.single['cacheEnabled'])) return null;
    final rows = _database.query(
      'SELECT cat.title AS categoryName, c.channelId, c.name '
      'FROM Category cat LEFT JOIN Channel c ON c.categoryId = cat.id '
      "WHERE cat.accountId = ? AND cat.accountType = 'itv' ORDER BY cat.id, c.id",
      [id],
    );
    if (rows.isEmpty) return null;
    final categories = <String, List<Map<String, Object?>>>{};
    for (final row in rows) {
      final categoryName = '${row['categoryName'] ?? ''}';
      final channelId = row['channelId']?.toString() ?? '';
      if (channelId.isEmpty) {
        categories.putIfAbsent(categoryName, () => []);
      } else {
        categories.putIfAbsent(categoryName, () => []).add({
          'id': channelId,
          'name': '${row['name'] ?? ''}',
        });
      }
    }
    return [
      for (final entry in categories.entries)
        {'name': entry.key, 'channels': entry.value},
    ];
  }

  int save(Map<String, Object?> body) {
    final mode = body['mode'];
    final accountIds = body['accountIds'];
    final categories = body['categories'];
    final channels = body['channels'];
    if (mode is! String ||
        !_modes.contains(mode) ||
        accountIds is! List ||
        categories is! List ||
        channels is! List) {
      return 400;
    }
    if (accountIds.any((id) => id is! String) ||
        categories.any((row) => !_validCategory(row)) ||
        channels.any((row) => !_validChannel(row))) {
      return 400;
    }

    try {
      _database.transaction(() {
        _database.execute('DELETE FROM PublishedM3uSelection');
        _database.execute('DELETE FROM PublishedM3uCategorySelection');
        _database.execute('DELETE FROM PublishedM3uChannelSelection');
        for (final accountId in accountIds.cast<String>().toSet()) {
          _database.execute(
            'INSERT INTO PublishedM3uSelection(accountId) VALUES (?)',
            [accountId],
          );
        }
        for (final row in categories.cast<Map>()) {
          _database.execute(
            'INSERT INTO PublishedM3uCategorySelection(accountId, categoryName, selected) VALUES (?, ?, ?)',
            [
              row['accountId'],
              row['category'],
              row['selected'] == true ? '1' : '0',
            ],
          );
        }
        for (final row in channels.cast<Map>()) {
          _database.execute(
            'INSERT INTO PublishedM3uChannelSelection(accountId, categoryName, channelId, selected) VALUES (?, ?, ?, ?)',
            [
              row['accountId'],
              row['category'],
              row['channelId'],
              row['selected'] == true ? '1' : '0',
            ],
          );
        }
        final configuration = _database.query(
          'SELECT id FROM Configuration ORDER BY id LIMIT 1',
        );
        if (configuration.isEmpty) {
          _database.execute(
            'INSERT INTO Configuration(id, publishedM3uCategoryMode) VALUES (1, ?)',
            [mode],
          );
        } else {
          _database.execute(
            'UPDATE Configuration SET publishedM3uCategoryMode = ? WHERE id = ?',
            [mode, configuration.single['id']],
          );
        }
      });
      return 200;
    } on Object {
      return 400;
    }
  }

  bool _validCategory(Object? row) =>
      row is Map &&
      row['accountId'] is String &&
      row['category'] is String &&
      row['selected'] is bool;

  bool _validChannel(Object? row) =>
      row is Map &&
      row['accountId'] is String &&
      row['category'] is String &&
      row['channelId'] is String &&
      row['selected'] is bool;

  bool _asBool(Object? value) =>
      value == true || const {'1', 'true'}.contains('$value'.toLowerCase());
}
