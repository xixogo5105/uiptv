import 'dart:io';

import 'm3u_cache_category_filter.dart';

typedef M3uReloadEntry = ({String title, String groupTitle});
typedef M3uOpenStream = Future<String> Function(
  String url,
  Map<String, String> headers,
  String method,
);
typedef M3uEntryParser = List<M3uReloadEntry> Function(String body);

/// Contracts for the source and hidden-category edges of an M3U cache reload.
class M3uCacheReloadHelpers {
  const M3uCacheReloadHelpers._();

  static Future<void> forEachM3uEntry({
    required String playlistUrl,
    required M3uOpenStream openStream,
    required M3uEntryParser parse,
    required void Function(M3uReloadEntry entry) onEntry,
  }) async {
    final body = await openStream(playlistUrl, const {
      'User-Agent': 'UIPTV',
    }, 'GET');
    for (final entry in parse(body)) {
      onEntry(entry);
    }
  }

  static Set<String> hiddenM3uCategoryKeys(
    List<M3uCacheCategory> categories,
    List<M3uCacheCategory> visible,
  ) {
    final visibleKeys = categoryTitleKeys(visible);
    return {
      for (final category in categories)
        if (_categoryKey(category.title).isNotEmpty &&
            !visibleKeys.contains(_categoryKey(category.title)))
          _categoryKey(category.title),
    };
  }

  static void removeHiddenM3uCategoryChannels(
    Map<String, List<M3uCacheChannel>> buckets,
    List<M3uCacheCategory> categories,
    List<M3uCacheCategory> visible,
  ) {
    if (buckets.isEmpty) return;
    final hiddenKeys = hiddenM3uCategoryKeys(categories, visible);
    if (hiddenKeys.isEmpty) return;

    final hiddenChannelKeys = <String>{};
    for (final category in buckets.keys.toList()) {
      if (hiddenKeys.contains(_categoryKey(category))) {
        collectChannelKeys(buckets.remove(category), hiddenChannelKeys);
      }
    }
    if (hiddenChannelKeys.isEmpty) return;

    for (final entry in buckets.entries.toList()) {
      final retained = entry.value
          .where((channel) => !hiddenChannelKeys.contains(_channelKey(channel)))
          .toList();
      buckets[entry.key] = retained;
    }
  }

  static void applyM3uChannelCensoring(
    Map<String, List<M3uCacheChannel>>? buckets, {
    List<M3uCacheChannel> Function(List<M3uCacheChannel>)? filterChannels,
  }) {
    if (buckets == null || buckets.isEmpty || filterChannels == null) return;
    for (final category in buckets.keys.toList()) {
      buckets[category] = filterChannels(buckets[category] ?? const []);
    }
  }

  static int totalChannels(Map<String, List<M3uCacheChannel>>? buckets) =>
      buckets?.values.fold<int>(0, (sum, channels) => sum + channels.length) ??
      0;

  static void releaseList(List<Object?>? values) {
    if (values == null || values.isEmpty) return;
    try {
      values.clear();
    } on UnsupportedError {
      // Immutable fixture and caller-owned lists cannot be released in place.
    }
  }

  static Set<String> categoryTitleKeys(List<M3uCacheCategory>? categories) => {
    for (final category in categories ?? const <M3uCacheCategory>[])
      if (_categoryKey(category.title).isNotEmpty) _categoryKey(category.title),
  };

  static void collectChannelKeys(
    List<M3uCacheChannel?>? channels,
    Set<String> keys,
  ) {
    if (channels == null) return;
    for (final channel in channels) {
      if (channel != null) keys.add(_channelKey(channel));
    }
  }

  static void releaseChannelMap(Map<String, List<M3uCacheChannel>>? buckets) {
    if (buckets == null || buckets.isEmpty) return;
    for (final channels in buckets.values) {
      releaseList(channels.cast<Object?>());
    }
    try {
      buckets.clear();
    } on UnsupportedError {
      // The temporary map is caller-owned and cannot be cleared.
    }
  }

  static bool canReadFreshCategoriesFromSource({
    required String? accountType,
    required String? playlistPath,
  }) {
    final source = playlistPath?.trim() ?? '';
    if (accountType == null || source.isEmpty) return false;
    if (accountType != 'M3U8_LOCAL') return true;
    try {
      if (FileSystemEntity.typeSync(source, followLinks: true) !=
          FileSystemEntityType.file) {
        return false;
      }
      final handle = File(source).openSync(mode: FileMode.read);
      handle.closeSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static String _categoryKey(String title) => title.trim().toLowerCase();

  static String _channelKey(M3uCacheChannel channel) {
    final id = channel.channelId.trim().toLowerCase();
    if (id.isNotEmpty) return 'id:$id';
    final name = channel.name.trim().toLowerCase();
    if (name.isNotEmpty) return 'name:$name';
    final command = channel.command.trim().toLowerCase();
    if (command.isNotEmpty) return 'cmd:$command';
    return 'fallback:${identityHashCode(channel)}';
  }
}
