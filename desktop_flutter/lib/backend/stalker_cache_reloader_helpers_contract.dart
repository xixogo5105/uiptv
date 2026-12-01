import 'dart:convert';

class StalkerCacheHelperChannel {
  const StalkerCacheHelperChannel({
    required this.id,
    required this.categoryId,
    required this.extraJson,
  });

  final String id;
  final String categoryId;
  final String extraJson;
}

class StalkerCacheHelperCategory {
  const StalkerCacheHelperCategory({required this.categoryId, required this.title});

  final String categoryId;
  final String title;
}

class StalkerCacheChannelGrouping {
  const StalkerCacheChannelGrouping({
    required this.matchedChannelsByCategoryId,
    required this.orphanedChannels,
  });

  final Map<String, List<StalkerCacheHelperChannel>> matchedChannelsByCategoryId;
  final List<StalkerCacheHelperChannel> orphanedChannels;
}

class StalkerCategoryPageOutcome {
  const StalkerCategoryPageOutcome({required this.complete});

  final bool complete;
}

class StalkerCatalogueParseOutcome {
  const StalkerCatalogueParseOutcome({required this.channels});

  final List<StalkerCacheHelperChannel>? channels;
}

class StalkerCacheReloaderHelpersContract {
  const StalkerCacheReloaderHelpersContract();

  List<StalkerCacheHelperCategory> deriveCategoriesFromChannels(
    List<StalkerCacheHelperChannel?>? channels,
  ) {
    if (channels == null || channels.isEmpty) return const [];
    final titleByGenreId = <String, String>{};
    for (final channel in channels) {
      final genreId = channel?.categoryId.trim() ?? '';
      if (genreId.isEmpty) continue;
      final title = resolveGenreTitle(channel)?.trim() ?? '';
      if (title.isNotEmpty) titleByGenreId.putIfAbsent(genreId, () => title);
    }
    return [
      for (final entry in titleByGenreId.entries)
        StalkerCacheHelperCategory(categoryId: entry.key, title: entry.value),
    ];
  }

  int countUnnamedGenreIds(
    List<StalkerCacheHelperChannel>? channels,
    List<StalkerCacheHelperCategory>? categories,
  ) {
    if (channels == null || channels.isEmpty) return 0;
    final namedIds = {
      for (final category in categories ?? const <StalkerCacheHelperCategory>[])
        if (category.categoryId.trim().isNotEmpty) category.categoryId.trim(),
    };
    final seen = <String>{};
    for (final channel in channels) {
      final id = channel.categoryId.trim();
      if (id.isNotEmpty && !namedIds.contains(id)) seen.add(id);
    }
    return seen.length;
  }

  String? resolveGenreTitle(StalkerCacheHelperChannel? channel) {
    for (final field in const [
      'category',
      'category_name',
      'genre',
      'genre_name',
      'tv_genre',
    ]) {
      final title = genreTitleFromChannelJson(channel, field);
      if (title != null && title.trim().isNotEmpty) return title;
    }
    return null;
  }

  String? genreTitleFromChannelJson(
    StalkerCacheHelperChannel? channel,
    String field,
  ) {
    if (channel == null || channel.extraJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(channel.extraJson);
      if (decoded is! Map<String, dynamic>) return null;
      final value = decoded[field];
      if (value == null) return null;
      final title = value.toString().trim();
      if (title.isEmpty || title.toLowerCase() == 'null') return null;
      return title;
    } on FormatException {
      return null;
    }
  }

  StalkerCacheChannelGrouping groupChannelsByCategory(
    List<StalkerCacheHelperChannel> channels,
    List<StalkerCacheHelperCategory> categories,
  ) {
    final officialIds = categories.map((category) => category.categoryId).toSet();
    final matched = <String, List<StalkerCacheHelperChannel>>{};
    final orphaned = <StalkerCacheHelperChannel>[];
    for (final channel in channels) {
      final categoryId = channel.categoryId.trim();
      if (categoryId.isNotEmpty && officialIds.contains(categoryId)) {
        matched.putIfAbsent(categoryId, () => []).add(channel);
      } else {
        orphaned.add(channel);
      }
    }
    return StalkerCacheChannelGrouping(
      matchedChannelsByCategoryId: {
        for (final entry in matched.entries)
          entry.key: List.unmodifiable(entry.value),
      },
      orphanedChannels: List.unmodifiable(orphaned),
    );
  }

  List<StalkerCacheHelperCategory> categoriesWithUncategorizedIfNeeded(
    List<StalkerCacheHelperCategory> categories,
    List<StalkerCacheHelperChannel> orphans,
  ) {
    final result = List<StalkerCacheHelperCategory>.of(categories);
    if (orphans.isNotEmpty && !categories.any(isUncategorizedCategory)) {
      result.add(const StalkerCacheHelperCategory(
        categoryId: 'uncategorized',
        title: 'Uncategorized',
      ));
    }
    return result;
  }

  bool isUncategorizedCategory(StalkerCacheHelperCategory category) =>
      category.categoryId == 'uncategorized' ||
      category.title.toLowerCase() == 'uncategorized';

  StalkerCacheHelperCategory? findUncategorizedCategory(
    Map<String, StalkerCacheHelperCategory> categoriesById,
  ) {
    for (final category in categoriesById.values) {
      if (isUncategorizedCategory(category)) return category;
    }
    return null;
  }

  StalkerCategoryPageOutcome categoryPageResult({
    required int page,
    required int total,
    required List<StalkerCacheHelperChannel> pageRows,
    required Map<String, StalkerCacheHelperChannel> accumulated,
    required int categoryCount,
  }) {
    if (total >= 0 && accumulated.length >= total) {
      return const StalkerCategoryPageOutcome(complete: true);
    }
    if (pageRows.isEmpty) {
      if (page == 0 && total != 0) {
        return const StalkerCategoryPageOutcome(complete: false);
      }
      if (total > accumulated.length) {
        throw StateError('Incomplete Stalker category; keeping existing cache.');
      }
      return const StalkerCategoryPageOutcome(complete: true);
    }

    final madeProgress =
        accumulated.length > categoryCount ||
        pageRows.any((row) => !accumulated.containsKey(row.id));
    if (!madeProgress && page != 1) {
      throw StateError('Stalker pagination stopped advancing; keeping existing cache.');
    }
    return const StalkerCategoryPageOutcome(complete: false);
  }

  StalkerCatalogueParseOutcome parseCatalogueJson(String value) {
    if (value.trim().isEmpty) {
      return const StalkerCatalogueParseOutcome(channels: null);
    }
    try {
      final root = jsonDecode(value);
      if (root is! Map<String, dynamic>) {
        return const StalkerCatalogueParseOutcome(channels: []);
      }
      final payload = root['js'] is Map<String, dynamic>
          ? root['js'] as Map<String, dynamic>
          : root;
      final rows = payload['data'];
      if (rows is! List) return const StalkerCatalogueParseOutcome(channels: []);
      final channels = <StalkerCacheHelperChannel>[];
      for (final row in rows) {
        if (row is! Map<String, dynamic> || !row.containsKey('id')) {
          return const StalkerCatalogueParseOutcome(channels: []);
        }
        channels.add(StalkerCacheHelperChannel(
          id: row['id'].toString(),
          categoryId: row['tv_genre_id']?.toString() ?? '',
          extraJson: jsonEncode(row),
        ));
      }
      return StalkerCatalogueParseOutcome(channels: channels);
    } on FormatException {
      return const StalkerCatalogueParseOutcome(channels: []);
    }
  }
}

