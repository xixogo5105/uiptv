/// Rows copied from the account cache tables used by the category-removal use case.
class CachedCategory {
  const CachedCategory({
    required this.dbId,
    required this.providerId,
    required this.accountId,
    required this.kind,
  });

  final String dbId;
  final String providerId;
  final String accountId;
  final String kind;
}

class CachedItem {
  const CachedItem({
    required this.id,
    required this.accountId,
    required this.categoryId,
    required this.kind,
    this.parentId,
  });

  final String id;
  final String accountId;
  final String categoryId;
  final String kind;
  final String? parentId;
}

class CategoryCacheRemovalState {
  CategoryCacheRemovalState({
    required List<CachedCategory> categories,
    required List<CachedItem> channels,
    required List<CachedItem> episodes,
    required List<CachedItem> bookmarks,
    required List<CachedItem> watchStates,
    required List<CachedItem> watchingNowSnapshots,
    this.freelistPages = 0,
  }) : categories = List.of(categories),
       channels = List.of(channels),
       episodes = List.of(episodes),
       bookmarks = List.of(bookmarks),
       watchStates = List.of(watchStates),
       watchingNowSnapshots = List.of(watchingNowSnapshots);

  final List<CachedCategory> categories;
  final List<CachedItem> channels;
  final List<CachedItem> episodes;
  final List<CachedItem> bookmarks;
  final List<CachedItem> watchStates;
  final List<CachedItem> watchingNowSnapshots;
  int freelistPages;
}

class CategoryCacheRemovalResult {
  const CategoryCacheRemovalResult({
    required this.requestedCategoryCount,
    required this.removedCategoryCount,
    required this.removedItemCount,
  });

  final int requestedCategoryCount;
  final int removedCategoryCount;
  final int removedItemCount;
}

/// Behavioural contract for removing selected cached categories.
class CategoryCacheRemovalService {
  CategoryCacheRemovalService._();

  static final CategoryCacheRemovalService _instance =
      CategoryCacheRemovalService._();

  static CategoryCacheRemovalService getInstance() => _instance;

  CategoryCacheRemovalResult removeCachedCategories({
    required CategoryCacheRemovalState state,
    required String accountId,
    required String accountAction,
    required List<String> categoryDbIds,
  }) {
    final account = accountId.trim();
    if (account.isEmpty) {
      return const CategoryCacheRemovalResult(
        requestedCategoryCount: 0,
        removedCategoryCount: 0,
        removedItemCount: 0,
      );
    }

    final action = accountAction.trim().toLowerCase();
    if (action != 'itv' && action != 'vod' && action != 'series') {
      throw ArgumentError.value(accountAction, 'accountAction');
    }
    final categoryKind = action == 'itv' ? 'live' : action;

    // Match the Java service: trim IDs, ignore the synthetic All category,
    // and retain the first occurrence of each requested database ID.
    final requestedIds = <String>{};
    for (final rawId in categoryDbIds) {
      final id = rawId.trim();
      if (id.isNotEmpty && id.toLowerCase() != 'all') requestedIds.add(id);
    }
    if (requestedIds.isEmpty) {
      return const CategoryCacheRemovalResult(
        requestedCategoryCount: 0,
        removedCategoryCount: 0,
        removedItemCount: 0,
      );
    }

    final selected = state.categories
        .where((category) =>
            category.accountId == account &&
            category.kind.toLowerCase() == categoryKind &&
            requestedIds.contains(category.dbId))
        .toList(growable: false);
    if (selected.isEmpty) {
      return CategoryCacheRemovalResult(
        requestedCategoryCount: requestedIds.length,
        removedCategoryCount: 0,
        removedItemCount: 0,
      );
    }

    final rowIds = selected.map((category) => category.dbId).toSet();
    final providerIds = selected
        .map((category) => category.providerId.trim())
        .toSet();

    var removedItems = 0;
    if (action == 'itv') {
      removedItems = state.channels.length;
      state.channels.removeWhere((item) =>
          item.kind.toLowerCase() == 'live' && rowIds.contains(item.categoryId));
      removedItems -= state.channels.length;
    } else if (action == 'vod') {
      removedItems = state.channels.length;
      state.channels.removeWhere((item) =>
          item.accountId == account &&
          item.kind.toLowerCase() == 'vod' &&
          providerIds.contains(item.categoryId));
      removedItems -= state.channels.length;
    } else {
      removedItems = state.channels.length + state.episodes.length;
      state.channels.removeWhere((item) =>
          item.accountId == account &&
          item.kind.toLowerCase() == 'series' &&
          providerIds.contains(item.categoryId));
      state.episodes.removeWhere((item) =>
          item.accountId == account &&
          item.kind.toLowerCase() == 'episode' &&
          providerIds.contains(item.categoryId));
      removedItems -= state.channels.length + state.episodes.length;
    }

    state.categories.removeWhere((category) =>
        category.accountId == account &&
        category.kind.toLowerCase() == categoryKind &&
        rowIds.contains(category.dbId));
    final removedCategories = selected.length;
    if (removedCategories > 0 || removedItems > 0) state.freelistPages = 0;

    return CategoryCacheRemovalResult(
      requestedCategoryCount: requestedIds.length,
      removedCategoryCount: removedCategories,
      removedItemCount: removedItems,
    );
  }
}
