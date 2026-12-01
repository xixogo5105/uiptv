import 'dart:convert';
import 'dart:async';

import 'stalker_cache_reloader_helpers_contract.dart';
import 'stalker_catalogue_reader.dart';
import 'stalker_category_paging.dart';

class StalkerBulkHttpResult {
  const StalkerBulkHttpResult({
    required this.statusCode,
    required this.body,
    this.transportError,
  });

  final int statusCode;
  final String body;
  final String? transportError;
}

typedef StalkerBulkRequest = FutureOr<StalkerBulkHttpResult> Function(
  Map<String, String> parameters,
);
typedef StalkerOtherModeCategoriesRequest =
    FutureOr<List<Map<String, Object?>>> Function(
  String action,
);

class StalkerCacheReloadSnapshot {
  const StalkerCacheReloadSnapshot({
    required this.categories,
    required this.channels,
    required this.otherModeCategories,
    required this.cacheReplaced,
    required this.reportedTotalItems,
  });

  final List<StalkerCacheHelperCategory> categories;
  final List<StalkerCatalogueChannel> channels;
  final Map<String, List<Map<String, Object?>>> otherModeCategories;
  final bool cacheReplaced;
  final int? reportedTotalItems;
}

/// Runs the bounded Stalker bulk request sequence and publishes only a complete
/// bulk or paged snapshot. Request and database adapters remain injectable.
class StalkerCacheReloadEngine {
  const StalkerCacheReloadEngine({
    this.reader = const StalkerCatalogueReader(),
    this.categoryPageLoader = const StalkerCategoryPageLoader(),
  });

  final StalkerCatalogueReader reader;
  final StalkerCategoryPageLoader categoryPageLoader;

  Future<StalkerCacheReloadSnapshot> reload({
    required Future<List<Map<String, Object?>>> Function() fetchGenres,
    required StalkerBulkRequest fetchBulk,
    required Future<Map<String, Object?>> Function({
      required String categoryId,
      required int page,
    }) fetchCategoryPage,
    required StalkerOtherModeCategoriesRequest fetchOtherModeCategories,
    required StalkerCacheSnapshot existing,
    void Function(StalkerCacheReloadSnapshot snapshot)? save,
  }) async {
    final genres = await fetchGenres();
    final categories = _parseGenres(genres);
    final requestShapes = <Map<String, String>>[
      _bulkParameters(),
      _bulkParameters(page: 0, perPage: 99999),
      _bulkParameters(page: 1, perPage: 99999),
    ];
    List<StalkerCatalogueChannel> channels = const [];
    int? reportedTotal;
    for (final parameters in requestShapes) {
      final result = await fetchBulk(parameters);
      if (result.transportError != null && result.statusCode < 0) break;
      if (result.statusCode < 200 || result.statusCode >= 300) continue;
      try {
        final parsed = reader.read(result.body);
        if (parsed.isEmpty) continue;
        channels = parsed;
        reportedTotal = _totalItems(result.body);
        break;
      } on FormatException {
        // An unsupported/empty response shape is followed by the next bounded
        // request shape, matching the Java reloader's bulk probe order.
      }
    }

    if (channels.isEmpty) {
      final pageResult = await categoryPageLoader.reload(
        fetchGenres: () async => genres,
        fetchPage: fetchCategoryPage,
        existing: const StalkerCacheSnapshot(categoryTitles: [], channels: []),
      );
      channels = [
        for (final channel in pageResult.channels)
          (
            channelId: channel.id,
            categoryId: channel.categoryId,
            command: channel.command,
            name: channel.name,
            number: channel.number,
            logo: channel.logo,
            extraJson: channel.extraJson,
          ),
      ];
      if (channels.isEmpty) return _preserve(existing, categories);
    }

    final liveCategories = _categoriesForChannels(categories, channels);
    final grouped = <String, List<StalkerCatalogueChannel>>{};
    final knownIds = liveCategories.map((category) => category.categoryId).toSet();
    final orphans = <StalkerCatalogueChannel>[];
    for (final channel in channels) {
      if (channel.categoryId.trim().isNotEmpty &&
          knownIds.contains(channel.categoryId.trim())) {
        grouped.putIfAbsent(channel.categoryId.trim(), () => []).add(channel);
      } else {
        orphans.add(channel);
      }
    }
    var finalCategories = List<StalkerCacheHelperCategory>.of(liveCategories);
    if (orphans.isNotEmpty &&
        !finalCategories.any(const StalkerCacheReloaderHelpersContract().isUncategorizedCategory)) {
      finalCategories.add(const StalkerCacheHelperCategory(
        categoryId: 'uncategorized',
        title: 'Uncategorized',
      ));
    }
    if (orphans.isNotEmpty) {
      final uncategorized = finalCategories.firstWhere(
        const StalkerCacheReloaderHelpersContract().isUncategorizedCategory,
      );
      grouped.putIfAbsent(uncategorized.categoryId, () => []).addAll(orphans);
    }
    final cachedChannels = [
      for (final category in finalCategories) ...?grouped[category.categoryId],
    ];
    final secondary = <String, List<Map<String, Object?>>>{};
    for (final action in const ['vod', 'series']) {
      secondary[action] = List.unmodifiable(
        await fetchOtherModeCategories(action),
      );
    }
    final snapshot = StalkerCacheReloadSnapshot(
      categories: List.unmodifiable(finalCategories),
      channels: List.unmodifiable(cachedChannels),
      otherModeCategories: Map.unmodifiable(secondary),
      cacheReplaced: true,
      reportedTotalItems: reportedTotal,
    );
    save?.call(snapshot);
    return snapshot;
  }

  Map<String, String> _bulkParameters({int? page, int? perPage}) => {
    'type': 'itv',
    'action': 'get_all_channels',
    if (page != null) 'p': '$page',
    if (perPage != null) 'per_page': '$perPage',
  };

  List<StalkerCacheHelperCategory> _parseGenres(
    List<Map<String, Object?>> genres,
  ) => [
    for (final genre in genres)
      if (_text(genre['id']).isNotEmpty && _text(genre['title']).isNotEmpty)
        StalkerCacheHelperCategory(
          categoryId: _text(genre['id']),
          title: _text(genre['title']),
        ),
  ];

  List<StalkerCacheHelperCategory> _categoriesForChannels(
    List<StalkerCacheHelperCategory> categories,
    List<StalkerCatalogueChannel> channels,
  ) => categories.isEmpty
      ? const [
          StalkerCacheHelperCategory(
            categoryId: 'uncategorized',
            title: 'Uncategorized',
          ),
        ]
      : categories;

  StalkerCacheReloadSnapshot _preserve(
    StalkerCacheSnapshot existing,
    List<StalkerCacheHelperCategory> categories,
  ) => StalkerCacheReloadSnapshot(
    categories: List.unmodifiable([
      for (final title in existing.categoryTitles)
        StalkerCacheHelperCategory(categoryId: title, title: title),
    ]),
    channels: List.unmodifiable([
      for (final channel in existing.channels)
        (
          channelId: channel.id,
          categoryId: channel.categoryId,
          command: '',
          name: channel.name,
          number: '',
          logo: '',
          extraJson: channel.extraJson,
        ),
    ]),
    otherModeCategories: const {},
    cacheReplaced: false,
    reportedTotalItems: null,
  );

  int? _totalItems(String body) {
    try {
      final root = jsonDecode(body);
      if (root is! Map) return null;
      final js = root['js'];
      final payload = js is Map ? js : root;
      final value = payload['total_items'];
      return value is int ? value : int.tryParse('$value');
    } on FormatException {
      return null;
    }
  }

  String _text(Object? value) => value?.toString().trim() ?? '';
}
