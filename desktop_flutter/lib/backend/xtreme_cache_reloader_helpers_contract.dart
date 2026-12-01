import 'dart:convert';

class XtremeCacheCredential {
  const XtremeCacheCredential({
    required this.username,
    required this.password,
    this.token,
  });

  final String username;
  final String password;
  final String? token;
}

class XtremeCacheHelperChannel {
  const XtremeCacheHelperChannel({
    required this.channelId,
    required this.categoryId,
  });

  final String channelId;
  final String categoryId;
}

class XtremeCacheHelperCategory {
  const XtremeCacheHelperCategory({required this.categoryId, required this.title});

  final String categoryId;
  final String title;
}

class XtremeCacheChannelGrouping {
  const XtremeCacheChannelGrouping({required this.matchedByCategory, required this.orphaned});

  final Map<String, List<XtremeCacheHelperChannel>> matchedByCategory;
  final List<XtremeCacheHelperChannel> orphaned;
}

class XtremeCategoryFetchResult {
  const XtremeCategoryFetchResult({
    required this.channelsByCategory,
    required this.rawCount,
    required this.filteredCount,
  });

  final Map<String, List<XtremeCacheHelperChannel>> channelsByCategory;
  final int rawCount;
  final int filteredCount;
}

class XtremeEmptyFetchHandling {
  const XtremeEmptyFetchHandling({required this.handled});

  final bool handled;
}

class XtremeCacheReloaderHelpersContract {
  const XtremeCacheReloaderHelpersContract();

  List<XtremeCacheCredential> credentialAccounts({
    required XtremeCacheCredential account,
    String? groupedCredentialsJson,
  }) {
    final entries = <XtremeCacheCredential>[];
    if (groupedCredentialsJson != null && groupedCredentialsJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(groupedCredentialsJson);
        if (decoded is List) {
          final seen = <String>{};
          for (final item in decoded) {
            if (item is! Map) continue;
            final groupedUsername = (item['username']?.toString() ?? '').trim();
            final groupedPassword = item['password']?.toString() ?? '';
            if (groupedUsername.isEmpty || groupedPassword.trim().isEmpty) continue;
            final identity = '$groupedUsername\u0000$groupedPassword';
            if (seen.add(identity)) {
              entries.add(XtremeCacheCredential(
                username: groupedUsername,
                password: groupedPassword,
              ));
            }
          }
        }
      } on FormatException {
        // Invalid grouped credentials fall back to the account's own login.
      }
    }
    return entries.isEmpty
        ? [account]
        : entries;
  }

  bool isVodOrSeriesAction(String action) => action == 'vod' || action == 'series';

  bool hasUsableGlobalLookupChannels(List<XtremeCacheHelperChannel> channels) =>
      channels.isNotEmpty;

  bool hasCategoryAssignments(List<XtremeCacheHelperChannel> channels) =>
      channels.any((channel) => channel.categoryId.trim().isNotEmpty);

  XtremeCacheChannelGrouping groupChannelsByKnownCategory(
    List<XtremeCacheHelperChannel> channels,
    List<XtremeCacheHelperCategory> categories,
  ) {
    final knownIds = categories.map((category) => category.categoryId).toSet();
    final matched = <String, List<XtremeCacheHelperChannel>>{};
    final orphaned = <XtremeCacheHelperChannel>[];
    for (final channel in channels) {
      final id = channel.categoryId.trim();
      if (id.isNotEmpty && knownIds.contains(id)) {
        matched.putIfAbsent(id, () => []).add(channel);
      } else {
        orphaned.add(channel);
      }
    }
    return XtremeCacheChannelGrouping(
      matchedByCategory: matched,
      orphaned: orphaned,
    );
  }

  List<XtremeCacheHelperCategory> categoriesWithUncategorizedIfNeeded(
    List<XtremeCacheHelperCategory> categories,
    List<XtremeCacheHelperChannel> orphans,
  ) {
    final result = List<XtremeCacheHelperCategory>.of(categories);
    if (orphans.isNotEmpty && !categories.any(isUncategorizedCategory)) {
      result.add(const XtremeCacheHelperCategory(
        categoryId: 'uncategorized',
        title: 'Uncategorized',
      ));
    }
    return result;
  }

  bool isUncategorizedCategory(XtremeCacheHelperCategory category) =>
      category.categoryId == 'uncategorized' ||
      category.title.toLowerCase() == 'uncategorized';

  XtremeCacheHelperCategory? findUncategorizedCategory(
    Map<String, XtremeCacheHelperCategory> categoriesById,
  ) {
    for (final category in categoriesById.values) {
      if (isUncategorizedCategory(category)) return category;
    }
    return null;
  }

  XtremeEmptyFetchHandling handleEmptyCategoryFetchResult({
    required XtremeCategoryFetchResult result,
    required bool censoringEnabled,
  }) => XtremeEmptyFetchHandling(handled: result.rawCount == 0);
}
