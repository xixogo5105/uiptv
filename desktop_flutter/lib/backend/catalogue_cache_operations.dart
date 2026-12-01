class CachedCategoryEntry<T> {
  const CachedCategoryEntry({
    required this.localId,
    required this.providerId,
    required this.mode,
    required this.items,
  });

  final String localId;
  final String providerId;
  final String mode;
  final List<T> items;
}

class CategoryRemovalResult<T> {
  const CategoryRemovalResult({
    required this.categories,
    required this.removedCategoryCount,
    required this.removedItemCount,
  });

  final List<CachedCategoryEntry<T>> categories;
  final int removedCategoryCount;
  final int removedItemCount;
}

/// Removes cached categories by their local row IDs and selected account mode.
class CatalogueCacheOperations {
  const CatalogueCacheOperations();

  CategoryRemovalResult<T> removeCategories<T>({
    required List<CachedCategoryEntry<T>> categories,
    required String mode,
    required List<String> localCategoryIds,
  }) {
    final ids = localCategoryIds.map((id) => id.trim()).toSet();
    if (ids.any((id) => id.toLowerCase() == 'all')) {
      throw ArgumentError('The All category cannot be removed');
    }
    final removed = categories.where((category) =>
        category.mode == mode && ids.contains(category.localId));
    final removedCategoryIds = removed.map((category) => category.localId).toSet();
    final removedItemCount = categories
        .where((category) => removedCategoryIds.contains(category.localId))
        .fold<int>(0, (count, category) => count + category.items.length);
    return CategoryRemovalResult<T>(
      categories: List.unmodifiable([
        for (final category in categories)
          if (!removedCategoryIds.contains(category.localId)) category,
      ]),
      removedCategoryCount: removedCategoryIds.length,
      removedItemCount: removedItemCount,
    );
  }
}
