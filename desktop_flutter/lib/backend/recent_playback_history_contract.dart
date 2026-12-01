class RecentPlaybackChannel {
  const RecentPlaybackChannel({
    required this.providerId,
    required this.name,
    required this.command,
    this.drmType,
    this.clearKeysJson,
  });

  final String providerId;
  final String name;
  final String command;
  final String? drmType;
  final String? clearKeysJson;
}

class RecentPlaybackCategory {
  const RecentPlaybackCategory({required this.databaseId, required this.providerId});

  final String databaseId;
  final String providerId;
}

class RecentPlaybackBookmark {
  const RecentPlaybackBookmark({
    required this.databaseId,
    required this.accountName,
    required this.action,
    required this.channelId,
    required this.channelName,
    required this.command,
    required this.channel,
    required this.category,
  });

  final String databaseId;
  final String accountName;
  final String action;
  final String channelId;
  final String channelName;
  final String command;
  final RecentPlaybackChannel channel;
  final RecentPlaybackCategory category;
}

class RecentPlaybackHistoryContract {
  RecentPlaybackHistoryContract({this.initialPlayCount = 0});

  final int initialPlayCount;
  final Map<String, _RecentPlaybackEntry> _history = {};
  final Map<String, RecentPlaybackBookmark> _favourites = {};
  int _nextId = 1;
  int _clock = 0;

  void recordRecent({
    required String accountName,
    required String action,
    required RecentPlaybackChannel channel,
    required RecentPlaybackCategory category,
  }) {
    recordRecentBookmark(
      RecentPlaybackBookmark(
        databaseId: '',
        accountName: accountName,
        action: action,
        channelId: channel.providerId,
        channelName: channel.name,
        command: channel.command,
        channel: channel,
        category: category,
      ),
    );
  }

  List<RecentPlaybackBookmark> get favourites =>
      List.unmodifiable(_favourites.values);

  List<RecentPlaybackBookmark> get recentBookmarks {
    final entries = _history.values.toList()
      ..sort((a, b) {
        final countOrder = b.playCount.compareTo(a.playCount);
        return countOrder == 0
            ? b.lastPlayedOrder.compareTo(a.lastPlayedOrder)
            : countOrder;
      });
    return List.unmodifiable(
      entries.take(25).map((entry) {
        for (final favourite in _favourites.values) {
          if (_key(favourite) == entry.key) return favourite;
        }
        return entry.bookmark;
      }),
    );
  }

  bool isRecentId(String id) => id.startsWith('recent:');

  RecentPlaybackBookmark? getBookmark(String id) {
    if (isRecentId(id)) {
      for (final entry in _history.values) {
        if (entry.bookmark.databaseId == id) return entry.bookmark;
      }
      return null;
    }
    return _favourites[id];
  }

  void recordRecentBookmark(RecentPlaybackBookmark bookmark) {
    if (bookmark.accountName.trim().isEmpty || bookmark.channelId.trim().isEmpty) {
      return;
    }
    final key = _key(bookmark);
    final previous = _history[key];
    final recentId = previous?.bookmark.databaseId ?? 'recent:${_nextId++}';
    final snapshot = _withId(bookmark, recentId);
    _history[key] = _RecentPlaybackEntry(
      key: key,
      bookmark: snapshot,
      playCount: (previous?.playCount ?? 0) + 1,
      lastPlayedOrder: ++_clock,
    );
  }

  void saveFavourite(RecentPlaybackBookmark bookmark) {
    _favourites[bookmark.databaseId] = bookmark;
    if (initialPlayCount > 0 && !_history.containsKey(_key(bookmark))) {
      _history[_key(bookmark)] = _RecentPlaybackEntry(
        key: _key(bookmark),
        bookmark: _withId(bookmark, 'recent:${_nextId++}'),
        playCount: initialPlayCount,
        lastPlayedOrder: ++_clock,
      );
    }
  }

  void removeFavourite(String id) => _favourites.remove(id);

  void removeRecentBookmark(RecentPlaybackBookmark bookmark) =>
      _history.remove(_key(bookmark));

  int get recentCount => _history.length;

  int get playCount =>
      _history.values.fold(0, (total, item) => total + item.playCount);

  String _key(RecentPlaybackBookmark bookmark) =>
      '${bookmark.accountName}|${bookmark.action}|${bookmark.channelId}';

  RecentPlaybackBookmark _withId(RecentPlaybackBookmark bookmark, String id) =>
      RecentPlaybackBookmark(
        databaseId: id,
        accountName: bookmark.accountName,
        action: bookmark.action,
        channelId: bookmark.channelId,
        channelName: bookmark.channelName,
        command: bookmark.command,
        channel: bookmark.channel,
        category: bookmark.category,
      );
}

class _RecentPlaybackEntry {
  const _RecentPlaybackEntry({
    required this.key,
    required this.bookmark,
    required this.playCount,
    required this.lastPlayedOrder,
  });

  final String key;
  final RecentPlaybackBookmark bookmark;
  final int playCount;
  final int lastPlayedOrder;
}
