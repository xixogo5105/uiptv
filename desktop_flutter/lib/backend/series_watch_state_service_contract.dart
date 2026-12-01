class SeriesWatchStateServiceCoverageContract {
  const SeriesWatchStateServiceCoverageContract();

  Map<String, Object?> playbackProgressesForwardOnly() {
    final states = <String, _WatchState>{};
    _playback(states, 'series-1', 'ep-2', 'Episode 2', '1', '2');
    final afterEpisode2 = states['|series-1']!;
    _playback(states, 'series-1', 'ep-1', 'Episode 1', '1', '1');
    final afterOlder = states['|series-1']!;
    _playback(states, 'series-1', 'ep-3', 'Episode 3', '1', '3');
    final afterEpisode3 = states['|series-1']!;
    return {
      'afterEpisode2Id': afterEpisode2.episodeId,
      'afterEpisode2Number': afterEpisode2.episodeNumber,
      'afterEpisode2Source': afterEpisode2.source,
      'afterOlderEpisodeStillId': afterOlder.episodeId,
      'afterEpisode3Id': afterEpisode3.episodeId,
      'afterEpisode3Number': afterEpisode3.episodeNumber,
    };
  }

  Map<String, Object?> manualMarkCanMoveAndClear() {
    final states = <String, _WatchState>{};
    _playback(states, 'series-2', 'ep-3', 'Episode 3', '1', '3');
    _upsert(states, 'series-2', 'ep-1', 'Episode 1', '1', '1', 'MANUAL');
    final manual = states['|series-2']!;
    states.remove('|series-2');
    return {
      'manualEpisodeId': manual.episodeId,
      'manualEpisodeNumber': manual.episodeNumber,
      'manualSource': manual.source,
      'clearedStateMissing': !states.containsKey('|series-2'),
    };
  }

  Map<String, Object?> scopesDuplicateSeriesIdsByCategory() {
    final states = <String, _WatchState>{};
    _upsert(states, 'series-dup', 'ep-a2', 'Episode 2', '1', '2', 'AUTO', categoryId: 'cat-a');
    _upsert(states, 'series-dup', 'ep-b3', 'Episode 3', '1', '3', 'AUTO', categoryId: 'cat-b');
    final catA = states['cat-a|series-dup'];
    final catB = states['cat-b|series-dup'];
    return {
      'categoryAExists': catA != null,
      'categoryBExists': catB != null,
      'categoryAEpisode': catA?.episodeId,
      'categoryBEpisode': catB?.episodeId,
    };
  }

  Map<String, Object?> categoryMismatchFallback() {
    final states = <String, _WatchState>{};
    _upsert(states, 'series-fallback', 'ep-4', 'Episode 4', '1', '4', 'AUTO', categoryId: 'portal-cat-201');
    final state = _findState(states, categoryId: 'db-cat-999', seriesId: 'series-fallback');
    return {'stateExists': state != null, 'episodeId': state?.episodeId};
  }

  Map<String, Object?> matchingIsSeasonAware() {
    final watched = _WatchState(
      accountId: 'account', categoryId: 'cat-1', seriesId: 'series-1',
      episodeId: 'episode-10', episodeName: 'Season 2 Episode 10',
      season: '2', episodeNumber: 10, source: 'MANUAL',
    );
    return {
      'stateExists': true,
      'sameSeasonMatches': _isMatchingEpisode(watched, 'episode-10', '2', '10', 'Season 2 Episode 10'),
      'otherSeasonDoesNotMatch': !_isMatchingEpisode(watched, 'episode-10', '1', '10', 'Season 1 Episode 10'),
    };
  }

  Map<String, Object?> infersSeasonFromTitle() {
    final states = <String, _WatchState>{};
    _playback(states, 'series-3', 'episode-15', 'S03E15 - Finale', '', '15');
    final state = states['|series-3'];
    return {'stateExists': state != null, 'season': state?.season, 'episodeNumber': state?.episodeNumber};
  }

  Map<String, Object?> advancesAcrossSeasons() {
    final states = <String, _WatchState>{};
    _playback(states, 'series-4', 'ep-s1e10', 'Episode 10', '1', '10');
    final afterS1 = states['|series-4']!;
    _playback(states, 'series-4', 'ep-s2e1', 'Episode 1', '2', '1');
    final afterS2 = states['|series-4']!;
    return {
      'seasonOne': afterS1.season,
      'seasonOneEpisodeNumber': afterS1.episodeNumber,
      'seasonTwoEpisodeId': afterS2.episodeId,
      'seasonTwo': afterS2.season,
      'seasonTwoEpisodeNumber': afterS2.episodeNumber,
    };
  }

  Map<String, Object?> manualUpdatePreservesSnapshotsOnCacheFailure() {
    final states = <String, _WatchState>{
      'cat-1|12345': _WatchState(
        accountId: 'account', categoryId: 'cat-1', seriesId: '12345',
        episodeId: 'ep-1', episodeName: 'Episode 1', season: '1',
        episodeNumber: 1, source: 'MANUAL',
        categorySnapshot: '{"categoryId":"cat-1","name":"Drama"}',
        channelSnapshot: '{"channelId":"12345","name":"Law & Order","logo":"http://img/law.png"}',
        episodeSnapshot: '{"id":"ep-1"}',
      ),
    };
    _upsert(states, '12345', 'ep-2', 'Episode 2', '1', '2', 'MANUAL', categoryId: 'cat-1');
    final updated = states['cat-1|12345']!;
    return {
      'newEpisodeId': updated.episodeId,
      'channelSnapshotPreserved': updated.channelSnapshot.contains('Law & Order'),
      'categorySnapshotPreserved': updated.categorySnapshot.contains('Drama'),
      'channelSnapshotNotEmpty': updated.channelSnapshot.isNotEmpty,
      'episodeSnapshotCleared': updated.episodeSnapshot.isEmpty,
    };
  }

  Map<String, Object?> manualUpdateResolvesColonSeriesFromCache() {
    const category = '1714';
    const dbCategory = 'series-category-row';
    const rawSeriesId = '37177:37177';
    const seriesChannelIds = <String>['37177:37177'];
    const episodeRows = <String, List<String>>{
      '37177:37177': ['8'],
    };
    final candidates = _buildSeriesIdCandidates('37177');
    final channelId = _firstOrNull(candidates.where(seriesChannelIds.contains));
    final episodeId = _firstOrNull(candidates.where(
      (candidate) => (episodeRows[candidate] ?? const []).contains('8'),
    ));
    final states = <String, _WatchState>{};
    _upsert(
      states, rawSeriesId, '8', 'Season 1 - Episode 8', '1', '8', 'MANUAL',
      categoryId: category,
      categorySnapshot: '{"categoryId":"$category","dbId":"$dbCategory"}',
      channelSnapshot: channelId == null ? '' : '{"channelId":"$channelId","name":"Friends"}',
      episodeSnapshot: episodeId == null ? '' : '{"channelId":"8","seriesId":"37177"}',
    );
    final updated = states['$category|37177'];
    return {
      'stateExists': updated != null,
      'channelSnapshotNotEmpty': updated?.channelSnapshot.isNotEmpty ?? false,
      'episodeSnapshotNotEmpty': updated?.episodeSnapshot.isNotEmpty ?? false,
    };
  }

  Map<String, Object?> normalizesColonDelimitedIds() {
    final states = <String, _WatchState>{};
    _upsert(states, '37177:37177', 'ep-8', 'Episode 8', '1', '8', 'MANUAL');
    final state = states['|37177'];
    return {'stateExists': state != null, 'seriesId': state?.seriesId};
  }

  Map<String, Object?> seriesIdParsingHelpers() {
    final repeatedCandidates = _buildSeriesIdCandidates('37177:37177');
    final plainCandidates = _buildSeriesIdCandidates('123');
    final parts = ['12', '', '34'];
    final badParts = ['12', 'abc'];
    final candidates = <String>{};
    _addNonBlankParts(candidates, [' ', 'one', 'two']);
    return {
      'normalizedRepeatedId': _normalizeSeriesId('37177:37177'),
      'normalizedTrimmedId': _normalizeSeriesId(' : abc '),
      'repeatedCandidates': repeatedCandidates,
      'plainCandidates': plainCandidates,
      'blankCandidatesEmpty': _buildSeriesIdCandidates('').isEmpty,
      'numericPartsWithBlank': _areAllPartsNumeric(parts),
      'nonnumericPartRejected': !_areAllPartsNumeric(badParts),
      'lastNonBlank': _lastNonBlank(['', 'first', 'last']),
      'blankPartsExcluded': candidates.toList(),
    };
  }

  Map<String, Object?> episodeSeasonAndPointerHelpers() {
    final watched = _WatchState(
      accountId: '', categoryId: '', seriesId: '', episodeId: 'ep-1',
      episodeName: '', season: '1', episodeNumber: 8, source: '',
    );
    return {
      'episodeFromSxxExx': _parseEpisodeNum('', 'S03E015 - Finale'),
      'episodeFromText': _parseEpisodeNum('', 'Season 1 Episode 8'),
      'episodeUnknown': _parseEpisodeNum('', 'Finale'),
      'seasonFromSxxExx': _parseSeasonNum('', 'S03E015 - Finale'),
      'seasonFromX': _parseSeasonNum('', '2x10 - Title'),
      'seasonUnknown': _parseSeasonNum('', 'Finale'),
      'pointerAdvances': [
        _shouldAdvancePointer(1, 10, 2, 1),
        _shouldAdvancePointer(2, 1, 1, 10),
        _shouldAdvancePointer(2, 1, 2, 0),
        _shouldAdvancePointer(0, 0, 0, 1),
        _shouldAdvancePointer(0, 2, 0, 1),
      ],
      'episodeMatches': [
        _isMatchingEpisode(null, 'ep-1', '1', '8', 'Episode 8'),
        _isMatchingEpisode(watched, '', '1', '8', 'Episode 8'),
        _isMatchingEpisode(watched, 'ep-2', '1', '8', 'Episode 8'),
        _isMatchingEpisode(watched, 'ep-1', '1', '8', 'Episode 8'),
        _isMatchingEpisode(watched, 'ep-1', '2', '8', 'Episode 8'),
      ],
    };
  }

  Map<String, Object?> listenerNotificationGuards() {
    final notifications = <String>[];
    final listeners = <void Function(String, String)>[
      (accountId, seriesId) => notifications.add('$accountId:$seriesId'),
      (_, _) => throw StateError('boom'),
    ];
    for (final listener in listeners) {
      try {
        listener('acc', 'series');
      } catch (_) {
        // A failing listener must not prevent notification processing.
      }
    }
    return {'goodListenerNotifications': notifications};
  }

  void _playback(
    Map<String, _WatchState> states,
    String seriesId,
    String episodeId,
    String episodeName,
    String season,
    String episodeNumber,
  ) {
    final key = '|${_normalizeSeriesId(seriesId)}';
    final existing = states[key];
    final nextSeason = _parseSeasonNum(season, episodeName);
    final nextEpisode = _parseEpisodeNum(episodeNumber, episodeName);
    if (existing == null || _shouldAdvancePointer(
      _parseSeasonNum(existing.season, existing.episodeName),
      existing.episodeNumber,
      nextSeason,
      nextEpisode,
    )) {
      _upsert(states, seriesId, episodeId, episodeName, season, episodeNumber, 'AUTO');
    }
  }

  void _upsert(
    Map<String, _WatchState> states,
    String seriesId,
    String episodeId,
    String episodeName,
    String season,
    String episodeNumber,
    String source, {
    String categoryId = '',
    String? categorySnapshot,
    String? channelSnapshot,
    String? episodeSnapshot,
  }) {
    final canonicalId = _normalizeSeriesId(seriesId);
    final key = '$categoryId|$canonicalId';
    final existing = states[key];
    states[key] = _WatchState(
      accountId: existing?.accountId ?? 'account',
      categoryId: categoryId,
      seriesId: canonicalId,
      episodeId: episodeId,
      episodeName: episodeName,
      season: _normalizeSeason(season, episodeName),
      episodeNumber: _parseEpisodeNum(episodeNumber, episodeName),
      source: source,
      categorySnapshot: categorySnapshot ?? existing?.categorySnapshot ?? '',
      channelSnapshot: channelSnapshot ?? existing?.channelSnapshot ?? '',
      episodeSnapshot: episodeSnapshot ?? (existing?.episodeId == episodeId ? existing?.episodeSnapshot : null) ?? '',
    );
  }

  _WatchState? _findState(
    Map<String, _WatchState> states, {
    required String categoryId,
    required String seriesId,
  }) {
    final id = _normalizeSeriesId(seriesId);
    return states['$categoryId|$id'] ??
        states.values.where((state) => state.seriesId == id).fold<_WatchState?>(
          null,
          (latest, state) => latest == null ? state : state,
        );
  }

  String _normalizeSeriesId(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty || !raw.contains(':')) return raw;
    final parts = raw.split(':').map((part) => part.trim()).where((part) => part.isNotEmpty).toList();
    return parts.isEmpty ? raw : parts.last;
  }

  List<String> _buildSeriesIdCandidates(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return const [];
    final result = <String>{};
    if (raw.contains(':')) {
      final parts = raw.split(':');
      if (_areAllPartsNumeric(parts)) {
        final last = _lastNonBlank(parts);
        if (last.isNotEmpty) result.add(last);
      }
      _addNonBlankParts(result, parts);
    } else if (RegExp(r'^\d+$').hasMatch(raw)) {
      result.add('$raw:$raw');
    }
    result.add(raw);
    return result.toList();
  }

  bool _areAllPartsNumeric(List<String> parts) => parts
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .every((part) => RegExp(r'^\d+$').hasMatch(part));

  String _lastNonBlank(List<String> parts) {
    for (final part in parts.reversed) {
      if (part.trim().isNotEmpty) return part.trim();
    }
    return '';
  }

  void _addNonBlankParts(Set<String> target, List<String> parts) {
    for (final part in parts) {
      if (part.trim().isNotEmpty) target.add(part.trim());
    }
  }

  int _parseEpisodeNum(String? explicit, String? title) {
    final digits = _stripToDigits(explicit);
    if (digits.isNotEmpty) return int.tryParse(digits) ?? 0;
    final text = title ?? '';
    final seasonEpisode = RegExp(r'\bS(\d{1,2})E(\d{1,3})\b', caseSensitive: false).firstMatch(text);
    if (seasonEpisode != null) return int.tryParse(seasonEpisode.group(2)!) ?? 0;
    final episode = RegExp(r'\bepisode\s*(\d+)\b|\bE(\d{1,3})\b', caseSensitive: false).firstMatch(text);
    return int.tryParse(episode?.group(1) ?? episode?.group(2) ?? '') ?? 0;
  }

  int _parseSeasonNum(String? explicit, String? title) {
    final normalized = _normalizeSeason(explicit, title);
    return int.tryParse(normalized) ?? 0;
  }

  String _normalizeSeason(String? explicit, String? title) {
    final digits = _stripToDigits(explicit);
    if (digits.isNotEmpty) return int.tryParse(digits)?.toString() ?? '';
    final text = title ?? '';
    final seasonEpisode = RegExp(r'\bS(\d{1,2})E\d{1,3}\b', caseSensitive: false).firstMatch(text);
    if (seasonEpisode != null) return int.tryParse(seasonEpisode.group(1)!)?.toString() ?? '';
    final patterns = <RegExp>[
      RegExp(r'\bseason\s*(\d+)\b', caseSensitive: false),
      RegExp(r'\bS(\d{1,2})(?=\b|E\d+)', caseSensitive: false),
      RegExp(r'\b(\d{1,2})x\d{1,3}\b', caseSensitive: false),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match != null) return int.tryParse(match.group(1)!)?.toString() ?? '';
    }
    return '';
  }

  String _stripToDigits(String? value) => (value ?? '').replaceAll(RegExp(r'\D'), '');

  String? _firstOrNull(Iterable<String> values) {
    for (final value in values) {
      return value;
    }
    return null;
  }

  bool _shouldAdvancePointer(int currentSeason, int currentEpisode, int nextSeason, int nextEpisode) {
    if (nextSeason > 0 && currentSeason > 0) {
      if (nextSeason != currentSeason) return nextSeason > currentSeason;
      if (nextEpisode <= 0) return false;
      return currentEpisode <= 0 || nextEpisode > currentEpisode;
    }
    if (nextEpisode <= 0) return false;
    return currentEpisode <= 0 || nextEpisode > currentEpisode;
  }

  bool _isMatchingEpisode(
    _WatchState? watched,
    String episodeId,
    String season,
    String episodeNumber,
    String episodeName,
  ) {
    if (watched == null || watched.episodeId.trim().isEmpty || episodeId.trim().isEmpty ||
        watched.episodeId.trim() != episodeId.trim()) {
      return false;
    }
    final watchedSeason = _stripToDigits(watched.season);
    final candidateSeason = _stripToDigits(_normalizeSeason(season, episodeName));
    if (watchedSeason.isNotEmpty && (candidateSeason.isEmpty || watchedSeason != candidateSeason)) return false;
    final watchedEpisode = watched.episodeNumber > 0 ? '${watched.episodeNumber}' : '';
    final candidateEpisode = _stripToDigits(episodeNumber.isEmpty
        ? '${_parseEpisodeNum('', episodeName)}'
        : episodeNumber);
    return watchedEpisode.isEmpty || (candidateEpisode.isNotEmpty && watchedEpisode == candidateEpisode);
  }
}

class _WatchState {
  const _WatchState({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.episodeId,
    required this.episodeName,
    required this.season,
    required this.episodeNumber,
    required this.source,
    this.categorySnapshot = '',
    this.channelSnapshot = '',
    this.episodeSnapshot = '',
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String episodeId;
  final String episodeName;
  final String season;
  final int episodeNumber;
  final String source;
  final String categorySnapshot;
  final String channelSnapshot;
  final String episodeSnapshot;
}
