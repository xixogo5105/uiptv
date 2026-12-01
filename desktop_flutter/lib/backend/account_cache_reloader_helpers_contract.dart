import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'm3u_playlist_parser.dart';

class CacheReloaderCategory {
  const CacheReloaderCategory({required this.providerId, required this.title, this.alias = ''});
  final String providerId;
  final String title;
  final String alias;
}

class CacheReloaderChannel {
  const CacheReloaderChannel({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.command,
    this.number = '',
    this.metadata = const {},
  });
  final String id;
  final String name;
  final String categoryId;
  final String command;
  final String number;
  final Map<String, Object?> metadata;
}

class CacheReloaderPlaylistResult {
  const CacheReloaderPlaylistResult({
    required this.categories,
    required this.entries,
    required this.channelsByCategory,
  });
  final List<String> categories;
  final List<String> entries;
  final Map<String, List<CacheReloaderChannel>> channelsByCategory;
}

class CacheReloaderPlaylistEntry {
  const CacheReloaderPlaylistEntry({
    required this.id,
    required this.groupTitle,
    required this.name,
    required this.command,
    this.metadata = const {},
  });
  final String id;
  final String groupTitle;
  final String name;
  final String command;
  final Map<String, Object?> metadata;
}

class CacheReloaderNormalization {
  const CacheReloaderNormalization({required this.categories, required this.canonicalIds});
  final List<CacheReloaderCategory> categories;
  final Map<String, String> canonicalIds;
}

class CacheReloaderChannelMerge {
  const CacheReloaderChannelMerge({required this.channels});
  final List<CacheReloaderChannel> channels;
}

class AbstractAccountCacheReloaderContract {
  const AbstractAccountCacheReloaderContract();

  CacheReloaderNormalization normalize(List<CacheReloaderCategory?> categories) {
    final categoriesByKey = <String, CacheReloaderCategory>{};
    final canonicalIds = <String, String>{};
    var anonymous = 0;
    for (final category in categories) {
      if (category == null) continue;
      final titleKey = categoryKey(category.title);
      final idKey = categoryKey(category.providerId);
      final key = titleKey.isNotEmpty
          ? 'title:$titleKey'
          : idKey.isNotEmpty
          ? 'id:$idKey'
          : 'anonymous:${anonymous++}';
      final canonical = categoriesByKey.putIfAbsent(key, () => category);
      if (category.providerId.trim().isNotEmpty &&
          canonical.providerId.trim().isNotEmpty) {
        canonicalIds[category.providerId] = canonical.providerId;
      }
    }
    return CacheReloaderNormalization(
      categories: List.unmodifiable(categoriesByKey.values),
      canonicalIds: Map.unmodifiable(canonicalIds),
    );
  }

  String lookupCategory(String id, Map<String, String> canonicalIds) =>
      id.trim().isEmpty ? id : canonicalIds[id] ?? id;

  String categoryKey(String? value) => value?.trim().toLowerCase() ?? '';

  CacheReloaderChannelMerge mergeChannels(List<CacheReloaderChannel?> channels) =>
      CacheReloaderChannelMerge(
        channels: List.unmodifiable(_dedupeChannels(channels)),
      );

  Set<String> categoryIds(List<CacheReloaderCategory> categories) =>
      {
        for (final category in categories)
          if (category.providerId.trim().isNotEmpty) category.providerId,
      };

  List<CacheReloaderChannel> retainVisibleChannels(
    List<CacheReloaderChannel> channels,
    Set<String> knownCategoryIds,
    Set<String> visibleCategoryIds,
  ) {
    if (channels.isEmpty ||
        knownCategoryIds.isEmpty ||
        visibleCategoryIds.isEmpty ||
        _setsEqual(knownCategoryIds, visibleCategoryIds)) {
      return channels;
    }
    return List.unmodifiable(
      channels.where((channel) {
        final id = channel.categoryId.trim();
        return id.isEmpty ||
            !knownCategoryIds.contains(id) ||
            visibleCategoryIds.contains(id);
      }),
    );
  }

  int uniqueChannelCount(Map<String, List<CacheReloaderChannel?>>? groups) =>
      _dedupeChannels([
        for (final group in groups?.values ?? const <List<CacheReloaderChannel?>>[])
          ...group,
      ]).length;

  int censoredItemCount(int raw, int filtered, bool enabled) =>
      enabled ? (raw - filtered).clamp(0, raw) : 0;

  bool wasEverythingRemovedByCensoring(int raw, int filtered, bool enabled) =>
      enabled && raw > 0 && filtered == 0;

  Map<String, String> categoryParameters(String action) =>
      {
        'type': action,
        'action': action.toLowerCase() == 'itv' ? 'get_genres' : 'get_categories',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      };

  Map<String, String> allChannelParameters(int? page, int? perPage) =>
      {
        'type': 'itv',
        'action': 'get_all_channels',
        if (page != null) 'p': '$page',
        if (perPage != null) 'per_page': '$perPage',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      };

  CacheReloaderPlaylistResult parseLocalM3u(String playlist) =>
      _parsePlaylist(playlist);

  CacheReloaderChannel convertPlaylistEntry(CacheReloaderPlaylistEntry entry) =>
      CacheReloaderChannel(
        id: entry.id.trim().isEmpty
            ? _nameUuid(utf8.encode('${entry.name}${entry.command}'))
            : entry.id,
        name: entry.name,
        categoryId: '',
        command: entry.command,
        number: entry.metadata['tvg-chno']?.toString() ?? '',
        metadata: Map.unmodifiable(entry.metadata),
      );

  bool categoryCensoring({required bool? parentalLock, required bool paused}) =>
      !paused && parentalLock != false;

  bool channelCensoring({required bool? parentalLock, required bool paused}) =>
      !paused && parentalLock != false;

  List<CacheReloaderChannel> _dedupeChannels(
    Iterable<CacheReloaderChannel?> channels,
  ) {
    final unique = <String, CacheReloaderChannel>{};
    var anonymous = 0;
    for (final channel in channels) {
      if (channel == null) continue;
      final id = categoryKey(channel.id);
      final name = categoryKey(channel.name);
      final command = categoryKey(channel.command);
      final key = id.isNotEmpty
          ? 'id:$id'
          : name.isNotEmpty
          ? 'name:$name'
          : command.isNotEmpty
          ? 'cmd:$command'
          : 'anonymous:${anonymous++}';
      unique.putIfAbsent(key, () => channel);
    }
    return unique.values.toList();
  }

  bool _setsEqual(Set<String> first, Set<String> second) =>
      first.length == second.length && first.containsAll(second);

  CacheReloaderPlaylistResult _parsePlaylist(String playlist) {
    const parser = M3uPlaylistParser();
    final sourceEntries = parser.parseContent(playlist);
    final sourceCategories = parser.parseCategoryContent(playlist);
    final entries = sourceEntries
        .map((entry) => entry.title ?? '')
        .toList(growable: false);
    final categories = sourceCategories
        .map((entry) => entry.groupTitle)
        .toList(growable: false);
    final categorySet = categories.toSet();
    final channelsByCategory = <String, List<CacheReloaderChannel>>{};
    final hasOtherCategories = categorySet.length >= 2;

    for (final category in categories) {
      final matching = <CacheReloaderChannel>[];
      for (final entry in sourceEntries) {
        final group = entry.groupTitle.trim();
        final matches = category.toLowerCase() == 'all' ||
            (category.toLowerCase() == 'uncategorized'
                ? hasOtherCategories &&
                    (group.isEmpty || group.toLowerCase() == 'uncategorized')
                : group.toLowerCase() == category.toLowerCase() ||
                    (entry.id?.toLowerCase() == category.toLowerCase()));
        if (!matches) continue;
        final converted = _convertParsedEntry(entry);
        if (!matching.any((saved) =>
            saved.id == converted.id &&
            saved.name == converted.name &&
            saved.command == converted.command)) {
          matching.add(converted);
        }
      }
      channelsByCategory[category] = matching;
    }
    return CacheReloaderPlaylistResult(
      categories: List.unmodifiable(categories),
      entries: List.unmodifiable(entries),
      channelsByCategory: {
        for (final entry in channelsByCategory.entries)
          entry.key: List.unmodifiable(entry.value),
      },
    );
  }

  CacheReloaderChannel _convertParsedEntry(M3uPlaylistEntry entry) {
    final metadata = entry.metadata ?? const <String, Object?>{};
    return CacheReloaderChannel(
      id: (entry.id == null || entry.id!.trim().isEmpty)
          ? _nameUuid(utf8.encode('${entry.title ?? ''}${entry.sourceUrl ?? ''}'))
          : entry.id!,
      name: entry.title ?? '',
      categoryId: '',
      command: entry.sourceUrl ?? '',
      number: metadata['tvg-chno']?.toString() ?? '',
      metadata: Map.unmodifiable(metadata),
    );
  }

  String _nameUuid(List<int> bytes) {
    final digest = md5.convert(bytes).bytes.toList();
    digest[6] = (digest[6] & 0x0f) | 0x30;
    digest[8] = (digest[8] & 0x3f) | 0x80;
    final hex = digest.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

