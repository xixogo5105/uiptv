import 'dart:convert';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'channel_catalogue_parser.dart';
import 'provider_metadata.dart';

typedef PagedCatalogueChannels = ({
  List<CatalogueChannel> items,
  bool hasMore,
});

class CatalogApplicationHelpers {
  const CatalogApplicationHelpers();

  List<CatalogueCategory> resolveRequestedCategories(
    List<CatalogueCategory> categories,
  ) {
    final nonAll = categories
        .where((category) => !_isAll(category.title))
        .toList(growable: false);
    if (nonAll.isNotEmpty) return nonAll;
    for (final category in categories) {
      if (_isAll(category.title)) return [category];
    }
    return const [];
  }

  List<CatalogueChannel> dedupeChannels(List<CatalogueChannel?>? channels) {
    if (channels == null || channels.isEmpty) return const [];
    final unique = <String, CatalogueChannel>{};
    for (final channel in channels) {
      if (channel == null) continue;
      final key = [
        channel.channelId.trim(),
        channel.command?.trim() ?? '',
        channel.name.trim().toLowerCase(),
      ].join('|');
      unique.putIfAbsent(key, () => channel);
    }
    return List.unmodifiable(unique.values);
  }

  PagedCatalogueChannels sliceChannels(
    List<CatalogueChannel>? channels, {
    required int page,
    required int pageSize,
    required int prefetchPages,
  }) {
    final all = channels ?? const <CatalogueChannel>[];
    final batchPages = prefetchPages < 1 ? 1 : prefetchPages;
    final pageOffset = page - 1;
    final startOffset = (pageOffset < 0 ? 0 : pageOffset) * pageSize;
    if (startOffset >= all.length) {
      return (items: const [], hasMore: false);
    }
    final start = startOffset < 0 ? 0 : startOffset;
    final endOffset = startOffset + pageSize * batchPages;
    final end = endOffset > all.length ? all.length : endOffset;
    return (
      items: List.unmodifiable(all.sublist(start, end)),
      hasMore: end < all.length,
    );
  }

  bool estimateHasMore({
    required CataloguePagination? pagination,
    required int apiPage,
    required int apiOffset,
    required int currentSize,
    required int pageSize,
  }) {
    if (pagination != null &&
        pagination.maxPageItems > 0 &&
        pagination.paginationLimit > 0) {
      final servedPages = (apiPage - apiOffset + 1).clamp(1, 1 << 31);
      final estimate = servedPages * pagination.paginationLimit;
      return estimate < pagination.maxPageItems;
    }
    return currentSize >= pageSize;
  }

  List<CatalogueChannel> projectChannelsWithWatchedIds({
    required List<CatalogueChannel> channels,
    required Set<String> watchedEpisodeIds,
  }) =>
      List.unmodifiable(
        channels.map(
          (episode) => CatalogueChannel(
            dbId: episode.dbId,
            channelId: episode.channelId,
            categoryId: episode.categoryId,
            name: episode.name,
            number: episode.number,
            command: episode.command,
            logo: episode.logo,
            description: episode.description,
            season: episode.season,
            episodeNumber: episode.episodeNumber,
            extraJson: episode.extraJson,
            rating: episode.rating,
            releaseDate: episode.releaseDate,
            censored: episode.censored,
            status: episode.status,
            hd: episode.hd,
            watched: watchedEpisodeIds.contains(episode.channelId),
            playbackMetadata: episode.playbackMetadata,
          ),
        ),
      );

  Map<String, Map<String, Object?>> indexEpisodesMeta(
    List<Object?>? episodesMeta,
  ) {
    final indexed = <String, Map<String, Object?>>{};
    if (episodesMeta == null) return indexed;
    for (final item in episodesMeta) {
      if (item is! Map) continue;
      final row = Map<String, Object?>.from(item);
      final season = safeNumeric(row['season']?.toString());
      final episode = safeNumeric(row['episodeNum']?.toString());
      if (season.isNotEmpty && episode.isNotEmpty) {
        indexed['$season:$episode'] = row;
      }
      final title = normalize(row['title']?.toString());
      if (title.isNotEmpty) indexed['title:$title'] = row;
    }
    return indexed;
  }

  void enrichEpisode(
    Map<String, Object?>? episode,
    Map<String, Map<String, Object?>>? episodesMeta,
  ) {
    if (episode == null || episodesMeta == null || episodesMeta.isEmpty) return;
    final season = safeNumeric(episode['season']?.toString());
    final number = safeNumeric(episode['episodeNum']?.toString());
    final key = season.isNotEmpty && number.isNotEmpty ? '$season:$number' : '';
    final metadata = (key.isEmpty ? null : episodesMeta[key]) ??
        episodesMeta['title:${normalize(episode['name']?.toString())}'];
    if (metadata == null) return;
    if (_blank(episode['description'])) {
      episode['description'] = metadata['plot']?.toString() ?? '';
    }
    if (_blank(episode['releaseDate'])) {
      episode['releaseDate'] = metadata['releaseDate']?.toString() ?? '';
    }
    final logo = metadata['logo']?.toString() ?? '';
    if (logo.trim().isNotEmpty) episode['logo'] = logo;
    if (_blank(episode['rating'])) {
      episode['rating'] = metadata['rating']?.toString() ?? '';
    }
  }

  void mergeMetadata(
    Map<String, Object?> target,
    Map<String, Object?> source,
  ) {
    for (final key in _metadataKeys) {
      if (_blank(target[key]) && !_blank(source[key])) {
        target[key] = source[key];
      }
    }
  }

  void copyMetadata(
    Map<String, Object?> target,
    Map<String, Object?> source,
  ) {
    for (final key in _metadataKeys) {
      if (!_blank(source[key])) target[key] = source[key];
    }
  }

  List<CatalogueChannel> episodesToChannels(List<Object?>? episodes) {
    if (episodes == null) return const [];
    final result = <CatalogueChannel>[];
    for (final item in episodes) {
      if (item is! Map) continue;
      final row = Map<String, Object?>.from(item);
      final info = row['info'] is Map
          ? Map<String, Object?>.from(row['info'] as Map)
          : const <String, Object?>{};
      result.add(
        CatalogueChannel(
          channelId: row['id']?.toString() ?? '',
          name: row['title']?.toString() ?? '',
          command: row['cmd']?.toString(),
          season: _stringOrNull(row['season']) ?? _stringOrNull(info['season']),
          episodeNumber: _stringOrNull(row['episodeNum']),
          logo: _stringOrNull(info['movieImage']),
          description: _stringOrNull(info['plot']),
          releaseDate: _stringOrNull(info['releaseDate']),
          rating: _stringOrNull(info['rating']),
        ),
      );
    }
    return List.unmodifiable(result);
  }

  List<CatalogueChannel> episodeJsonToChannels(List<Object?>? episodes) {
    if (episodes == null) return const [];
    final result = <CatalogueChannel>[];
    for (final item in episodes) {
      if (item is! Map) continue;
      try {
        final row = Map<String, Object?>.from(item);
        result.add(
          CatalogueChannel(
            channelId: row['channelId']?.toString() ?? '',
            name: row['name']?.toString() ?? '',
            command: _stringOrNull(row['cmd']),
            logo: _stringOrNull(row['logo']),
            description: _stringOrNull(row['description']),
            releaseDate: _stringOrNull(row['releaseDate']),
            rating: _stringOrNull(row['rating']),
            season: _stringOrNull(row['season']),
            episodeNumber: _stringOrNull(row['episodeNum']),
          ),
        );
      } on TypeError {
        continue;
      }
    }
    return List.unmodifiable(result);
  }

  List<Object?> loadProviderEpisodes(
    Account? account,
    String? seriesId, {
    required List<Object?> Function(String seriesId, Account account) fetch,
  }) {
    if (account == null ||
        account.providerSettings['type'] != 'XTREME_API' ||
        _blank(seriesId)) {
      return const [];
    }
    return fetch(seriesId!.trim(), account);
  }

  List<Map<String, Object?>> toEpisodesJson(
    List<Object?>? episodes, {
    Map<String, Map<String, Object?>>? episodeMetadata,
  }) {
    if (episodes == null) return const [];
    final result = <Map<String, Object?>>[];
    for (final episode in episodes) {
      final channel = toEpisodeChannel(
        episode is Map ? Map<String, Object?>.from(episode) : null,
        episodeMetadata,
      );
      if (channel == null) continue;
      result.add(jsonDecode(channel.toJson()) as Map<String, Object?>);
    }
    return result;
  }

  CatalogueChannel? toEpisodeChannel(
    Map<String, Object?>? episode,
    Map<String, Map<String, Object?>>? episodeMetadata,
  ) {
    final channel = episodesToChannels([episode]).firstOrNull;
    if (channel == null || episodeMetadata == null || episodeMetadata.isEmpty) {
      return channel;
    }
    final row = Map<String, Object?>.from(
      jsonDecode(channel.toJson()) as Map,
    );
    enrichEpisode(row, episodeMetadata);
    return CatalogueChannel(
      channelId: channel.channelId,
      name: channel.name,
      command: channel.command,
      logo: _stringOrNull(row['logo']),
      description: _stringOrNull(row['description']),
      releaseDate: _stringOrNull(row['releaseDate']),
      rating: _stringOrNull(row['rating']),
      season: channel.season,
      episodeNumber: channel.episodeNumber,
    );
  }

  List<Map<String, Object?>> enrichEpisodes(
    List<Object?>? episodes,
    List<Object?>? episodeMetadata,
  ) {
    if (episodes == null) return const [];
    if (episodes.isEmpty || episodeMetadata == null || episodeMetadata.isEmpty) {
      return episodes.whereType<Map>().map(Map<String, Object?>.from).toList();
    }
    final indexed = indexEpisodesMeta(episodeMetadata);
    final enriched = <Map<String, Object?>>[];
    for (final item in episodes) {
      if (item is! Map) continue;
      final row = Map<String, Object?>.from(item);
      final channel = episodeJsonToChannels([row]).firstOrNull;
      if (channel == null) {
        enriched.add(row);
        continue;
      }
      enrichEpisode(row, indexed);
      enriched.add(row);
    }
    return enriched;
  }

  void mergeProviderSeasonInfo(
    Map<String, Object?> seasonInfo,
    Map<String, Object?>? providerInfo,
  ) {
    if (providerInfo == null) return;
    mergeMetadata(seasonInfo, providerInfo);
  }

  CatalogueChannel? resolveProviderVodChannel({
    required Account? account,
    required String? categoryId,
    required String? channelId,
    required List<CatalogueChannel> Function(
      String providerCategoryId,
      String databaseCategoryId,
      Account account,
    ) fetchProvider,
    List<CatalogueChannel>? cachedChannels,
  }) {
    if (account == null || _blank(channelId)) return null;
    final source = account.cacheEnabled
        ? (cachedChannels ?? const <CatalogueChannel>[])
        : fetchProvider(
            resolveCategoryApiId(account, categoryId),
            safe(categoryId),
            account,
          );
    for (final channel in source) {
      if (channel.channelId == channelId) return channel;
    }
    return null;
  }

  void applyNameYearFallback(Map<String, Object?> seasonInfo, String? rawName) {
    if (_blank(rawName)) return;
    final trimmed = rawName!.trim();
    final match = RegExp(r'\((?:19|20)\d{2}\)\s*$').firstMatch(trimmed);
    final inferredName =
        (match == null ? trimmed : trimmed.substring(0, match.start)).trim();
    final year = match?.group(0)?.replaceAll(RegExp(r'\D'), '') ?? '';
    if (_blank(seasonInfo['name']) && inferredName.isNotEmpty) {
      seasonInfo['name'] = inferredName;
    }
    if (_blank(seasonInfo['releaseDate']) && year.isNotEmpty) {
      seasonInfo['releaseDate'] = year;
    }
  }

  String normalize(String? value) {
    if (_blank(value)) return '';
    return value!
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String safeNumeric(String? value) =>
      value == null ? '' : value.replaceAll(RegExp(r'\D'), '');

  String safe(String? value) => value ?? '';

  String firstNonBlank(Iterable<String?>? values) {
    if (values == null) return '';
    for (final value in values) {
      if (!_blank(value)) return value!;
    }
    return '';
  }

  void addHint(List<String>? hints, String? input) {
    if (hints == null || _blank(input)) return;
    final cleaned = input!
        .replaceAll(
          RegExp(
            r'\b(4k|8k|uhd|fhd|hd|sd|series|movie|complete)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[\[\]{}()]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2 || hints.contains(cleaned)) return;
    hints.add(cleaned);
  }

  void _addSeriesHint(List<String> hints, String? input) {
    if (_blank(input)) return;
    final cleaned = input!
        .replaceAll(
          RegExp(
            r'\b(4k|8k|uhd|fhd|hd|sd|series|movie|complete)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\bs\d{1,2}e\d{1,3}\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[\[\]{}()]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2 || hints.contains(cleaned)) return;
    hints.add(cleaned);
  }

  List<String> buildFuzzyHints({
    required String? baseTitle,
    Map<String, Object?>? seasonInfo,
    List<Object?>? episodes,
  }) {
    final hints = <String>[];
    _addSeriesHint(hints, baseTitle);
    _addSeriesHint(hints, seasonInfo?['name']?.toString());
    _addSeriesHint(hints, seasonInfo?['plot']?.toString());
    _addSeriesHint(hints, seasonInfo?['releaseDate']?.toString());
    for (final episode in (episodes ?? const []).take(8)) {
      if (episode is! Map) continue;
      _addSeriesHint(hints, episode['name']?.toString());
      _addSeriesHint(hints, episode['releaseDate']?.toString());
    }
    return hints;
  }

  List<Map<String, Object?>> toJsonArray(List<CatalogueChannel>? channels) =>
      (channels ?? const []).map((channel) => jsonDecode(channel.toJson()) as Map<String, Object?>).toList();

  String normalizeImageUrl(String? image, Account? account) =>
      normalizeProviderImageUrl(
        image,
        accountUrl: account?.portalUrl,
        portalUrl: account?.providerSettings['serverPortalUrl']?.toString(),
      );

  String resolveSeriesCategoryId(Account? account, String? rawCategoryId) {
    final category = _resolveCategoryByDbId(account, rawCategoryId);
    return category?.categoryId ?? safe(rawCategoryId);
  }

  String normalizeSeriesCategoryId(Account? account, String? categoryId) =>
      resolveSeriesCategoryId(account, categoryId);

  String resolveCategoryApiId(Account? account, String? categoryId) =>
      _resolveCategoryByDbId(account, categoryId)?.categoryId ??
      safe(categoryId);

  CatalogueCategory? resolveCategoryByDbId(
    Account? account,
    String? categoryId,
  ) =>
      _resolveCategoryByDbId(account, categoryId);

  bool shouldServeSeriesEpisodes(
    Account account,
    String? categoryId,
    String? movieId,
  ) =>
      account.action == AccountAction.series &&
      account.providerSettings['type'] == 'STALKER_PORTAL' &&
      !_blank(movieId) &&
      !_isAll(categoryId);

  CatalogueCategory? _resolveCategoryByDbId(
    Account? account,
    String? categoryId,
  ) {
    if (account == null) return null;
    final key = safe(categoryId).trim();
    if (account.cacheEnabled) return null;
    if (key.isEmpty || _isAll(key)) return null;
    final prefix = 'live:${safe(account.dbId)}:';
    final providerId = key.startsWith(prefix)
        ? key.substring(prefix.length)
        : key;
    return (
      dbId: key,
      accountId: account.dbId,
      accountType: account.providerSettings['type']?.toString() ?? '',
      categoryId: providerId,
      title: providerId,
      alias: providerId,
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
  }

  bool _isAll(String? value) => value?.trim().toLowerCase() == 'all';

  bool _blank(Object? value) => value == null || value.toString().trim().isEmpty;

  String? _stringOrNull(Object? value) => value?.toString();

  static const _metadataKeys = [
    'name',
    'cover',
    'plot',
    'cast',
    'director',
    'genre',
    'releaseDate',
    'rating',
    'tmdb',
    'imdbUrl',
  ];
}
