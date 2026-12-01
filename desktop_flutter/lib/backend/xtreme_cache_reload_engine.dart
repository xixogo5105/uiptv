import 'xtreme_cache_reload_control_flow.dart';

class XtremeReloadCredential {
  const XtremeReloadCredential({required this.username, required this.password});

  final String username;
  final String password;
}

class XtremeReloadCategoryData {
  const XtremeReloadCategoryData({required this.id, required this.title});

  final String id;
  final String title;
}

class XtremeReloadChannelData {
  const XtremeReloadChannelData({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.command,
  });

  final String id;
  final String categoryId;
  final String name;
  final String command;
}

class XtremeReloadSnapshot {
  const XtremeReloadSnapshot({
    required this.categoriesByAction,
    required this.channelsByCategory,
  });

  final Map<XtremeReloadAction, List<XtremeReloadCategoryData>> categoriesByAction;
  final Map<String, List<XtremeReloadChannelData>> channelsByCategory;

  int get channelCount =>
      channelsByCategory.values.fold(0, (count, channels) => count + channels.length);
}

typedef XtremeCategoriesFetch = List<XtremeReloadCategoryData> Function(
  XtremeReloadAccount account,
  XtremeReloadCredential credential,
);
typedef XtremeGlobalChannelsFetch = List<XtremeReloadChannelData> Function(
  XtremeReloadAccount account,
  XtremeReloadCredential credential,
);
typedef XtremeCategoryChannelsFetch = List<XtremeReloadChannelData> Function(
  String categoryId,
  XtremeReloadAccount account,
  XtremeReloadCredential credential,
);

/// Loads an Xtreme catalogue into a snapshot and publishes only after a full
/// category fallback succeeds, preserving the current cache on partial failure.
class XtremeCacheReloadEngine {
  const XtremeCacheReloadEngine();

  static const uncategorizedId = 'uncategorized';
  static const uncategorizedTitle = 'Uncategorized';

  XtremeReloadSnapshot reload({
    required XtremeReloadAccount account,
    required List<XtremeReloadCredential> credentials,
    required XtremeCategoriesFetch fetchCategories,
    required XtremeGlobalChannelsFetch fetchGlobalChannels,
    required XtremeCategoryChannelsFetch fetchCategoryChannels,
    required void Function(XtremeReloadSnapshot snapshot) save,
  }) {
    final originalAction = account.action;
    final categorySnapshot = <XtremeReloadAction, List<XtremeReloadCategoryData>>{};
    final channelsByCategory = <String, List<XtremeReloadChannelData>>{};
    try {
      final categories = _mergeCategories(account, credentials, fetchCategories);
      categorySnapshot[originalAction] = categories;
      if (originalAction != XtremeReloadAction.itv) {
        final snapshot = XtremeReloadSnapshot(
          categoriesByAction: _freezeCategories(categorySnapshot),
          channelsByCategory: const {},
        );
        save(snapshot);
        return snapshot;
      }

      final allChannels = _fetchGlobalChannels(
        account,
        credentials,
        fetchGlobalChannels,
      );
      if (allChannels.isEmpty) {
        for (final category in categories) {
          final categoryChannels = <XtremeReloadChannelData>[];
          for (final credential in credentials) {
            try {
              categoryChannels.addAll(
                fetchCategoryChannels(category.id, account, credential),
              );
            } catch (error) {
              throw StateError('Category fetch failed; keeping existing cache: $error');
            }
          }
          if (categoryChannels.isNotEmpty) {
            channelsByCategory[category.id] = _mergeChannels(categoryChannels);
          }
        }
      } else {
        final knownCategories = {for (final category in categories) category.id};
        final orphans = <XtremeReloadChannelData>[];
        for (final channel in allChannels) {
          final categoryId = channel.categoryId.trim();
          if (categoryId.isNotEmpty && knownCategories.contains(categoryId)) {
            channelsByCategory.putIfAbsent(categoryId, () => []).add(channel);
          } else {
            orphans.add(channel);
          }
        }
        if (orphans.isNotEmpty) {
          channelsByCategory[uncategorizedId] = _mergeChannels(orphans);
          if (!categories.any(_isUncategorized)) {
            categorySnapshot[originalAction] = [
              ...categories,
              const XtremeReloadCategoryData(
                id: uncategorizedId,
                title: uncategorizedTitle,
              ),
            ];
          }
        }
        for (final id in channelsByCategory.keys.toList()) {
          channelsByCategory[id] = _mergeChannels(channelsByCategory[id]!);
        }
      }

      for (final action in [XtremeReloadAction.vod, XtremeReloadAction.series]) {
        account.action = action;
        try {
          categorySnapshot[action] = _mergeCategories(
            account,
            credentials,
            fetchCategories,
          );
        } catch (_) {
          categorySnapshot[action] = const [];
        }
      }
      final snapshot = XtremeReloadSnapshot(
        categoriesByAction: _freezeCategories(categorySnapshot),
        channelsByCategory: {
          for (final entry in channelsByCategory.entries)
            entry.key: List.unmodifiable(entry.value),
        },
      );
      save(snapshot);
      return snapshot;
    } finally {
      account.action = originalAction;
    }
  }

  List<XtremeReloadCategoryData> _mergeCategories(
    XtremeReloadAccount account,
    List<XtremeReloadCredential> credentials,
    XtremeCategoriesFetch fetch,
  ) {
    final merged = <String, XtremeReloadCategoryData>{};
    Object? lastFailure;
    for (final credential in credentials) {
      try {
        for (final category in fetch(account, credential)) {
          if (category.id.trim().isNotEmpty) merged.putIfAbsent(category.id, () => category);
        }
      } catch (error) {
        lastFailure = error;
      }
    }
    if (merged.isEmpty && lastFailure != null) {
      throw StateError('Category list failed: $lastFailure');
    }
    return merged.values.toList(growable: false);
  }

  List<XtremeReloadChannelData> _fetchGlobalChannels(
    XtremeReloadAccount account,
    List<XtremeReloadCredential> credentials,
    XtremeGlobalChannelsFetch fetch,
  ) {
    final merged = <String, XtremeReloadChannelData>{};
    try {
      for (final credential in credentials) {
        for (final channel in fetch(account, credential)) {
          final key = '${channel.id.trim().toLowerCase()}|${channel.name.trim().toLowerCase()}';
          merged.putIfAbsent(key, () => channel);
        }
      }
    } catch (_) {
      return const [];
    }
    return merged.values.toList(growable: false);
  }

  List<XtremeReloadChannelData> _mergeChannels(
    Iterable<XtremeReloadChannelData> channels,
  ) {
    final merged = <String, XtremeReloadChannelData>{};
    for (final channel in channels) {
      final key = '${channel.id.trim().toLowerCase()}|${channel.name.trim().toLowerCase()}';
      merged.putIfAbsent(key, () => channel);
    }
    return merged.values.toList(growable: false);
  }

  bool _isUncategorized(XtremeReloadCategoryData category) =>
      category.id == uncategorizedId ||
      category.title.toLowerCase() == uncategorizedTitle.toLowerCase();

  Map<XtremeReloadAction, List<XtremeReloadCategoryData>> _freezeCategories(
    Map<XtremeReloadAction, List<XtremeReloadCategoryData>> categories,
  ) => {
    for (final entry in categories.entries)
      entry.key: List.unmodifiable(entry.value),
  };
}
