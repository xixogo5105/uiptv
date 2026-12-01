import 'dart:convert';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'provider_metadata.dart';

typedef CataloguePagination = ({
  int maxPageItems,
  int paginationLimit,
  int pageCount,
});

class StalkerCatalogueParser {
  const StalkerCatalogueParser();

  Map<String, String> channelOrSeriesParams(
    String categoryId,
    int page,
    AccountAction action, {
    String? movieId,
    String? seasonId,
  }) {
    final params = <String, String>{
      'type': action.name,
      'action': 'get_ordered_list',
      'genre': categoryId,
      'force_ch_link_check': '',
      'fav': '0',
      'sortby': 'added',
      'hd': '1',
      'p': '$page',
      'per_page': '999',
      'max_count': '0',
      'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
    };
    if (action == AccountAction.series) {
      params.addAll({
        'movie_id': _nonBlank(movieId) ? movieId!.trim() : '0',
        'category': categoryId,
        'season_id': _nonBlank(seasonId) ? seasonId!.trim() : '0',
        'episode_id': '0',
      });
    }
    return params;
  }

  CataloguePagination? parsePagination(String json) {
    try {
      final root = jsonDecode(json);
      if (root is! Map) return null;
      final pagination = root['pagination'] is Map
          ? root['pagination']
          : root['js'];
      if (pagination is! Map) return null;
      final total = _integer(pagination['total_items']);
      final pageSize = _integer(pagination['max_page_items']);
      final pages = pageSize <= 0 ? 0 : (total / pageSize).ceil();
      return (
        maxPageItems: total,
        paginationLimit: pageSize,
        pageCount: pages,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  List<CatalogueChannel> parseItvChannels(String json) {
    try {
      final root = jsonDecode(json);
      if (root is! Map) return const [];
      final js = root['js'] is Map ? root['js'] as Map : root;
      final data = js['data'];
      if (data is! List) return const [];
      final parsed = data.whereType<Map>().map((raw) {
        final row = Map<String, Object?>.from(raw);
        return CatalogueChannel(
          channelId: (row['id'] ?? '').toString(),
          name: (row['name'] ?? '').toString(),
          number: (row['number'] ?? '').toString(),
          command: (row['cmd'] ?? '').toString(),
          logo: (row['logo'] ?? '').toString(),
          categoryId: (row['tv_genre_id'] ?? '').toString(),
          censored: _integer(row['censored']),
          status: _integer(row['status']),
          hd: _integer(row['hd']),
        );
      }).toList(growable: false);
      return _dedupeChannels(parsed);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  List<CatalogueChannel> parseVodChannels(Account account, String json) {
    try {
      final root = jsonDecode(json);
      if (root is! Map) return const [];
      final js = root['js'] is Map ? root['js'] as Map : root;
      final data = js['data'];
      if (data is! List) return const [];
      final result = <CatalogueChannel>[];
      for (final raw in data.whereType<Map>()) {
        final row = Map<String, Object?>.from(raw);
        final id = (row['id'] ?? '').toString();
        final name = _nonBlank(row['name']?.toString())
            ? row['name'].toString()
            : (row['o_name'] ?? '').toString();
        final command = (row['cmd'] ?? '').toString();
        final categoryId = (row['tv_genre_id'] ?? '').toString();
        final logo = _firstNonBlank(row, const [
          'screenshot_uri',
          'stream_icon',
          'cover',
          'movie_image',
        ]);
        final resolvedLogo = normalizeProviderImageUrl(
          logo,
          accountUrl: account.portalUrl,
          portalUrl: account.providerSettings['serverPortalUrl']?.toString(),
        );
        if (account.action == AccountAction.series && row['series'] is List) {
          for (final episodeId in row['series'] as List) {
            final episode = episodeId.toString();
            result.add(CatalogueChannel(
              channelId: episode,
              name: '$name - Episode $episode',
              number: id,
              command: command,
              logo: resolvedLogo,
              categoryId: categoryId,
              censored: _integer(row['censored']),
              status: _integer(row['status']),
              hd: _integer(row['hd']),
            ));
          }
        } else {
          result.add(CatalogueChannel(
            channelId: id,
            name: name,
            number: id,
            command: command,
            logo: resolvedLogo,
            categoryId: categoryId,
            censored: _integer(row['censored']),
            status: _integer(row['status']),
            hd: _integer(row['hd']),
          ));
        }
      }
      result.sort((left, right) {
        final bySeason = _numeric(left.season).compareTo(_numeric(right.season));
        return bySeason != 0
            ? bySeason
            : _episodeSort(left.name).compareTo(_episodeSort(right.name));
      });
      return _dedupeChannels(result);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  List<CatalogueCategory> parseCategories(String json) {
    try {
      final root = jsonDecode(json);
      if (root is! Map || root['js'] is! List) return const [];
      return (root['js'] as List).whereType<Map>().map((raw) {
        final row = Map<String, Object?>.from(raw);
        return (
          dbId: null,
          accountId: null,
          accountType: null,
          categoryId: (row['id'] ?? '').toString(),
          title: (row['title'] ?? '').toString(),
          alias: (row['alias'] ?? '').toString(),
          extraJson: jsonEncode(row),
          activeSub: row['active_sub'] == true || row['active_sub'] == 1,
          censored: _integer(row['censored']),
        );
      }).toList(growable: false);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }
}

List<CatalogueChannel> _dedupeChannels(List<CatalogueChannel> channels) {
  final unique = <String, CatalogueChannel>{};
  for (final channel in channels) {
    final key = [
      channel.channelId.trim(),
      channel.command?.trim() ?? '',
      channel.name.trim().toLowerCase(),
    ].join('|');
    unique.putIfAbsent(key, () => channel);
  }
  return List.unmodifiable(unique.values);
}

bool _nonBlank(String? value) => value != null && value.trim().isNotEmpty;

int _integer(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;

String _firstNonBlank(Map<String, Object?> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key]?.toString();
    if (_nonBlank(value)) return value!.trim();
  }
  return '';
}

int _numeric(String? value) => int.tryParse(value ?? '') ?? 0;

int _episodeSort(String name) {
  final match = RegExp(r'episode\s+(\d+)', caseSensitive: false).firstMatch(name);
  return int.tryParse(match?.group(1) ?? '') ?? 0;
}
