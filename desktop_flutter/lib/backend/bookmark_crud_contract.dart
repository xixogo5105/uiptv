import 'dart:collection';
import 'dart:convert';

import 'sqlite_database.dart';

class BookmarkCrudRecord {
  const BookmarkCrudRecord({
    required this.id,
    required this.accountName,
    required this.categoryTitle,
    required this.channelId,
    required this.channelName,
    required this.command,
    this.categoryId,
    this.logo,
    this.drmType,
    this.drmLicense,
    this.clearKeysJson,
    this.inputstreamAddon,
    this.manifestType,
    this.accountAction = 'itv',
    this.categoryJson = '',
    this.channelJson = '',
    this.vodJson = '',
    this.seriesJson = '',
    this.displayOrder,
  });

  final String id;
  final String accountName;
  final String categoryTitle;
  final String channelId;
  final String channelName;
  final String command;
  final String? categoryId;
  final String? logo;
  final String? drmType;
  final String? drmLicense;
  final String? clearKeysJson;
  final String? inputstreamAddon;
  final String? manifestType;
  final String accountAction;
  final String categoryJson;
  final String channelJson;
  final String vodJson;
  final String seriesJson;
  final int? displayOrder;
}

class BookmarkCrudCategory {
  const BookmarkCrudCategory({required this.id, required this.name});

  final String id;
  final String name;
}

class BookmarkCrudServiceContract {
  BookmarkCrudServiceContract();

  final LinkedHashMap<String, BookmarkCrudRecord> _records = LinkedHashMap();
  final List<BookmarkCrudCategory> _categories = [];
  final Map<String, int> _insertionOrder = {};
  final List<_BookmarkOrder> _orders = [];
  final List<BookmarkCrudRecord> _recent = [];
  int _nextId = 0;
  int _nextCategoryId = 0;
  int _nextInsertion = 0;
  int _revision = 1;
  SqliteDatabase? _recentDatabase;

  String readToJson({int? offset, int? limit}) =>
      jsonEncode(_page(offset ?? 0, limit ?? 0).map(_toJson).toList());

  /// Service-level save also creates the default global order row for inserts.
  void save(BookmarkCrudRecord bookmark) {
    final existing = getByComposite(bookmark);
    if (existing != null) {
      _records[existing.id] = _withId(bookmark, existing.id);
    } else {
      final saved = _withId(bookmark, _idFor(bookmark.id));
      _records[saved.id] = saved;
      _insertionOrder[saved.id] = _nextInsertion++;
      _orders.removeWhere((row) => row.bookmarkId == saved.id);
      _orders.add(_BookmarkOrder(saved.id, null, nextDisplayOrder()));
    }
    _touch();
  }

  /// Database-level save mirrors BookmarkDb.save without service order writes.
  void saveDirect(BookmarkCrudRecord bookmark) {
    final existing = getByComposite(bookmark);
    if (existing != null) {
      _records[existing.id] = _withId(bookmark, existing.id);
    } else {
      final saved = _withId(bookmark, _idFor(bookmark.id));
      _records[saved.id] = saved;
      _insertionOrder[saved.id] = _nextInsertion++;
    }
  }

  bool isBookmarked(BookmarkCrudRecord bookmark) =>
      getByComposite(bookmark) != null;

  BookmarkCrudRecord? getByComposite(BookmarkCrudRecord bookmark) {
    for (final saved in _records.values) {
      if (saved.accountName == bookmark.accountName &&
          saved.categoryTitle == bookmark.categoryTitle &&
          saved.channelId == bookmark.channelId &&
          saved.channelName == bookmark.channelName) {
        return saved;
      }
    }
    return null;
  }

  BookmarkCrudRecord? getById(String id) => _records[id];

  List<BookmarkCrudRecord> read() =>
      List.unmodifiable(_ordered(_records.values));

  List<BookmarkCrudRecord> getByCategory(String categoryId) =>
      List.unmodifiable(
        _ordered(_records.values.where((b) => b.categoryId == categoryId)),
      );

  void toggle(BookmarkCrudRecord bookmark) {
    final existing = getByComposite(bookmark);
    if (existing == null) {
      save(bookmark);
    } else {
      remove(existing.id);
    }
  }

  void remove(String id) {
    if (_records.remove(id) != null) {
      _insertionOrder.remove(id);
      _orders.removeWhere((row) => row.bookmarkId == id);
      _touch();
      return;
    }
    _recent.removeWhere((bookmark) => bookmark.id == id);
  }

  void addCategory(BookmarkCrudCategory category) {
    final id = category.id.trim().isEmpty
        ? 'bookmark-category-${++_nextCategoryId}'
        : category.id;
    _categories.add(BookmarkCrudCategory(id: id, name: category.name));
    _touch();
  }

  void removeCategory(BookmarkCrudCategory category) {
    _categories.removeWhere((saved) => saved.id == category.id);
    for (final entry in _records.entries.toList()) {
      if (entry.value.categoryId == category.id) {
        _records[entry.key] = _withCategoryId(entry.value, null);
      }
    }
    _orders.removeWhere((row) => row.categoryId == category.id);
    _touch();
  }

  List<BookmarkCrudCategory> get categories => List.unmodifiable(_categories);

  void saveOrder(List<String> bookmarkIds) {
    _orders.removeWhere((row) => row.categoryId == null);
    for (var index = 0; index < bookmarkIds.length; index++) {
      _orders.add(_BookmarkOrder(bookmarkIds[index], null, index + 1));
    }
    _touch();
  }

  /// Database-level single-row order write, preserving unrelated order rows.
  void updateOrder(String bookmarkId, int displayOrder) {
    _orders.removeWhere(
      (row) => row.bookmarkId == bookmarkId && row.categoryId == null,
    );
    _orders.add(_BookmarkOrder(bookmarkId, null, displayOrder));
  }

  int nextDisplayOrder() =>
      (_orders
          .map((row) => row.displayOrder)
          .fold<int>(0, (a, b) => a > b ? a : b)) +
      1;

  int get changeRevision => _revision;

  List<BookmarkCrudRecord> page(int offset, int limit) =>
      List.unmodifiable(_page(offset, limit));

  void clearRecent() {
    _recent.clear();
    final database = _recentDatabase;
    if (database == null) return;
    database.executeScript('DELETE FROM BookmarkPlayHistory; VACUUM;');
  }

  bool moveRecentToCategory(String recentId, String categoryId) {
    final index = _recent.indexWhere((bookmark) => bookmark.id == recentId);
    if (index < 0) return false;
    final recent = _recent[index];
    save(
      BookmarkCrudRecord(
        id: '',
        accountName: recent.accountName,
        categoryTitle: recent.categoryTitle,
        channelId: recent.channelId,
        channelName: recent.channelName,
        command: recent.command,
        categoryId: categoryId,
        logo: recent.logo,
        drmType: recent.drmType,
        drmLicense: recent.drmLicense,
        clearKeysJson: recent.clearKeysJson,
        inputstreamAddon: recent.inputstreamAddon,
        manifestType: recent.manifestType,
        accountAction: recent.accountAction,
        categoryJson: recent.categoryJson,
        channelJson: recent.channelJson,
        vodJson: recent.vodJson,
        seriesJson: recent.seriesJson,
        displayOrder: recent.displayOrder,
      ),
    );
    _recent.removeWhere((bookmark) => bookmark.id == recentId);
    return true;
  }

  void recordRecent(BookmarkCrudRecord bookmark) {
    _recent.removeWhere((saved) => _sameIdentity(saved, bookmark));
    _recent.insert(
      0,
      _withId(
        bookmark,
        bookmark.id.isEmpty ? 'recent:${++_nextId}' : bookmark.id,
      ),
    );
    final database = _recentDatabase ??= SqliteDatabase.open(':memory:');
    database.executeScript('''
      CREATE TABLE IF NOT EXISTS BookmarkPlayHistory (
        id INTEGER PRIMARY KEY,
        accountName TEXT NOT NULL,
        accountAction TEXT NOT NULL,
        channelId TEXT NOT NULL,
        playCount INTEGER NOT NULL DEFAULT 0,
        lastPlayedAt INTEGER NOT NULL DEFAULT 0,
        snapshotJson TEXT NOT NULL DEFAULT ''
      )
    ''');
    database.execute(
      'INSERT INTO BookmarkPlayHistory '
      '(accountName, accountAction, channelId, playCount, lastPlayedAt, snapshotJson) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        bookmark.accountName,
        bookmark.accountAction,
        bookmark.channelId,
        1,
        DateTime.now().millisecondsSinceEpoch,
        jsonEncode(_toJson(bookmark)),
      ],
    );
    _touch();
  }

  List<BookmarkCrudRecord> get recentBookmarks => List.unmodifiable(_recent);

  int get sqliteFreelistCount {
    final database = _recentDatabase;
    if (database == null) return 0;
    try {
      return database.freelistCount;
    } finally {
      database.close();
      _recentDatabase = null;
    }
  }

  int orderRowCount(String bookmarkId) =>
      _orders.where((row) => row.bookmarkId == bookmarkId).length;

  List<int> displayOrders(List<String> bookmarkIds) {
    final values = <String, int>{};
    for (final row in _orders) {
      if (row.categoryId == null)
        values.putIfAbsent(row.bookmarkId, () => row.displayOrder);
    }
    return [
      for (final id in bookmarkIds)
        if (values.containsKey(id)) values[id]!,
    ];
  }

  void updateOrders(Map<String, int> orderByBookmarkId) {
    _orders.removeWhere((row) => row.categoryId == null);
    final orderedEntries =
        orderByBookmarkId.entries
            .where((entry) => entry.key.trim().isNotEmpty)
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    for (final entry in orderedEntries) {
      _orders.add(_BookmarkOrder(entry.key, null, entry.value));
    }
  }

  void deleteOrder(String bookmarkId, String? categoryId) =>
      _orders.removeWhere(
        (row) => row.bookmarkId == bookmarkId && row.categoryId == categoryId,
      );

  void deleteOrdersByCategory(String? categoryId) =>
      _orders.removeWhere((row) => row.categoryId == categoryId);

  void deleteAllOrders(String bookmarkId) =>
      _orders.removeWhere((row) => row.bookmarkId == bookmarkId);

  void deleteByAccountName(String accountName) {
    final ids = _records.values
        .where((bookmark) => bookmark.accountName == accountName)
        .map((bookmark) => bookmark.id)
        .toSet();
    _records.removeWhere((_, bookmark) => bookmark.accountName == accountName);
    _insertionOrder.removeWhere((id, _) => ids.contains(id));
    _orders.removeWhere((row) => ids.contains(row.bookmarkId));
    _touch();
  }

  void batchSave(List<BookmarkCrudRecord> bookmarks) {
    for (final bookmark in bookmarks) {
      save(bookmark);
    }
  }

  void batchRemove(List<BookmarkCrudRecord> bookmarks) {
    for (final bookmark in bookmarks) {
      final existing = getByComposite(bookmark);
      if (existing != null) remove(existing.id);
    }
  }

  List<BookmarkCrudRecord> _page(int offset, int limit) {
    final rows = _ordered(_records.values);
    final start = offset < 0 ? 0 : offset;
    if (start >= rows.length) return [];
    if (limit <= 0) return rows.skip(start).toList();
    return rows.skip(start).take(limit).toList();
  }

  List<BookmarkCrudRecord> _ordered(Iterable<BookmarkCrudRecord> values) {
    final rows = values.toList();
    final minOrder = <String, int>{};
    for (final row in _orders) {
      final current = minOrder[row.bookmarkId];
      if (current == null || row.displayOrder < current) {
        minOrder[row.bookmarkId] = row.displayOrder;
      }
    }
    rows.sort((a, b) {
      final aOrder = minOrder[a.id];
      final bOrder = minOrder[b.id];
      if (aOrder != null && bOrder == null) return -1;
      if (aOrder == null && bOrder != null) return 1;
      if (aOrder != null && bOrder != null && aOrder != bOrder) {
        return aOrder.compareTo(bOrder);
      }
      return (_insertionOrder[a.id] ?? 0).compareTo(_insertionOrder[b.id] ?? 0);
    });
    return rows;
  }

  String _idFor(String requested) =>
      requested.trim().isEmpty ? 'bookmark:${++_nextId}' : requested;

  BookmarkCrudRecord _withId(BookmarkCrudRecord value, String id) =>
      BookmarkCrudRecord(
        id: id,
        accountName: value.accountName,
        categoryTitle: value.categoryTitle,
        channelId: value.channelId,
        channelName: value.channelName,
        command: value.command,
        categoryId: value.categoryId,
        logo: value.logo,
        drmType: value.drmType,
        drmLicense: value.drmLicense,
        clearKeysJson: value.clearKeysJson,
        inputstreamAddon: value.inputstreamAddon,
        manifestType: value.manifestType,
        accountAction: value.accountAction,
        categoryJson: value.categoryJson,
        channelJson: value.channelJson,
        vodJson: value.vodJson,
        seriesJson: value.seriesJson,
        displayOrder: value.displayOrder,
      );

  BookmarkCrudRecord _withCategoryId(BookmarkCrudRecord value, String? id) =>
      _withId(
        BookmarkCrudRecord(
          id: value.id,
          accountName: value.accountName,
          categoryTitle: value.categoryTitle,
          channelId: value.channelId,
          channelName: value.channelName,
          command: value.command,
          categoryId: id,
          logo: value.logo,
          drmType: value.drmType,
          drmLicense: value.drmLicense,
          clearKeysJson: value.clearKeysJson,
          inputstreamAddon: value.inputstreamAddon,
          manifestType: value.manifestType,
          accountAction: value.accountAction,
          categoryJson: value.categoryJson,
          channelJson: value.channelJson,
          vodJson: value.vodJson,
          seriesJson: value.seriesJson,
          displayOrder: value.displayOrder,
        ),
        value.id,
      );

  bool _sameIdentity(BookmarkCrudRecord first, BookmarkCrudRecord second) =>
      first.accountName == second.accountName &&
      first.channelId == second.channelId &&
      first.accountAction == second.accountAction;

  void _touch() => _revision++;

  Map<String, Object?> _toJson(BookmarkCrudRecord bookmark) => {
    'id': bookmark.id,
    'accountName': bookmark.accountName,
    'categoryTitle': bookmark.categoryTitle,
    'channelId': bookmark.channelId,
    'channelName': bookmark.channelName,
    'cmd': bookmark.command,
    'categoryId': bookmark.categoryId,
    'logo': bookmark.logo,
    'drmType': bookmark.drmType,
    'drmLicenseUrl': bookmark.drmLicense,
    'clearKeysJson': bookmark.clearKeysJson,
    'inputstreamaddon': bookmark.inputstreamAddon,
    'manifestType': bookmark.manifestType,
    'accountAction': bookmark.accountAction,
    'categoryJson': bookmark.categoryJson,
    'channelJson': bookmark.channelJson,
    'vodJson': bookmark.vodJson,
    'seriesJson': bookmark.seriesJson,
  };
}

class _BookmarkOrder {
  const _BookmarkOrder(this.bookmarkId, this.categoryId, this.displayOrder);
  final String bookmarkId;
  final String? categoryId;
  final int displayOrder;
}
