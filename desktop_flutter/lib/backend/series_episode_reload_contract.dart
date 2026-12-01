class ReloadEpisode {
  const ReloadEpisode({
    required this.id,
    required this.title,
    required this.command,
    this.season,
    this.episodeNumber,
  });

  final String id;
  final String title;
  final String command;
  final String? season;
  final String? episodeNumber;
}

class SeriesEpisodeReloadResult {
  const SeriesEpisodeReloadResult({
    required this.episodes,
    required this.savedEpisodes,
    required this.providerCalls,
  });

  final List<ReloadEpisode> episodes;
  final List<ReloadEpisode> savedEpisodes;
  final int providerCalls;
}

class SeriesEpisodeReloaderContract {
  const SeriesEpisodeReloaderContract();

  Future<SeriesEpisodeReloadResult> reloadFromPortal({
    required String provider,
    required String categoryId,
    required String seriesId,
    required Map<String, List<ReloadEpisode>> cachedEpisodesByCategory,
    required Future<List<ReloadEpisode>> Function() fetchEpisodes,
  }) async {
    if (seriesId.trim().isEmpty) {
      return const SeriesEpisodeReloadResult(
        episodes: [],
        savedEpisodes: [],
        providerCalls: 0,
      );
    }

    List<ReloadEpisode> fresh = const [];
    var providerCalls = 0;
    try {
      providerCalls++;
      fresh = await fetchEpisodes();
    } catch (_) {
      // Portal refresh failures fall through to a saved episode cache.
    }

    if (fresh.isNotEmpty) {
      final saved = List<ReloadEpisode>.unmodifiable(fresh);
      return SeriesEpisodeReloadResult(
        episodes: saved,
        savedEpisodes: saved,
        providerCalls: providerCalls,
      );
    }

    List<ReloadEpisode> fallback =
        cachedEpisodesByCategory[categoryId] ?? const [];
    if (fallback.isEmpty && provider.toLowerCase() == 'xtreme') {
      for (final episodes in cachedEpisodesByCategory.values) {
        if (episodes.isNotEmpty) {
          fallback = episodes;
          break;
        }
      }
    }
    fallback = fallback.map(_restoreEpisodeNumbers).toList();
    return SeriesEpisodeReloadResult(
      episodes: List<ReloadEpisode>.unmodifiable(fallback),
      savedEpisodes: const [],
      providerCalls: providerCalls,
    );
  }

  ReloadEpisode _restoreEpisodeNumbers(ReloadEpisode episode) {
    final title = episode.title;
    return ReloadEpisode(
      id: episode.id,
      title: title,
      command: episode.command,
      season: _nonBlank(episode.season) ??
          _firstNumber(title, const [r'\bseason\s*(\d+)\b', r'\bS(\d{1,2})(?=\b|E\d+)', r'\b(\d{1,2})x\d{1,3}\b']) ??
          '1',
      episodeNumber: _nonBlank(episode.episodeNumber) ??
          _firstNumber(title, const [r'\bepisode\s*(\d+)\b', r'\bE(\d{1,3})\b', r'\b\d{1,2}x(\d{1,3})\b']),
    );
  }

  String? _nonBlank(String? value) =>
      value == null || value.trim().isEmpty ? null : value;

  String? _firstNumber(String value, List<String> patterns) {
    for (final pattern in patterns) {
      final match = RegExp(pattern, caseSensitive: false).firstMatch(value);
      final number = match?.group(1);
      if (number != null && number.isNotEmpty) return number;
    }
    return null;
  }
}
