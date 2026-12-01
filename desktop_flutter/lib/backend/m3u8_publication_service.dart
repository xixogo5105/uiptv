import 'dart:convert';
import 'dart:collection';


enum PublishedCategoryMode {
  original('original'),
  sourceDashCategory('source-dash-category'),
  categoryWithSource('category-with-source'),
  multiGroup('multi-group');

  const PublishedCategoryMode(this.value);
  final String value;

  static PublishedCategoryMode fromPersistedValue(String? raw) {
    for (final mode in values) {
      if (mode.value == raw?.trim().toLowerCase()) return mode;
    }
    return sourceDashCategory;
  }
}

class PublishedM3u8Source {
  const PublishedM3u8Source({
    required this.accountId,
    required this.name,
    required this.content,
    this.proxyEnabled = false,
  });

  final String accountId;
  final String name;
  final String content;
  final bool proxyEnabled;
}

class M3u8PublicationSelectionState {
  M3u8PublicationSelectionState({
    Set<String>? accountIds,
    Map<(String, String), bool>? categorySelections,
    Map<(String, String, String), bool>? channelSelections,
  }) : accountIds = LinkedHashSet.of(accountIds ?? const {}),
       categorySelections = LinkedHashMap.of(categorySelections ?? const {}),
       channelSelections = LinkedHashMap.of(channelSelections ?? const {});

  final LinkedHashSet<String> accountIds;
  final LinkedHashMap<(String, String), bool> categorySelections;
  final LinkedHashMap<(String, String, String), bool> channelSelections;

  Set<String> get effectiveAccountIds => {
    ...accountIds,
    for (final key in categorySelections.keys) key.$1,
    for (final key in channelSelections.keys) key.$1,
  };

  void removeAccount(String accountId) {
    accountIds.remove(accountId);
    categorySelections.removeWhere((key, _) => key.$1 == accountId);
    channelSelections.removeWhere((key, _) => key.$1 == accountId);
  }

  void clear() {
    accountIds.clear();
    categorySelections.clear();
    channelSelections.clear();
  }

  List<String> normalizedAccountIds(Iterable<String?>? raw) => [
    ...LinkedHashSet<String>.from(
      (raw ?? const <String?>[])
          .map((id) => id?.trim() ?? '')
          .where((id) => id.isNotEmpty),
    ),
  ];
}

class M3u8PublishedChannelEntry {
  const M3u8PublishedChannelEntry({
    required this.categoryName,
    required this.channelId,
    required this.title,
    required this.lines,
    required this.splitFromMultiCategory,
  });

  final String categoryName;
  final String channelId;
  final String title;
  final List<String> lines;
  final bool splitFromMultiCategory;
}

class M3u8PublicationService {
  const M3u8PublicationService();

  static const bookmarksAccountId = '__bookmarks__';
  static const bookmarksAccountName = 'Bookmarks';
  static const defaultHost = '127.0.0.1:8888';

  String getPublishedM3u8({
    required List<PublishedM3u8Source> sources,
    required M3u8PublicationSelectionState selections,
    String requestHost = '',
    bool globallyProxyUrls = false,
    PublishedCategoryMode categoryMode = PublishedCategoryMode.sourceDashCategory,
    String bookmarksPlaylist = '',
  }) {
    final accountIds = selections.effectiveAccountIds;
    if (accountIds.isEmpty) return '';
    final host = requestHost.trim().isEmpty ? defaultHost : requestHost.trim();
    final result = StringBuffer('#EXTM3U\n');
    if (accountIds.contains(bookmarksAccountId) && bookmarksPlaylist.isNotEmpty) {
      final bookmarkLines = _lines(bookmarksPlaylist);
      final singleBookmarkCategory = hasSingleEffectiveCategory(bookmarkLines);
      for (final line in bookmarkLines) {
        if (!line.trim().startsWith('#EXTM3U')) {
          result.writeln(
            rewritePublishedLine(
              line,
              bookmarksAccountName,
              '',
              categoryMode,
              singleBookmarkCategory,
              false,
            ),
          );
        }
      }
    }
    for (final source in sources) {
      if (!accountIds.contains(source.accountId)) continue;
      final entries = parsePlaylistEntries(source.content)
          .where((entry) => _isSelected(source.accountId, entry, selections))
          .toList();
      final singleCategory = hasSingleEffectiveCategory(
        entries.expand((entry) => entry.lines).toList(),
      );
      for (final entry in entries) {
        final proxy = globallyProxyUrls ||
            source.proxyEnabled ||
            containsAdaptiveManifest(entry.lines);
        final lines = proxy
            ? rewriteMediaUrlsWithLocalProxy(entry.lines, host)
            : entry.lines;
        for (final line in lines) {
          result.writeln(
            rewritePublishedLine(
              line,
              source.name,
              entry.categoryName,
              categoryMode,
              singleCategory,
              entry.splitFromMultiCategory,
            ),
          );
        }
      }
    }
    return result.toString();
  }

  List<String> getAvailableAccountIds(Iterable<PublishedM3u8Source> sources) => [
    bookmarksAccountId,
    ...sources.map((source) => source.accountId),
  ];

  List<(String, String)> getAvailableAccounts(
    Iterable<PublishedM3u8Source> sources,
  ) => [
    (bookmarksAccountId, bookmarksAccountName),
    ...sources.map((source) => (source.accountId, source.name)),
  ];

  List<M3u8PublishedChannelEntry> parsePlaylistEntries(String content) {
    final lines = _lines(content);
    final entries = <M3u8PublishedChannelEntry>[];
    var index = 0;
    while (index < lines.length) {
      final line = lines[index];
      if (!line.startsWith('#EXTINF')) {
        index++;
        continue;
      }
      final infoLine = line;
      final title = parseEntryTitle(infoLine);
      final tvgId = parseQuotedAttribute(infoLine, 'tvg-id') ?? '';
      final categoryNames = parseEffectiveCategoryNames(
        parseQuotedAttribute(infoLine, 'group-title'),
      );
      final block = <String>[infoLine];
      String mediaUrl = '';
      index++;
      while (index < lines.length && !lines[index].startsWith('#EXTINF')) {
        final candidate = lines[index];
        block.add(candidate);
        if (isPlaylistMediaLine(candidate)) {
          mediaUrl = candidate.trim();
          index++;
          break;
        }
        index++;
      }
      if (mediaUrl.isEmpty) continue;
      final channelId = tvgId.isNotEmpty
          ? tvgId
          : _fallbackChannelId(title, mediaUrl);
      for (final category in categoryNames) {
        entries.add(M3u8PublishedChannelEntry(
          categoryName: category,
          channelId: channelId,
          title: title,
          lines: List.unmodifiable(block),
          splitFromMultiCategory: categoryNames.length > 1,
        ));
      }
    }
    return List.unmodifiable(entries);
  }

  Map<String, List<String>> playlistCategoriesByName(String content) {
    final result = <String, List<String>>{};
    for (final entry in parsePlaylistEntries(content)) {
      final existing = result.keys.firstWhere(
        (name) => name.toLowerCase() == entry.categoryName.toLowerCase(),
        orElse: () => '',
      );
      final key = existing.isEmpty ? entry.categoryName : existing;
      result.putIfAbsent(key, () => []).add(entry.title);
    }
    return result;
  }

  List<String> rewriteMediaUrlsWithLocalProxy(List<String> lines, String host) => [
    for (final line in lines) rewriteMediaLine(line, host)!,
  ];

  String? rewriteMediaLine(String? line, String host) {
    if (!isAbsoluteMediaUrl(line) || line!.contains('/proxy-stream?src=')) {
      return line;
    }
    return 'http://$host/proxy-stream?src=${Uri.encodeQueryComponent(line.trim())}';
  }

  bool isAbsoluteMediaUrl(String? line) =>
      line != null &&
      RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://.*').hasMatch(line.trim()) &&
      isPlaylistMediaLine(line);

  bool isPlaylistMediaLine(String? line) {
    final value = line?.trim() ?? '';
    if (value.isEmpty || value.startsWith('#')) return false;
    return true;
  }

  bool containsAdaptiveManifest(List<String>? lines) =>
      lines?.any((line) {
        final value = line.trim().toLowerCase();
        return value.startsWith('#kodiprop:inputstream.adaptive') ||
            (isPlaylistMediaLine(value) && isM3u8Manifest(value));
      }) ??
      false;

  bool isM3u8Manifest(String value) {
    final query = value.indexOf('?');
    final fragment = value.indexOf('#');
    final end = firstMarker(query, fragment);
    return value.substring(0, end < 0 ? value.length : end).endsWith('.m3u8');
  }

  int firstMarker(int query, int fragment) {
    if (query < 0) return fragment;
    if (fragment < 0) return query;
    return query < fragment ? query : fragment;
  }

  List<String> splitGroupTitles(String? value) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in (value ?? '').split(';')) {
      final name = raw.trim();
      if (name.isEmpty) continue;
      if (seen.add(name.toLowerCase())) result.add(name);
    }
    return result;
  }

  List<String> parseEffectiveCategoryNames(String? value) {
    final groups = splitGroupTitles(value);
    return groups.isEmpty ? const ['Uncategorized'] : groups;
  }

  bool hasSingleEffectiveCategory(List<String> lines) {
    final categories = <String>{};
    for (final line in lines) {
      if (!line.startsWith('#EXTINF')) continue;
      final names = parseEffectiveCategoryNames(
        parseQuotedAttribute(line, 'group-title'),
      );
      categories.addAll(names.map((name) => name.toLowerCase()));
      if (categories.length > 1) return false;
    }
    return true;
  }

  String? parseQuotedAttribute(String? line, String key) {
    if (line == null) return null;
    final match = RegExp('(?:^|\\s)${RegExp.escape(key)}="([^"]*)"')
        .firstMatch(line);
    return match?.group(1);
  }

  String replaceOrAppendQuotedAttribute(String line, String key, String value) {
    final escaped = escapeAttributeValue(value);
    final marker = '$key="';
    final markerIndex = line.indexOf(marker);
    if (markerIndex >= 0) {
      final start = markerIndex + marker.length;
      final end = line.indexOf('"', start);
      if (end >= 0) return '${line.substring(0, start)}$escaped${line.substring(end)}';
    }
    final comma = line.lastIndexOf(',');
    if (comma < 0) return '$line $key="$escaped"';
    return '${line.substring(0, comma)} $key="$escaped"${line.substring(comma)}';
  }

  String escapeAttributeValue(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('"', "'")
      .replaceAll('\r', ' ')
      .replaceAll('\n', ' ');

  String rewritePublishedLine(
    String line,
    String sourceName,
    String categoryName,
    PublishedCategoryMode mode,
    bool singleCategorySource,
    bool splitFromMultiCategory,
  ) {
    if (!line.startsWith('#EXTINF')) return line;
    if (mode == PublishedCategoryMode.original) {
      return splitFromMultiCategory
          ? replaceOrAppendQuotedAttribute(line, 'group-title', categoryName)
          : line;
    }
    if (singleCategorySource) {
      return replaceOrAppendQuotedAttribute(line, 'group-title', sourceName);
    }
    final category = parseQuotedAttribute(line, 'group-title')?.trim();
    final normalized = category == null || category.isEmpty
        ? categoryName.trim().isEmpty
              ? 'Uncategorized'
              : categoryName.trim()
        : category;
    final formatted = switch (mode) {
      PublishedCategoryMode.original => normalized,
      PublishedCategoryMode.sourceDashCategory => '$sourceName - $normalized',
      PublishedCategoryMode.categoryWithSource => '$normalized [$sourceName]',
      PublishedCategoryMode.multiGroup => '$sourceName;$normalized',
    };
    return replaceOrAppendQuotedAttribute(line, 'group-title', formatted);
  }

  String? emptyCategoryFallback(String? category, String? fallback) {
    final normalized = category?.trim() ?? '';
    if (normalized.isNotEmpty) return normalized;
    final fallbackValue = fallback?.trim() ?? '';
    return fallbackValue.isEmpty ? 'Uncategorized' : fallbackValue;
  }

  String parseEntryTitle(String? line) {
    if (line == null) return '';
    final comma = line.lastIndexOf(',');
    if (comma < 0 || comma >= line.length - 1) return '';
    return line.substring(comma + 1).trim();
  }

  bool _isSelected(
    String accountId,
    M3u8PublishedChannelEntry entry,
    M3u8PublicationSelectionState selections,
  ) {
    final channel = selections.channelSelections[
      (accountId, entry.categoryName, entry.channelId)
    ];
    if (channel != null) return channel;
    final category = selections.categorySelections[
      (accountId, entry.categoryName)
    ];
    if (category != null) return category;
    return selections.accountIds.contains(accountId);
  }

  List<String> _lines(String content) => content.split(RegExp(r'\r?\n'));

  String _fallbackChannelId(String title, String sourceUrl) =>
      base64Url.encode(utf8.encode('$title\n$sourceUrl')).replaceAll('=', '');
}
