enum CategoryProviderKind { m3u, stalker, xtream, other }

class CategoryResolverAccount {
  const CategoryResolverAccount({
    required this.kind,
    required this.cacheEnabled,
  });

  final CategoryProviderKind kind;
  final bool cacheEnabled;
}

class CategoryResolverCategory {
  const CategoryResolverCategory({
    required this.databaseId,
    required this.providerId,
    required this.title,
  });

  final String databaseId;
  final String providerId;
  final String title;
}

class CategoryResolver {
  static const allCategoryId = 'all';
  static const liveCategoryIdPrefix = 'live:';

  List<CategoryResolverCategory> resolveCategories(
    CategoryResolverAccount account,
    List<CategoryResolverCategory>? categories, {
    required bool Function(String databaseId) hasCachedLiveChannels,
  }) {
    var processed = List<CategoryResolverCategory>.of(categories ?? const []);
    final isM3u = account.kind == CategoryProviderKind.m3u;
    if (isM3u && account.cacheEnabled) {
      processed = processed
          .where((category) =>
              !_isUncategorized(category) ||
              hasCachedLiveChannels(category.databaseId))
          .toList();
    }

    final hasAll = processed.any(_isAllCategory);
    final providerNeedsMultipleCategories =
        account.kind == CategoryProviderKind.stalker ||
        account.kind == CategoryProviderKind.xtream;
    if (hasAll || (providerNeedsMultipleCategories && processed.length >= 2)) {
      return processed;
    }

    return [
      const CategoryResolverCategory(
        databaseId: allCategoryId,
        providerId: allCategoryId,
        title: 'All',
      ),
      ...processed,
    ];
  }

  bool _isUncategorized(CategoryResolverCategory category) =>
      category.title.trim().toLowerCase() == 'uncategorized';

  bool _isAllCategory(CategoryResolverCategory category) =>
      _isAllValue(category.title) ||
      _isAllValue(category.providerId) ||
      _isAllValue(category.databaseId);

  bool _isAllValue(String value) {
    final normalized = value.trim().toLowerCase();
    return normalized == allCategoryId || normalized == 'all';
  }
}
