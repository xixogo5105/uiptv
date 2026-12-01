import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'account_media_context.dart';
import 'category_resolver.dart';
import 'desktop_xtreme_cache_reload_service.dart';
import 'desktop_stalker_cache_reload_service.dart';
import 'sqlite_database.dart';
import 'xtreme_catalogue.dart';
import 'm3u_playlist_parser.dart';

/// Serves uncached Xtream categories without publishing provider data to SQLite.
class DesktopXtremeUncachedCategoryService {
  const DesktopXtremeUncachedCategoryService({
    required this.database,
    required this.xtreme,
    required this.stalker,
    this.m3uParser = const M3uPlaylistParser(),
    this.rememberStalkerCommands,
    this.rememberM3uCommands,
  });

  final SqliteDatabase database;
  final DesktopXtremeCacheReloadService xtreme;
  final DesktopStalkerCacheReloadService stalker;
  final M3uPlaylistParser m3uParser;
  final void Function(String accountId, List<Map<String, Object?>> channels)?
      rememberStalkerCommands;
  final void Function(String accountId, List<Map<String, Object?>> channels)?
      rememberM3uCommands;

  Future<List<Map<String, Object?>>?> loadLegacy({
    required String accountId,
    required String mode,
  }) async {
    final rows = database.query(
      'SELECT id, type, cacheEnabled, m3u8Path FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (rows.isEmpty) return const [];
    final type = '${rows.single['type'] ?? ''}';
    if (!const {'XTREME_API', 'STALKER_PORTAL', 'M3U8_URL', 'M3U8_LOCAL'}
        .contains(type)) {
      return null;
    }
    final action = _action(mode);
    if (action == null) throw ArgumentError.value(mode, 'mode');

    final categories = <XtremeCategory>[];
    final stalkerRows = <Map<String, Object?>>[];
    final m3uRows = <M3uPlaylistEntry>[];
    if (type == 'XTREME_API') {
      try {
        categories.addAll(await xtreme.loadCategories(accountId, action: action));
      } on Object {
        // Keep category browsing usable when a provider has no category list.
      }
    } else if (type == 'STALKER_PORTAL') {
      stalkerRows.addAll(await stalker.loadCategories(accountId, mode: mode));
    } else if (action == AccountAction.itv) {
      m3uRows.addAll(await m3uParser.parseChannels('${rows.single['m3u8Path'] ?? ''}'));
    }
    final resolved = CategoryResolver().resolveCategories(
      CategoryResolverAccount(
        kind: switch (type) {
          'XTREME_API' => CategoryProviderKind.xtream,
          'STALKER_PORTAL' => CategoryProviderKind.stalker,
          _ => CategoryProviderKind.m3u,
        },
        cacheEnabled: '${rows.single['cacheEnabled'] ?? '1'}' != '0',
      ),
      type == 'XTREME_API'
          ? [
              for (final category in categories)
                CategoryResolverCategory(
                  databaseId: category.categoryId,
                  providerId: category.categoryId,
                  title: category.title,
                ),
            ]
          : type == 'STALKER_PORTAL'
          ? [
              for (final category in stalkerRows)
                CategoryResolverCategory(
                  databaseId: '${category['id'] ?? ''}',
                  providerId: '${category['id'] ?? ''}',
                  title: '${category['title'] ?? ''}',
                ),
            ]
          : [
              for (final group in _m3uGroups(m3uRows))
                CategoryResolverCategory(
                  databaseId: group,
                  providerId: group,
                  title: group,
                ),
            ],
      hasCachedLiveChannels: (_) => false,
    );
    final byId = {
      for (final category in categories) category.categoryId: category,
    };
    final stalkerById = {
      for (final category in stalkerRows) '${category['id'] ?? ''}': category,
    };
    return [
      for (final category in resolved)
        () {
          final source = byId[category.providerId];
          final stalkerSource = stalkerById[category.providerId];
          return <String, Object?>{
            'dbId': category.databaseId == CategoryResolver.allCategoryId
                ? CategoryResolver.allCategoryId
                : '${CategoryResolver.liveCategoryIdPrefix}$accountId:${category.providerId}',
            'accountId': accountId,
            'accountType': type,
            'categoryId': category.providerId,
            'title': category.title,
            'alias': category.title,
            'extraJson': source?.extraJson ??
                (stalkerSource == null ? '' : jsonEncode(stalkerSource)),
            'activeSub': true,
            'censored': 0,
          };
        }(),
    ];
  }

  Future<List<Map<String, Object?>>?> loadApi({
    required String accountId,
    required String mode,
    String search = '',
  }) async {
    final legacy = await loadLegacy(accountId: accountId, mode: mode);
    if (legacy == null) return null;
    final term = search.trim().toLowerCase();
    return [
      for (final category in legacy)
        if (term.isEmpty ||
            '${category['title'] ?? ''}'.toLowerCase().contains(term) ||
            '${category['alias'] ?? ''}'.toLowerCase().contains(term) ||
            '${category['categoryId'] ?? ''}'.toLowerCase().contains(term))
          {
            'dbId': category['dbId'],
            'title': category['title'],
            'alias': category['alias'],
            'activeSub': category['activeSub'],
          },
    ];
  }

  Future<List<Map<String, Object?>>?> loadLegacyChannels({
    required String accountId,
    required String categoryId,
    required String mode,
  }) async {
    final account = database.query(
      'SELECT type FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (account.isEmpty) return const [];
    final type = '${account.single['type'] ?? ''}';
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'XTREME_API', 'STALKER_PORTAL', 'M3U8_URL', 'M3U8_LOCAL'}
            .contains(type) ||
        !const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      return null;
    }
    if ((type == 'M3U8_URL' || type == 'M3U8_LOCAL') &&
        normalizedMode != 'itv') return const [];
    if (type == 'M3U8_URL' || type == 'M3U8_LOCAL') {
      final rows = database.query(
        'SELECT m3u8Path FROM Account WHERE id = ? LIMIT 1',
        [int.tryParse(accountId.trim()) ?? -1],
      );
      if (rows.isEmpty) return const [];
      final entries = await m3uParser.parseChannels('${rows.single['m3u8Path'] ?? ''}');
      final prefix = 'live:$accountId:';
      final selected = categoryId.startsWith(prefix)
          ? categoryId.substring(prefix.length)
          : categoryId;
      final all = selected.trim().toLowerCase() == 'all';
      final parsed = <Map<String, Object?>>[];
      for (final entry in entries) {
        final source = '${entry.sourceUrl ?? ''}';
        if (source.isEmpty || (!all && entry.groupTitle != selected)) continue;
        final identity = '${entry.id ?? ''}'.trim();
        final id = identity.isNotEmpty
            ? identity
            : md5.convert(utf8.encode('${entry.title ?? ''}\n$source')).toString();
        final extra = entry.metadata == null || entry.metadata!.isEmpty
            ? ''
            : jsonEncode({'m3u': entry.metadata});
        parsed.add({
          'channelId': id,
          'categoryId': entry.groupTitle,
          'name': entry.title?.trim().isNotEmpty == true ? entry.title!.trim() : source,
          'number': entry.metadata?['tvg-chno'] ?? '',
          'cmd': source,
          'logo': entry.logo ?? '',
          'extraJson': extra,
          'drmType': entry.drmType ?? '',
          'drmLicenseUrl': entry.drmLicenseUrl ?? '',
          'clearKeysJson': entry.clearKeys == null ? '' : jsonEncode(entry.clearKeys),
          'inputstreamaddon': entry.inputStreamAddon ?? '',
          'manifestType': entry.manifestType ?? '',
        });
      }
      rememberM3uCommands?.call(accountId, parsed);
      return [
        for (final channel in parsed)
          {
            'dbId': channel['channelId'],
            'channelId': channel['channelId'],
            'categoryId': channel['categoryId'],
            'name': channel['name'],
            'number': channel['number'],
            'cmd': '',
            'cmd_1': '',
            'cmd_2': '',
            'cmd_3': '',
            'logo': channel['logo'],
            'censored': 0,
            'status': 0,
            'hd': 0,
            'watched': false,
            'extraJson': channel['extraJson'],
            'drmType': channel['drmType'],
            'drmLicenseUrl': channel['drmLicenseUrl'],
            'clearKeysJson': channel['clearKeysJson'],
            'inputstreamaddon': channel['inputstreamaddon'],
            'manifestType': channel['manifestType'],
          },
      ];
    }
    final channels = type == 'XTREME_API'
        ? [
            for (final channel in await xtreme.loadChannels(
              accountId,
              categoryId: categoryId,
              action: _action(normalizedMode)!,
            ))
              {
                'channelId': channel.channelId,
                'categoryId': channel.categoryId ?? '',
                'name': channel.name,
                'number': '',
                'cmd': '',
                'logo': channel.logo,
                'extraJson': channel.extraJson,
              },
          ]
        : await stalker.loadChannels(
            accountId: accountId,
            categoryId: categoryId,
            mode: normalizedMode,
          );
    if (type == 'STALKER_PORTAL') {
      rememberStalkerCommands?.call(accountId, channels);
    }
    return [
      for (final channel in channels)
        {
          'dbId': channel['channelId'],
          'channelId': channel['channelId'],
          'categoryId': channel['categoryId'],
          'name': channel['name'],
          'number': channel['number'],
          // Player requests resolve the URL from account/channel IDs. Keeping
          // this blank avoids copying provider credentials into the response.
          'cmd': '',
          'cmd_1': '',
          'cmd_2': '',
          'cmd_3': '',
          'logo': channel['logo'],
          'censored': 0,
          'status': 0,
          'hd': 0,
          'watched': false,
          'extraJson': channel['extraJson'],
        },
    ];
  }

  Future<Map<String, Object?>?> loadApiChannels({
    required String accountId,
    required String categoryId,
    required String mode,
    required int page,
    required int pageSize,
    required int apiOffset,
  }) async {
    final channels = await loadLegacyChannels(
      accountId: accountId,
      categoryId: categoryId,
      mode: mode,
    );
    if (channels == null) return null;
    final offset = apiOffset > 0 ? apiOffset : (page - 1) * pageSize;
    final end = (offset + pageSize).clamp(0, channels.length);
    final items = offset >= channels.length
        ? const <Map<String, Object?>>[]
        : channels.sublist(offset, end);
    return {
      'items': [
        for (final item in items)
          {
            'dbId': item['dbId'],
            'playbackId': item['channelId'],
            'name': item['name'],
            'number': item['number'],
            'logo': item['logo'],
            'description': '',
            'playable': true,
            'isBookmarked': false,
            'bookmarkId': '',
            'watchingNow': false,
            'watchingActionId': '',
            'watched': false,
          },
      ],
      'nextPage': page + 1,
      'hasMore': end < channels.length,
      'apiOffset': end,
    };
  }

  AccountAction? _action(String mode) => switch (mode.trim().toLowerCase()) {
    'itv' => AccountAction.itv,
    'vod' => AccountAction.vod,
    'series' => AccountAction.series,
    _ => null,
  };

  List<String> _m3uGroups(List<M3uPlaylistEntry> entries) {
    final groups = <String>{};
    for (final entry in entries) {
      final group = entry.groupTitle.trim();
      if (group.isNotEmpty && group.toLowerCase() != 'all') groups.add(group);
    }
    return groups.length > 1 ? groups.toList(growable: false) : const [];
  }
}
