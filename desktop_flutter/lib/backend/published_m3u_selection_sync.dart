class PublishedM3uCategorySelection {
  const PublishedM3uCategorySelection({
    required this.accountId,
    required this.categoryName,
    required this.selected,
  });

  final String accountId;
  final String categoryName;
  final bool selected;
}

class PublishedM3uChannelSelection {
  const PublishedM3uChannelSelection({
    required this.accountId,
    required this.categoryName,
    required this.channelId,
    required this.selected,
  });

  final String accountId;
  final String categoryName;
  final String channelId;
  final bool selected;
}

class PublishedM3uSelectionSnapshot {
  PublishedM3uSelectionSnapshot({
    required this.accounts,
    List<String> publishedAccountIds = const [],
    List<PublishedM3uCategorySelection> categories = const [],
    List<PublishedM3uChannelSelection> channels = const [],
  }) : publishedAccountIds = List.of(publishedAccountIds),
       categories = List.of(categories),
       channels = List.of(channels);

  final Map<String, String> accounts;
  final List<String> publishedAccountIds;
  final List<PublishedM3uCategorySelection> categories;
  final List<PublishedM3uChannelSelection> channels;

  String? accountIdByName(String name) {
    for (final entry in accounts.entries) {
      if (entry.value == name) return entry.key;
    }
    return null;
  }

  bool hasPublishedSelection(String accountId) =>
      publishedAccountIds.contains(accountId);

  bool hasCategorySelection(String accountId, String name, bool selected) =>
      categories.any(
        (row) =>
            row.accountId == accountId &&
            row.categoryName == name &&
            row.selected == selected,
      );

  bool hasChannelSelection(
    String accountId,
    String categoryName,
    String channelId,
    bool selected,
  ) => channels.any(
    (row) =>
        row.accountId == accountId &&
        row.categoryName == categoryName &&
        row.channelId == channelId &&
        row.selected == selected,
  );
}

class DatabaseSyncService {
  const DatabaseSyncService();

  void syncDatabases({
    required PublishedM3uSelectionSnapshot source,
    required PublishedM3uSelectionSnapshot target,
    required bool includeConfiguration,
    required bool includeExternalPlayerPaths,
  }) {
    if (!includeConfiguration) return;

    final targetAccountByName = <String, String>{};
    for (final entry in target.accounts.entries) {
      targetAccountByName.putIfAbsent(entry.value, () => entry.key);
    }

    String? remap(String accountId) {
      if (accountId == '__bookmarks__') return accountId;
      final name = source.accounts[accountId];
      if (name == null || name.trim().isEmpty) return null;
      return targetAccountByName[name];
    }

    final published = <String>[];
    for (final accountId in source.publishedAccountIds) {
      final targetId = remap(accountId);
      if (targetId != null && !published.contains(targetId)) published.add(targetId);
    }
    target.publishedAccountIds
      ..clear()
      ..addAll(published);

    final categories = <PublishedM3uCategorySelection>[];
    for (final selection in source.categories) {
      final targetId = remap(selection.accountId);
      if (targetId == null) continue;
      categories.add(PublishedM3uCategorySelection(
        accountId: targetId,
        categoryName: selection.categoryName,
        selected: selection.selected,
      ));
    }
    target.categories
      ..clear()
      ..addAll(categories);

    final channels = <PublishedM3uChannelSelection>[];
    for (final selection in source.channels) {
      final targetId = remap(selection.accountId);
      if (targetId == null) continue;
      channels.add(PublishedM3uChannelSelection(
        accountId: targetId,
        categoryName: selection.categoryName,
        channelId: selection.channelId,
        selected: selection.selected,
      ));
    }
    target.channels
      ..clear()
      ..addAll(channels);
  }
}
