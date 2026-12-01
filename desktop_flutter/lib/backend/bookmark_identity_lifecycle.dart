class BookmarkLifecycleAccount {
  BookmarkLifecycleAccount({
    required this.dbId,
    required this.accountName,
    required this.username,
  });

  final String dbId;
  final String accountName;
  String username;
}

class BookmarkLifecycleRecord {
  BookmarkLifecycleRecord({
    required this.accountName,
    required this.channelId,
    required this.channelJson,
    required this.categoryJson,
    this.categoryId,
  });

  final String accountName;
  final String channelId;
  final String channelJson;
  final String categoryJson;
  String? categoryId;
}

class BookmarkOrderRecord {
  const BookmarkOrderRecord({required this.channelId, this.categoryId});

  final String channelId;
  final String? categoryId;
}

class BookmarkLifecycleState {
  BookmarkLifecycleState({
    required List<BookmarkLifecycleAccount> accounts,
    required List<BookmarkLifecycleRecord> bookmarks,
    required List<BookmarkLifecycleRecord> recentPlaybacks,
    required List<BookmarkOrderRecord> bookmarkOrders,
    required List<BookmarkLifecycleRecord> playHistory,
    required List<String> categories,
    required List<String> cachedCategories,
    required List<String> cachedChannels,
    this.rejectBookmarkDelete = false,
  }) : accounts = List.of(accounts),
       bookmarks = List.of(bookmarks),
       recentPlaybacks = List.of(recentPlaybacks),
       bookmarkOrders = List.of(bookmarkOrders),
       playHistory = List.of(playHistory),
       categories = List.of(categories),
       cachedCategories = List.of(cachedCategories),
       cachedChannels = List.of(cachedChannels);

  final List<BookmarkLifecycleAccount> accounts;
  final List<BookmarkLifecycleRecord> bookmarks;
  final List<BookmarkLifecycleRecord> recentPlaybacks;
  final List<BookmarkOrderRecord> bookmarkOrders;
  final List<BookmarkLifecycleRecord> playHistory;
  final List<String> categories;
  final List<String> cachedCategories;
  final List<String> cachedChannels;
  final bool rejectBookmarkDelete;
}

class DatabaseAccessException implements Exception {
  const DatabaseAccessException();
}

class AccountDeletionException implements Exception {
  const AccountDeletionException();
}

/// Persistence contract for bookmark identity, snapshots, history, and groups.
class BookmarkIdentityLifecycle {
  const BookmarkIdentityLifecycle();

  void updateAccountAndClearCache(
    BookmarkLifecycleState state,
    String accountId,
    String newUsername,
  ) {
    final matches = state.accounts.where((row) => row.dbId == accountId);
    final account = matches.isEmpty ? null : matches.first;
    if (account == null) return;
    account.username = newUsername;
    state.cachedCategories.clear();
    state.cachedChannels.clear();
  }

  void deleteAccount(BookmarkLifecycleState state, String accountId) {
    final matches = state.accounts.where((row) => row.dbId == accountId);
    final account = matches.isEmpty ? null : matches.first;
    if (account == null) return;
    try {
      _deleteBookmarks(
        state,
        (bookmark) => bookmark.accountName == account.accountName,
      );
    } on DatabaseAccessException {
      throw AccountDeletionException();
    }
    state.accounts.remove(account);
    state.recentPlaybacks.removeWhere(
      (row) => row.accountName == account.accountName,
    );
    state.playHistory.removeWhere(
      (row) => row.accountName == account.accountName,
    );
    state.cachedCategories.clear();
    state.cachedChannels.clear();
  }

  void deleteBookmarkByIdentity(
    BookmarkLifecycleState state,
    String accountName,
    String channelId,
  ) {
    _deleteBookmarks(
      state,
      (bookmark) =>
          bookmark.accountName == accountName &&
          bookmark.channelId == channelId,
    );
  }

  void deleteBookmarkById(BookmarkLifecycleState state, String bookmarkId) {
    if (state.rejectBookmarkDelete) {
      throw const DatabaseAccessException();
    }
    if (state.bookmarks.isEmpty) return;
    final bookmark = state.bookmarks.removeAt(0);
    state.bookmarkOrders.removeWhere(
      (row) => row.channelId == bookmark.channelId,
    );
  }

  void removeUserGroup(BookmarkLifecycleState state, String groupId) {
    state.categories.remove(groupId);
    for (final bookmark in state.bookmarks) {
      if (bookmark.categoryId == groupId) bookmark.categoryId = '';
    }
    state.bookmarkOrders.removeWhere((row) => row.categoryId == groupId);
  }

  void _deleteBookmarks(
    BookmarkLifecycleState state,
    bool Function(BookmarkLifecycleRecord) predicate,
  ) {
    final matches = state.bookmarks.where(predicate).toList();
    if (matches.isEmpty) return;
    if (state.rejectBookmarkDelete) {
      throw const DatabaseAccessException();
    }
    final channelIds = matches.map((bookmark) => bookmark.channelId).toSet();
    state.bookmarkOrders.removeWhere(
      (row) => channelIds.contains(row.channelId),
    );
    state.bookmarks.removeWhere(predicate);
  }
}
