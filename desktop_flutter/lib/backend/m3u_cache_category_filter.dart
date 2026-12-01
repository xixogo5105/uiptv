typedef M3uCacheCategory = ({String rowId, String title, String categoryId});
typedef M3uCacheChannel = ({String channelId, String name, String command});

/// Selects categories for persistence and merges channels into the All bucket.
class M3uCacheCategoryFilter {
  const M3uCacheCategoryFilter();

  List<M3uCacheCategory> filter(
    List<M3uCacheCategory> categories,
    Map<String, List<M3uCacheChannel>> channelsByCategory,
  ) {
    final allCategory = _findAll(categories);
    final nonAll = categories.where((category) => !_isAll(category)).toList();

    if (nonAll.length == 1) {
      final category = nonAll.single;
      final channels = channelsByCategory.remove(category.title);
      if (channels != null && channels.isNotEmpty) {
        _mergeIntoAll(channelsByCategory, channels);
      }
      return [allCategory ?? _allCategory];
    }

    final populated = nonAll.where((category) {
      final channels = channelsByCategory[category.title];
      return channels != null && channels.isNotEmpty;
    }).toList();

    if (populated.isEmpty &&
        allCategory == null &&
        channelsByCategory.isNotEmpty) {
      final allChannels = <M3uCacheChannel>[];
      final seen = <String>{};
      for (final channels in channelsByCategory.values) {
        _appendUnique(allChannels, seen, channels);
      }
      channelsByCategory
        ..clear()
        ..['All'] = allChannels;
      return [_allCategory];
    }

    return [?allCategory, ...populated];
  }

  bool _isAll(M3uCacheCategory category) =>
      category.title.trim().toLowerCase() == 'all';

  M3uCacheCategory? _findAll(List<M3uCacheCategory> categories) {
    for (final category in categories) {
      if (_isAll(category)) return category;
    }
    return null;
  }

  void _mergeIntoAll(
    Map<String, List<M3uCacheChannel>> channelsByCategory,
    List<M3uCacheChannel> channelsToAdd,
  ) {
    final allChannels = <M3uCacheChannel>[];
    final seen = <String>{};
    _appendUnique(allChannels, seen, channelsByCategory['All']);
    _appendUnique(allChannels, seen, channelsToAdd);
    channelsByCategory['All'] = allChannels;
  }

  void _appendUnique(
    List<M3uCacheChannel> target,
    Set<String> seen,
    List<M3uCacheChannel>? channels,
  ) {
    if (channels == null) return;
    for (final channel in channels) {
      final id = channel.channelId.trim().toLowerCase();
      final name = channel.name.trim().toLowerCase();
      final command = channel.command.trim().toLowerCase();
      final key = id.isNotEmpty
          ? 'id:$id'
          : name.isNotEmpty
          ? 'name:$name'
          : command.isNotEmpty
          ? 'cmd:$command'
          : 'fallback:${target.length}';
      if (seen.add(key)) target.add(channel);
    }
  }

  static const M3uCacheCategory _allCategory = (
    rowId: 'all',
    title: 'All',
    categoryId: 'all',
  );
}
