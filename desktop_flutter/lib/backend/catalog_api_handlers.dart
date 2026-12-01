import 'dart:convert';

typedef DesktopApiResponse = ({int statusCode, String body});
typedef DesktopApiCategory = ({
  String categoryId,
  String title,
  String alias,
  bool activeSub,
  int censored,
});
typedef DesktopApiSeriesDetails = ({
  Map<String, Object?> seasonInfo,
  List<Map<String, Object?>> episodes,
  List<Map<String, Object?>> episodesMeta,
});
typedef DesktopApiPagedChannels = ({
  List<Map<String, Object?>> items,
  int nextPage,
  bool hasMore,
  int apiOffset,
});
typedef DesktopApiVodDetails = ({
  String name,
  String cover,
  String plot,
  String rating,
  String releaseDate,
  String imdbUrl,
});

enum CatalogRequestMode { itv, vod, series }

class DesktopCatalogApiHandlers {
  const DesktopCatalogApiHandlers({
    required this.listCategories,
    required this.listChannels,
    required this.getSeriesDetails,
    required this.getVodDetails,
    this.listSeriesEpisodes,
    this.listWebChannels,
  });

  final List<DesktopApiCategory> Function(String accountId, CatalogRequestMode)
  listCategories;
  final List<Map<String, Object?>> Function({
    required String accountId,
    required CatalogRequestMode mode,
    required String categoryId,
    required String movieId,
  })
  listChannels;
  final DesktopApiSeriesDetails Function({
    required String accountId,
    required String categoryId,
    required String seriesId,
    required String seriesName,
  })
  getSeriesDetails;
  final DesktopApiVodDetails Function({
    required String accountId,
    required String categoryId,
    required String channelId,
    required String vodName,
  })
  getVodDetails;
  final List<Map<String, Object?>> Function({
    required String accountId,
    required String categoryId,
    required String seriesId,
  })?
  listSeriesEpisodes;
  final DesktopApiPagedChannels Function({
    required String accountId,
    required CatalogRequestMode mode,
    required String categoryId,
    required String movieId,
    required int page,
    required int pageSize,
    required int prefetchPages,
    required int apiOffset,
  })?
  listWebChannels;

  DesktopApiResponse handleCategory(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final mode = _parseMode(query['mode']);
    final categories = listCategories(query['accountId'] ?? '', mode);
    return (
      statusCode: 200,
      body: jsonEncode([
        for (final category in categories)
          {
            'categoryId': category.categoryId,
            'title': category.title,
            'alias': category.alias,
            'activeSub': category.activeSub,
            'censored': category.censored,
          },
      ]),
    );
  }

  DesktopApiResponse handleChannels(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final channels = listChannels(
      accountId: query['accountId'] ?? '',
      mode: _parseMode(query['mode']),
      categoryId: query['categoryId'] ?? '',
      movieId: query['movieId'] ?? '',
    );
    return (statusCode: 200, body: jsonEncode(channels));
  }

  DesktopApiResponse handleSeriesDetails(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final details = getSeriesDetails(
      accountId: query['accountId'] ?? '',
      categoryId: query['categoryId'] ?? '',
      seriesId: query['seriesId'] ?? '',
      seriesName: query['seriesName'] ?? '',
    );
    return (
      statusCode: 200,
      body: jsonEncode({
        'seasonInfo': details.seasonInfo,
        'episodes': details.episodes,
        'episodesMeta': details.episodesMeta,
      }),
    );
  }

  DesktopApiResponse handleVodDetails(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final details = getVodDetails(
      accountId: query['accountId'] ?? '',
      categoryId: query['categoryId'] ?? '',
      channelId: query['channelId'] ?? '',
      vodName: query['vodName'] ?? '',
    );
    return (
      statusCode: 200,
      body: jsonEncode({
        'vodInfo': {
          'name': details.name,
          'cover': details.cover,
          'plot': details.plot,
          'rating': details.rating,
          'releaseDate': details.releaseDate,
          'imdbUrl': details.imdbUrl,
        },
      }),
    );
  }

  DesktopApiResponse handleSeriesEpisodes(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final episodes =
        listSeriesEpisodes?.call(
          accountId: query['accountId'] ?? '',
          categoryId: query['categoryId'] ?? '',
          seriesId: query['seriesId'] ?? '',
        ) ??
        const <Map<String, Object?>>[];
    return (statusCode: 200, body: jsonEncode(episodes));
  }

  DesktopApiResponse handleWebChannels(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final result = listWebChannels?.call(
      accountId: _sanitizeIdentifier(query['accountId'] ?? ''),
      mode: _parseMode(query['mode']),
      categoryId: _sanitizeIdentifier(query['categoryId'] ?? ''),
      movieId: _sanitizeIdentifier(query['movieId'] ?? ''),
      page: _parseBoundedInt(query['page'], 0, 0, 2147483647),
      pageSize: _parseBoundedInt(query['pageSize'], 120, 20, 240),
      prefetchPages: _parseBoundedInt(query['prefetchPages'], 3, 1, 5),
      apiOffset: _parseBoundedInt(query['apiOffset'], 0, 0, 1),
    );
    return (
      statusCode: 200,
      body: jsonEncode({
        'items': result?.items ?? const <Map<String, Object?>>[],
        'nextPage': result?.nextPage ?? 0,
        'hasMore': result?.hasMore ?? false,
        'apiOffset': result?.apiOffset ?? 0,
      }),
    );
  }

  CatalogRequestMode _parseMode(String? rawMode) {
    return switch ((rawMode ?? '').trim().toUpperCase()) {
      'VOD' => CatalogRequestMode.vod,
      'SERIES' => CatalogRequestMode.series,
      _ => CatalogRequestMode.itv,
    };
  }

  String _sanitizeIdentifier(String value) {
    final trimmed = value.trim();
    return RegExp(r'^[a-zA-Z0-9_\-.:]{1,128}$').hasMatch(trimmed)
        ? trimmed
        : '';
  }

  int _parseBoundedInt(String? value, int defaultValue, int min, int max) {
    final parsed = int.tryParse(value ?? '');
    if (parsed == null) return defaultValue;
    return parsed.clamp(min, max);
  }
}
