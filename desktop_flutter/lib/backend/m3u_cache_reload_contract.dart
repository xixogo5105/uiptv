class M3uReloadEntry {
  const M3uReloadEntry({required this.name, required this.groupTitle, required this.command});

  final String name;
  final String groupTitle;
  final String command;
}

class M3uCacheReloadResult {
  const M3uCacheReloadResult({
    required this.categoryTitles,
    required this.channelNamesByCategory,
    required this.channelCountForAccount,
    required this.usedMaterializedFallback,
  });

  final Set<String> categoryTitles;
  final Map<String, List<String>> channelNamesByCategory;
  final int channelCountForAccount;
  final bool usedMaterializedFallback;
}

class M3uCacheReloadContract {
  const M3uCacheReloadContract();

  M3uCacheReloadResult reloadPlaylist(String playlistText) {
    final allChannels = <String>[];
    final namesByCategory = <String, List<String>>{'All': allChannels};
    final categories = <String>{'All'};
    var uncategorized = false;
    var channelCount = 0;
    String? pendingExtinf;

    for (final rawLine in playlistText.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        pendingExtinf = line;
        continue;
      }
      if (line.startsWith('#') || pendingExtinf == null) continue;

      final comma = pendingExtinf.indexOf(',');
      final title = comma < 0
          ? ''
          : pendingExtinf.substring(comma + 1).trim();
      final groupMatch = RegExp(
        r'''group-title\s*=\s*"([^"]*)"''',
        caseSensitive: false,
      ).firstMatch(pendingExtinf);
      final rawGroups = groupMatch?.group(1)?.split(';')
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .toSet()
              .toList(growable: false) ??
          const <String>[];
      final hasExplicitAll = rawGroups.any(
        (value) => value.toLowerCase() == 'all',
      );
      final groups = rawGroups
          .where((value) => value.toLowerCase() != 'all')
          .toList(growable: false);

      allChannels.add(title);
      if (groups.isEmpty) {
        if (hasExplicitAll) {
          channelCount++;
        } else {
          uncategorized = true;
          namesByCategory.putIfAbsent('Uncategorized', () => []).add(title);
          channelCount += 2;
        }
      } else {
        for (final group in groups) {
          categories.add(group);
          namesByCategory.putIfAbsent(group, () => []).add(title);
          channelCount++;
        }
        channelCount++;
      }
      pendingExtinf = null;
    }

    if (uncategorized) categories.add('Uncategorized');
    return M3uCacheReloadResult(
      categoryTitles: Set.unmodifiable(categories),
      channelNamesByCategory: {
        for (final entry in namesByCategory.entries)
          entry.key: List.unmodifiable(entry.value),
      },
      channelCountForAccount: channelCount,
      usedMaterializedFallback: false,
    );
  }
}
