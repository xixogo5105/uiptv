import 'stalker_cache_reloader_helpers_contract.dart';

class StalkerLiveCategoryFallbackResult {
  const StalkerLiveCategoryFallbackResult({
    required this.categories,
    required this.channelsByCategoryId,
    required this.channelCount,
    required this.logs,
  });

  final List<StalkerCacheHelperCategory> categories;
  final Map<String, List<StalkerCacheHelperChannel>> channelsByCategoryId;
  final int channelCount;
  final List<String> logs;
}

/// Recovers a live catalogue when Stalker has no usable genre response.
class StalkerLiveCategoryFallback {
  const StalkerLiveCategoryFallback({
    this.helpers = const StalkerCacheReloaderHelpersContract(),
  });

  static const uncategorizedId = 'uncategorized';
  static const uncategorizedTitle = 'Uncategorized';

  final StalkerCacheReloaderHelpersContract helpers;

  StalkerLiveCategoryFallbackResult loadFromEmptyGenres({
    required List<StalkerCacheHelperChannel> Function() fetchAllChannels,
  }) {
    final logs = <String>[
      'get_genres returned no categories. Deriving categories from get_all_channels...',
    ];
    final channels = fetchAllChannels();
    final namedCategories = helpers.deriveCategoriesFromChannels(channels);
    var categories = namedCategories;

    if (namedCategories.isEmpty && channels.isNotEmpty) {
      logs.add(
        'Portal returned no category names. Grouping ${channels.length} channels under $uncategorizedTitle.',
      );
      categories = const [
        StalkerCacheHelperCategory(
          categoryId: uncategorizedId,
          title: uncategorizedTitle,
        ),
      ];
    } else if (namedCategories.isNotEmpty) {
      final unnamedCount = helpers.countUnnamedGenreIds(
        channels,
        namedCategories,
      );
      if (unnamedCount > 0) {
        logs.add(
          '$unnamedCount genre ids had no category name; their channels will be grouped as $uncategorizedTitle',
        );
      }
    } else {
      logs.add('No categories found. Keeping existing cache.');
    }
    logs.add(
      'Derived ${categories.length} categories from ${channels.length} channels',
    );

    final grouping = helpers.groupChannelsByCategory(channels, categories);
    final savedCategories = helpers.categoriesWithUncategorizedIfNeeded(
      categories,
      grouping.orphanedChannels,
    );
    final byCategory = <String, List<StalkerCacheHelperChannel>>{
      for (final entry in grouping.matchedChannelsByCategoryId.entries)
        entry.key: List.of(entry.value),
    };
    if (grouping.orphanedChannels.isNotEmpty) {
      final uncategorized = savedCategories.where(
        helpers.isUncategorizedCategory,
      );
      if (uncategorized.isNotEmpty) {
        final id = uncategorized.first.categoryId;
        byCategory.putIfAbsent(id, () => []).addAll(grouping.orphanedChannels);
      }
    }
    return StalkerLiveCategoryFallbackResult(
      categories: List.unmodifiable(savedCategories),
      channelsByCategoryId: {
        for (final entry in byCategory.entries)
          entry.key: List.unmodifiable(entry.value),
      },
      channelCount: channels.length,
      logs: List.unmodifiable(logs),
    );
  }
}
