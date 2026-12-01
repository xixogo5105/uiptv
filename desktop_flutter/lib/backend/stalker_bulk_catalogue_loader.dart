import 'stalker_cache_reloader_helpers_contract.dart';
import 'stalker_live_category_fallback.dart';
import 'stalker_category_paging.dart';

class StalkerBulkChannelResponse {
  const StalkerBulkChannelResponse.success(this.body) : transportError = null;

  const StalkerBulkChannelResponse.transportFailure(this.transportError)
    : body = null;

  final String? body;
  final String? transportError;

  bool get succeeded => transportError == null;
}

typedef StalkerGenresFetcher = Future<List<Map<String, Object?>>> Function();
typedef StalkerBulkChannelsFetcher =
    Future<StalkerBulkChannelResponse> Function();

class StalkerBulkCatalogueOutcome {
  const StalkerBulkCatalogueOutcome({
    required this.categories,
    required this.channels,
    required this.logs,
    required this.cacheReplaced,
  });

  final List<StalkerCacheHelperCategory> categories;
  final List<StalkerCacheHelperChannel> channels;
  final List<String> logs;
  final bool cacheReplaced;
}

/// Loads the Stalker live catalogue from its bulk endpoint.
///
/// The endpoint is requested once. A transport failure is terminal because
/// retrying alternate request shapes only repeats the same timed-out network
/// operation; per-category paging belongs to the separate blank-response
/// fallback path.
class StalkerBulkCatalogueLoader {
  const StalkerBulkCatalogueLoader({
    this.helpers = const StalkerCacheReloaderHelpersContract(),
    this.emptyGenreFallback = const StalkerLiveCategoryFallback(),
  });

  final StalkerCacheReloaderHelpersContract helpers;
  final StalkerLiveCategoryFallback emptyGenreFallback;

  Future<StalkerBulkCatalogueOutcome> reload({
    required StalkerGenresFetcher fetchGenres,
    required StalkerBulkChannelsFetcher fetchAllChannels,
    required StalkerCacheSnapshot existing,
    void Function(String message)? onLog,
  }) async {
    final logs = <String>[];
    void log(String message) {
      logs.add(message);
      onLog?.call(message);
    }

    final genres = await fetchGenres();
    final response = await fetchAllChannels();
    if (!response.succeeded) {
      log(
        'Stalker get_all_channels request failed: ${response.transportError}',
      );
      throw StateError('Stalker get_all_channels request failed');
    }

    final parsed = helpers.parseCatalogueJson(response.body ?? '');
    final channels = parsed.channels ?? const <StalkerCacheHelperChannel>[];
    var categories = <StalkerCacheHelperCategory>[];
    Map<String, List<StalkerCacheHelperChannel>> grouped = {};

    if (genres.isEmpty) {
      final fallback = emptyGenreFallback.loadFromEmptyGenres(
        fetchAllChannels: () => channels,
      );
      for (final message in fallback.logs.skip(1)) {
        log(message);
      }
      categories = List.of(fallback.categories);
      grouped = fallback.channelsByCategoryId;
    } else {
      categories = [
        for (final genre in genres)
          if (_stringValue(genre['id']).isNotEmpty &&
              _stringValue(genre['title']).isNotEmpty)
            StalkerCacheHelperCategory(
              categoryId: _stringValue(genre['id']),
              title: _stringValue(genre['title']),
            ),
      ];
      final channelGrouping = helpers.groupChannelsByCategory(
        channels,
        categories,
      );
      final categoriesWithUncategorized = helpers
          .categoriesWithUncategorizedIfNeeded(
            categories,
            channelGrouping.orphanedChannels,
          );
      categories = categoriesWithUncategorized;
      grouped = {
        for (final entry in channelGrouping.matchedChannelsByCategoryId.entries)
          entry.key: List.of(entry.value),
      };
      if (channelGrouping.orphanedChannels.isNotEmpty) {
        final uncategorized = categories.where(helpers.isUncategorizedCategory);
        if (uncategorized.isNotEmpty) {
          grouped
              .putIfAbsent(uncategorized.first.categoryId, () => [])
              .addAll(channelGrouping.orphanedChannels);
        }
      }
    }

    if (channels.isEmpty || categories.isEmpty) {
      if (genres.isNotEmpty) {
        log('No categories found. Keeping existing cache.');
      }
      return StalkerBulkCatalogueOutcome(
        categories: List.unmodifiable([
          for (final title in existing.categoryTitles)
            StalkerCacheHelperCategory(categoryId: title, title: title),
        ]),
        channels: List.unmodifiable(
          existing.channels.map(
            (channel) => StalkerCacheHelperChannel(
              id: channel.id,
              categoryId: channel.categoryId,
              extraJson: '{}',
            ),
          ),
        ),
        logs: List.unmodifiable(logs),
        cacheReplaced: false,
      );
    }

    log('Found Categories ${categories.length}');
    log('Channels saved Successfully (${channels.length})');
    return StalkerBulkCatalogueOutcome(
      categories: List.unmodifiable(categories),
      channels: List.unmodifiable([
        for (final category in categories) ...?grouped[category.categoryId],
      ]),
      logs: List.unmodifiable(logs),
      cacheReplaced: true,
    );
  }
}

String _stringValue(Object? value) => value?.toString().trim() ?? '';
