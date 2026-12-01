import 'dart:convert';

enum BookmarkCatalogMode { itv, vod, series }

class BookmarkSaveRequest {
  const BookmarkSaveRequest({
    required this.accountId,
    required this.categoryDbId,
    this.providerCategoryId,
    required this.mode,
    required this.providerItemId,
    required this.title,
    required this.command,
    this.logo = '',
    this.drmType = '',
    this.drmLicense = '',
    this.clearKeysJson = '',
    this.inputstreamAddon = '',
    this.manifestType = '',
    this.favoritesCategoryId,
    this.cacheEnabled = true,
  });

  final String accountId;
  final String categoryDbId;
  final String? providerCategoryId;
  final BookmarkCatalogMode mode;
  final String providerItemId;
  final String title;
  final String command;
  final String logo;
  final String drmType;
  final String drmLicense;
  final String clearKeysJson;
  final String inputstreamAddon;
  final String manifestType;
  final String? favoritesCategoryId;
  final bool cacheEnabled;
}

class BookmarkApplicationRecord {
  const BookmarkApplicationRecord({
    required this.id,
    required this.accountName,
    required this.channelId,
    required this.channelName,
    required this.command,
    this.logo = '',
    this.categoryId,
    this.categoryTitle = '',
    this.categoryJson = '',
    this.channelJson = '',
    this.isRecent = false,
  });

  final String id;
  final String accountName;
  final String channelId;
  final String channelName;
  final String command;
  final String logo;
  final String? categoryId;
  final String categoryTitle;
  final String categoryJson;
  final String channelJson;
  final bool isRecent;
}

class BookmarkApplicationCategory {
  const BookmarkApplicationCategory({required this.id, required this.name});

  final String id;
  final String name;
}

class BookmarkSaveResult {
  const BookmarkSaveResult({required this.action, required this.bookmarkId});

  final String action;
  final String bookmarkId;
}

class BookmarkApplicationFixture {
  const BookmarkApplicationFixture({
    this.bookmarks = const [],
    this.categories = const [],
    this.recentBookmarks = const [],
    this.bookmarkIdsByAccountMode = const {},
    this.categoryRowsByAccountMode = const {},
  });

  final List<BookmarkApplicationRecord> bookmarks;
  final List<BookmarkApplicationCategory> categories;
  final List<BookmarkApplicationRecord> recentBookmarks;
  final Map<String, Map<String, String>> bookmarkIdsByAccountMode;
  final Map<String, int> categoryRowsByAccountMode;
}

class BookmarkProviderCategory {
  const BookmarkProviderCategory({required this.providerId, required this.title});

  final String providerId;
  final String title;
}

/// In-memory service contract for the Java BookmarkApplicationService.
///
/// The fixture represents rows read from the Java database and provider
/// adapters. Mutations remain in this instance, so each test can exercise the
/// application flow without claiming SQLite durability or transactions.
class BookmarkApplicationServiceContract {
  BookmarkApplicationServiceContract(this.fixture)
    : _bookmarks = List.of(fixture.bookmarks),
      _categories = List.of(fixture.categories),
      _recent = List.of(fixture.recentBookmarks),
      _bookmarkIdsByAccountMode = {
        for (final entry in fixture.bookmarkIdsByAccountMode.entries)
          entry.key: Map.of(entry.value),
      },
      _categoryRowsByAccountMode = Map.of(fixture.categoryRowsByAccountMode);

  final BookmarkApplicationFixture fixture;
  final List<BookmarkApplicationRecord> _bookmarks;
  final List<BookmarkApplicationCategory> _categories;
  final List<BookmarkApplicationRecord> _recent;
  final Map<String, Map<String, String>> _bookmarkIdsByAccountMode;
  final Map<String, int> _categoryRowsByAccountMode;
  int _nextId = 0;

  BookmarkSaveResult? saveBookmark(
    BookmarkSaveRequest? request, {
    List<BookmarkProviderCategory> liveProviderCategories = const [],
  }) {
    if (request == null ||
        request.providerItemId.trim().isEmpty ||
        request.title.trim().isEmpty) {
      return null;
    }

    final favoritesCategoryId = _safe(request.favoritesCategoryId);
    if (!_isKnownCategory(favoritesCategoryId)) return null;

    final sourceCategory = _resolveSourceCategory(request, liveProviderCategories);
    final categoryTitle = sourceCategory?.title ?? '';
    final categoryJson = sourceCategory == null
        ? ''
        : jsonEncode({
            'categoryId': sourceCategory.providerId,
            'categoryTitle': sourceCategory.title,
            'title': sourceCategory.title,
          });
    final channelJson = jsonEncode({
      'channelId': request.providerItemId,
      'name': request.title,
      'cmd': request.command,
      'logo': request.logo,
      'drmType': request.drmType,
      'drmLicenseUrl': request.drmLicense,
      'clearKeysJson': request.clearKeysJson,
      'inputstreamaddon': request.inputstreamAddon,
      'manifestType': request.manifestType,
    });
    final candidate = BookmarkApplicationRecord(
      id: '',
      accountName: request.accountId,
      channelId: request.providerItemId,
      channelName: request.title,
      command: request.command,
      logo: request.logo,
      categoryId: favoritesCategoryId.isEmpty ? null : favoritesCategoryId,
      categoryTitle: categoryTitle,
      categoryJson: categoryJson,
      channelJson: channelJson,
    );

    final existing = _findDuplicate(candidate);
    if (existing != null) {
      return BookmarkSaveResult(action: 'exists', bookmarkId: existing.id);
    }
    final saved = _withId(candidate, _newId());
    _bookmarks.add(saved);
    return BookmarkSaveResult(action: 'saved', bookmarkId: saved.id);
  }

  BookmarkApplicationRecord? getBookmark(String id) {
    if (id.startsWith('recent:')) {
      for (final recent in _recent) {
        if (recent.id == id) return recent;
      }
      return null;
    }
    for (final bookmark in _bookmarks) {
      if (bookmark.id == id) return bookmark;
    }
    return null;
  }

  List<BookmarkApplicationRecord> listBookmarks(int offset, int limit) {
    final ordered = _orderedBookmarks();
    final start = offset < 0 ? 0 : offset;
    if (start >= ordered.length) return [];
    if (limit <= 0) return ordered.skip(start).toList();
    return ordered.skip(start).take(limit).toList();
  }

  List<BookmarkApplicationCategory> listCategories() =>
      List.unmodifiable(_categories);

  String buildPlaylist(String requestHost) {
    final categoryNameById = <String, String>{
      for (final category in _categories)
        if (category.id.trim().isNotEmpty && category.name.trim().isNotEmpty)
          category.id: category.name,
    };
    final response = StringBuffer('#EXTM3U\n');
    final bookmarks = _orderedBookmarks();
    for (final bookmark in bookmarks) {
      if (_isUncategorized(bookmark, categoryNameById)) {
        _appendPlaylistEntry(response, bookmark, requestHost, 'Misc');
      }
    }
    for (final bookmark in bookmarks) {
      if (_isUncategorized(bookmark, categoryNameById)) continue;
      final categoryName = categoryNameById[bookmark.categoryId];
      if (categoryName != null && categoryName.trim().isNotEmpty) {
        _appendPlaylistEntry(response, bookmark, requestHost, categoryName);
      }
    }
    return response.toString();
  }

  void saveBookmarkOrders(Map<String, int> orderByBookmarkId) {
    _orders
      ..clear()
      ..addAll(orderByBookmarkId);
  }

  final Map<String, int> _orders = {};

  void deleteBookmark(String id) {
    if (id.startsWith('recent:')) {
      removeRecentBookmark(id);
      return;
    }
    _bookmarks.removeWhere((bookmark) => bookmark.id == id);
  }

  List<BookmarkApplicationRecord> listRecentBookmarks() =>
      List.unmodifiable(_recent);

  bool moveBookmarkToCategory(String id, String categoryId) {
    if (id.trim().isEmpty) return false;
    final destinationId = _safe(categoryId);
    if (!_isKnownCategory(destinationId)) return false;

    if (id.startsWith('recent:')) {
      final recentIndex = _recent.indexWhere((item) => item.id == id);
      if (recentIndex < 0) return false;
      final recent = _recent[recentIndex];
      final updated = _withCategory(recent, destinationId);
      var favorite = _findDuplicate(updated);
      if (favorite == null) {
        favorite = _withId(updated, _newId());
        _bookmarks.add(favorite);
      } else {
        final index = _bookmarks.indexWhere((item) => item.id == favorite!.id);
        _bookmarks[index] = _withId(updated, favorite.id);
        favorite = _bookmarks[index];
      }
      _recent[recentIndex] = _copyRecord(
        favorite,
        isRecent: true,
      );
      return true;
    }

    final bookmarkIndex = _bookmarks.indexWhere((item) => item.id == id);
    if (bookmarkIndex < 0) return false;
    final updated = _withCategory(_bookmarks[bookmarkIndex], destinationId);
    _bookmarks[bookmarkIndex] = updated;
    for (var index = 0; index < _recent.length; index++) {
      if (_recent[index].id == id ||
          _sameRecentIdentity(_recent[index], updated)) {
        _recent[index] = _copyRecord(updated, isRecent: true);
      }
    }
    return true;
  }

  bool removeRecentBookmark(String id) {
    if (id.trim().isEmpty) return false;
    final index = _recent.indexWhere((bookmark) => bookmark.id == id);
    if (index < 0) return false;
    _recent.removeAt(index);
    return true;
  }

  Map<String, String> listBookmarkIdsForChannels(
    String accountId,
    BookmarkCatalogMode mode,
  ) => Map.unmodifiable(
    _bookmarkIdsByAccountMode[_accountModeKey(accountId, mode)] ?? const {},
  );

  int categoryRowCount(String accountId, BookmarkCatalogMode mode) =>
      _categoryRowsByAccountMode[_accountModeKey(accountId, mode)] ?? 0;

  BookmarkProviderCategory? _resolveSourceCategory(
    BookmarkSaveRequest request,
    List<BookmarkProviderCategory> liveProviderCategories,
  ) {
    if (request.categoryDbId.trim().isEmpty) return null;
    if (!request.cacheEnabled) {
      for (final category in liveProviderCategories) {
        if (_matchesCategory(category, request.categoryDbId)) return category;
      }
      return null;
    }
    final providerId = request.providerCategoryId;
    if (providerId == null || providerId.trim().isEmpty) return null;
    return BookmarkProviderCategory(
      providerId: providerId,
      // The category title comes from the cached category row in Java. This
      // fixture contract carries the provider ID when only a row snapshot was
      // supplied, so retain that stable value for duplicate identity.
      title: providerId,
    );
  }

  bool _matchesCategory(BookmarkProviderCategory category, String requested) =>
      category.providerId == requested ||
      category.title == requested ||
      category.title.toLowerCase() == requested.toLowerCase();

  bool _isKnownCategory(String categoryId) =>
      categoryId.isEmpty || _categories.any((category) => category.id == categoryId);

  String _accountModeKey(String accountId, BookmarkCatalogMode mode) =>
      '$accountId:${mode.name}';

  BookmarkApplicationRecord? _findDuplicate(BookmarkApplicationRecord candidate) {
    for (final bookmark in _bookmarks) {
      if (bookmark.accountName == candidate.accountName &&
          bookmark.categoryTitle == candidate.categoryTitle &&
          bookmark.channelId == candidate.channelId &&
          bookmark.channelName == candidate.channelName) {
        return bookmark;
      }
    }
    return null;
  }

  List<BookmarkApplicationRecord> _orderedBookmarks() {
    final result = List<BookmarkApplicationRecord>.of(_bookmarks);
    result.sort((first, second) {
      final firstOrder = _orders[first.id];
      final secondOrder = _orders[second.id];
      if (firstOrder != null && secondOrder == null) return -1;
      if (firstOrder == null && secondOrder != null) return 1;
      if (firstOrder != null && secondOrder != null && firstOrder != secondOrder) {
        return firstOrder.compareTo(secondOrder);
      }
      return _bookmarks.indexOf(first).compareTo(_bookmarks.indexOf(second));
    });
    return result;
  }

  bool _isUncategorized(
    BookmarkApplicationRecord bookmark,
    Map<String, String> categoryNameById,
  ) {
    final categoryId = bookmark.categoryId;
    if (categoryId == null || categoryId.trim().isEmpty) return true;
    final categoryName = categoryNameById[categoryId];
    return categoryName == null ||
        categoryName.trim().isEmpty ||
        categoryName.toLowerCase() == 'all';
  }

  void _appendPlaylistEntry(
    StringBuffer response,
    BookmarkApplicationRecord bookmark,
    String host,
    String groupTitle,
  ) {
    final channelName = _sanitizeTitle(bookmark.channelName);
    response
      ..write('#EXTINF:-1 tvg-id="${_escapeAttribute(bookmark.id)}" tvg-name="${_escapeAttribute(channelName)}" group-title="${_escapeAttribute(groupTitle)}",$channelName\n')
      ..write('http://$host/bookmarkEntry.ts?bookmarkId=${bookmark.id}\n');
  }

  String _newId() => 'bookmark:${++_nextId}';

  String _safe(String? value) => value ?? '';

  String _sanitizeTitle(String value) => value.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();

  String _escapeAttribute(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').replaceAll('"', "'");

  BookmarkApplicationRecord _withId(
    BookmarkApplicationRecord value,
    String id,
  ) => _copyRecord(value, id: id);

  BookmarkApplicationRecord _withCategory(
    BookmarkApplicationRecord value,
    String categoryId,
  ) => _copyRecord(value, categoryId: categoryId);

  BookmarkApplicationRecord _copyRecord(
    BookmarkApplicationRecord value, {
    String? id,
    String? categoryId,
    bool isRecent = false,
  }) =>
      BookmarkApplicationRecord(
        id: id ?? value.id,
        accountName: value.accountName,
        channelId: value.channelId,
        channelName: value.channelName,
        command: value.command,
        logo: value.logo,
        categoryId: categoryId ?? value.categoryId,
        categoryTitle: value.categoryTitle,
        categoryJson: value.categoryJson,
        channelJson: value.channelJson,
        isRecent: isRecent || value.isRecent,
      );

  bool _sameRecentIdentity(
    BookmarkApplicationRecord first,
    BookmarkApplicationRecord second,
  ) =>
      first.accountName == second.accountName && first.channelId == second.channelId;
}
