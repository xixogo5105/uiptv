class M3uCacheReloadChannel {
  const M3uCacheReloadChannel({required this.id, required this.name});

  final String id;
  final String name;
}

class M3uCacheReloadReport {
  const M3uCacheReloadReport({
    required this.savedCategoryTitles,
    required this.savedChannelNamesByCategory,
    required this.savedChannelCount,
    required this.channelMapBuildCount,
    required this.cacheReplaced,
    required this.logs,
  });

  final List<String> savedCategoryTitles;
  final Map<String, List<String>> savedChannelNamesByCategory;
  final int savedChannelCount;
  final int channelMapBuildCount;
  final bool cacheReplaced;
  final List<String> logs;
}

/// Models M3U reload decisions before the SQLite persistence adapter runs.
class M3uCacheReloadEngine {
  const M3uCacheReloadEngine();

  M3uCacheReloadReport reload({
    required List<String> categoryTitles,
    required Map<String, List<M3uCacheReloadChannel>> Function(
      List<String> categories,
    ) loadChannelsByCategory,
    Set<String> hiddenCategories = const {},
    Set<String> hiddenChannelNameFragments = const {},
    Set<String> failedChannelCategories = const {},
    List<String> existingCategoryTitles = const [],
  }) {
    final logs = <String>[];
    final categories = _uniqueTitles(categoryTitles);
    final rawCategories = List<String>.of(categories);
    final rawChannelMap = _buildChannelMapOnce(
      categories,
      loadChannelsByCategory,
      failedChannelCategories,
    );
    final rawTotalChannels = _totalChannels(rawChannelMap);
    final rawUniqueChannels = _uniqueChannelCount(rawChannelMap);

    final filteredCategories = categories
        .where((category) => !_containsIgnoreCase(hiddenCategories, category))
        .toList();
    final categoryCensoring = hiddenCategories.isNotEmpty;
    final categoryCensoredCount = categoryCensoring
        ? (rawCategories.length - filteredCategories.length).clamp(0, 1 << 31)
        : 0;

    final channelsMap = <String, List<M3uCacheReloadChannel>>{
      for (final entry in rawChannelMap.entries) entry.key: List.of(entry.value),
    };
    if (categoryCensoring) {
      final hiddenKeys = rawCategories
          .where((category) => !_containsIgnoreCase(filteredCategories, category))
          .map(_key)
          .toSet();
      final hiddenChannels = <String>{};
      for (final key in hiddenKeys) {
        final matched = channelsMap.keys.where((title) => _key(title) == key).toList();
        for (final title in matched) {
          hiddenChannels.addAll((channelsMap.remove(title) ?? const [])
              .map(_channelKey));
        }
      }
      if (hiddenChannels.isNotEmpty) {
        for (final entry in channelsMap.entries.toList()) {
          channelsMap[entry.key] = entry.value
              .where((channel) => !hiddenChannels.contains(_channelKey(channel)))
              .toList();
        }
      }
    }

    final channelCensoring = hiddenChannelNameFragments.isNotEmpty;
    if (channelCensoring) {
      for (final entry in channelsMap.entries.toList()) {
        channelsMap[entry.key] = entry.value.where((channel) {
          return !hiddenChannelNameFragments.any(
            (fragment) => channel.name.toLowerCase().contains(fragment.toLowerCase()),
          );
        }).toList();
      }
    }
    final channelCensoredCount =
        (rawUniqueChannels - _uniqueChannelCount(channelsMap)).clamp(0, 1 << 31);
    if (categoryCensoredCount > 0) {
      logs.add('Censored Categories $categoryCensoredCount');
    }
    if (channelCensoredCount > 0 && (categoryCensoring || channelCensoring)) {
      logs.add('Censored Channels $channelCensoredCount');
    }

    if (filteredCategories.isEmpty) {
      if (rawCategories.isNotEmpty && categoryCensoring) {
        logs.add('All categories removed by active censoring. Keeping existing cache.');
      } else {
        logs.add('No categories found. Keeping existing cache.');
      }
      return _keepExisting(existingCategoryTitles, logs, categories.isEmpty ? 0 : 1);
    }

    final totalChannelsAfterFilters = _totalChannels(channelsMap);
    if (totalChannelsAfterFilters == 0) {
      if (rawTotalChannels > 0 && (categoryCensoring || channelCensoring)) {
        logs.add('All channels removed by active censoring. Keeping existing cache.');
      } else {
        logs.add('No channels found in any category. Keeping existing cache.');
      }
      return _keepExisting(existingCategoryTitles, logs, categories.isEmpty ? 0 : 1);
    }

    final categoriesToSave = _filterCategories(
      filteredCategories,
      channelsMap,
      logs,
    );
    final savedBuckets = <String, List<M3uCacheReloadChannel>>{};
    for (final title in categoriesToSave) {
      final match = channelsMap.keys.where((key) => _key(key) == _key(title));
      final bucket = match.isEmpty ? null : channelsMap[match.first];
      if (bucket != null && bucket.isNotEmpty) {
        savedBuckets[title] = bucket;
      }
    }
    final savedCount = savedBuckets.values.fold<int>(
      0,
      (count, channels) => count + channels.length,
    );
    logs.add('Found Categories ${categoriesToSave.length}');
    logs.add('Found Channels $totalChannelsAfterFilters. Found 0 Orphaned channels.');
    logs.add('$savedCount Channels saved Successfully');
    return M3uCacheReloadReport(
      savedCategoryTitles: List.unmodifiable(categoriesToSave),
      savedChannelNamesByCategory: {
        for (final entry in savedBuckets.entries)
          entry.key: List.unmodifiable(entry.value.map((channel) => channel.name)),
      },
      savedChannelCount: savedCount,
      channelMapBuildCount: rawChannelMap.isEmpty && categories.isEmpty ? 0 : 1,
      cacheReplaced: true,
      logs: List.unmodifiable(logs),
    );
  }

  M3uCacheReloadReport _keepExisting(
    List<String> existingCategoryTitles,
    List<String> logs,
    int mapBuildCount,
  ) =>
      M3uCacheReloadReport(
        savedCategoryTitles: List.unmodifiable(existingCategoryTitles),
        savedChannelNamesByCategory: const {},
        savedChannelCount: 0,
        channelMapBuildCount: mapBuildCount == 0 ? 0 : 1,
        cacheReplaced: false,
        logs: List.unmodifiable(logs),
      );

  Map<String, List<M3uCacheReloadChannel>> _buildChannelMapOnce(
    List<String> categories,
    Map<String, List<M3uCacheReloadChannel>> Function(List<String>) loader,
    Set<String> failedCategories,
  ) {
    final loaded = loader(List.unmodifiable(categories));
    final result = <String, List<M3uCacheReloadChannel>>{};
    for (final category in categories) {
      if (_containsIgnoreCase(failedCategories, category)) continue;
      final match = loaded.keys.where((key) => _key(key) == _key(category));
      if (match.isEmpty) continue;
      final channels = loaded[match.first];
      if (channels != null && channels.isNotEmpty) {
        result[category] = List.of(channels);
      }
    }
    return result;
  }

  List<String> _filterCategories(
    List<String> categories,
    Map<String, List<M3uCacheReloadChannel>> channelsMap,
    List<String> logs,
  ) {
    final all = _firstOrNull(categories.where(_isAll));
    final nonAll = categories.where((category) => !_isAll(category)).toList();
    if (nonAll.length == 1) {
      final single = nonAll.single;
      logs.add("Single non-All category detected. Treating as 'All' - ignoring category name '$single'");
      final sourceKey = channelsMap.keys.where((key) => _key(key) == _key(single));
      if (sourceKey.isNotEmpty) {
        final additions = channelsMap.remove(sourceKey.first) ?? const [];
        final allKey = _firstOrNull(channelsMap.keys.where(_isAll)) ?? 'All';
        channelsMap[allKey] = _mergeChannels(channelsMap[allKey] ?? const [], additions);
      }
      return [all ?? 'All'];
    }

    final nonEmpty = <String>[];
    for (final category in nonAll) {
      final bucketKey = channelsMap.keys.where((key) => _key(key) == _key(category));
      final hasChannels = bucketKey.isNotEmpty &&
          (channelsMap[bucketKey.first]?.isNotEmpty ?? false);
      if (hasChannels) {
        nonEmpty.add(category);
      } else {
        logs.add('Filtering out empty category: $category');
      }
    }

    if (nonEmpty.isEmpty && all == null && channelsMap.isNotEmpty) {
      logs.add('All categories filtered out. Creating All category with accumulated channels.');
      final merged = _mergeChannels(
        const [],
        channelsMap.values.expand((channels) => channels).toList(),
      );
      channelsMap
        ..clear()
        ..['All'] = merged;
      return ['All'];
    }

    return [
      ?all,
      for (final category in nonEmpty)
        if (!_isUncategorized(category) ||
            (channelsMap[category]?.isNotEmpty ??
                channelsMap.entries.any((entry) =>
                    _key(entry.key) == _key(category) && entry.value.isNotEmpty)))
          category,
    ];
  }

  List<M3uCacheReloadChannel> _mergeChannels(
    List<M3uCacheReloadChannel> existing,
    List<M3uCacheReloadChannel> additions,
  ) {
    final unique = <String, M3uCacheReloadChannel>{};
    for (final channel in [...existing, ...additions]) {
      unique.putIfAbsent(_channelKey(channel), () => channel);
    }
    return unique.values.toList();
  }

  List<String> _uniqueTitles(List<String> titles) {
    final found = <String, String>{};
    for (final title in titles) {
      final trimmed = title.trim();
      if (trimmed.isNotEmpty) found.putIfAbsent(_key(trimmed), () => trimmed);
    }
    return found.values.toList();
  }

  int _totalChannels(Map<String, List<M3uCacheReloadChannel>> channels) =>
      channels.values.fold(0, (count, rows) => count + rows.length);

  int _uniqueChannelCount(Map<String, List<M3uCacheReloadChannel>> channels) =>
      channels.values.expand((rows) => rows).map(_channelKey).toSet().length;

  bool _containsIgnoreCase(Iterable<String> values, String value) =>
      values.any((candidate) => _key(candidate) == _key(value));

  String? _firstOrNull(Iterable<String> values) {
    for (final value in values) {
      return value;
    }
    return null;
  }

  String _channelKey(M3uCacheReloadChannel channel) =>
      channel.id.trim().isNotEmpty
      ? 'id:${channel.id.trim().toLowerCase()}'
      : 'name:${channel.name.trim().toLowerCase()}';

  String _key(String value) => value.trim().toLowerCase();
  bool _isAll(String title) => _key(title) == 'all';
  bool _isUncategorized(String title) => _key(title) == 'uncategorized';
}
