import 'category_resolver.dart';
import 'desktop_api_category_search.dart';
import 'sqlite_database.dart';

/// Cached catalogue reads used by the local Desktop API application service.
class SqliteDesktopApiCatalogStore {
  const SqliteDesktopApiCatalogStore({required SqliteDatabase database})
    : _database = database;

  final SqliteDatabase _database;

  /// Returns null when the provider requires a live category request.
  List<Map<String, Object?>>? categories({
    required String accountId,
    required String mode,
    String search = '',
  }) {
    final accountKey = accountId.trim();
    final accountRows = _database.query(
      'SELECT id, type, cacheEnabled FROM Account WHERE id = ?',
      [int.tryParse(accountKey) ?? -1],
    );
    if (accountRows.isEmpty) return null;
    final account = accountRows.single;
    final type = '${account['type'] ?? ''}';
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      throw ArgumentError.value(mode, 'mode', 'must be itv, vod, or series');
    }
    final m3u = const {'M3U8_LOCAL', 'M3U8_URL'}.contains(type);
    if (!m3u && !_boolean(account['cacheEnabled'], defaultValue: true)) {
      return null;
    }
    if (m3u && normalizedMode != 'itv') return const [];

    final table = switch (normalizedMode) {
      'vod' => 'VodCategory',
      'series' => 'SeriesCategory',
      _ => 'Category',
    };
    final rows = _database.query(
      'SELECT id, accountId, accountType, categoryId, title, alias, activeSub '
      'FROM $table WHERE accountId = ? AND accountType = ? ORDER BY id',
      [accountKey, normalizedMode],
    );
    if (m3u &&
        !_boolean(account['cacheEnabled'], defaultValue: true) &&
        rows.isEmpty) {
      return null;
    }
    final source = [
      for (final row in rows)
        CategoryResolverCategory(
          databaseId: '${row['id'] ?? ''}',
          providerId: '${row['categoryId'] ?? ''}',
          title: '${row['title'] ?? ''}',
        ),
    ];
    final resolved = CategoryResolver().resolveCategories(
      CategoryResolverAccount(
        kind: _providerKind(type),
        cacheEnabled: _boolean(account['cacheEnabled'], defaultValue: true),
      ),
      source,
      hasCachedLiveChannels: (databaseId) =>
          _hasCachedLiveChannels(databaseId, accountKey),
    );
    final searchRows = [
      for (final category in resolved)
        DesktopApiCategorySearchRow(
          databaseId: category.databaseId,
          accountId: accountKey,
          mode: normalizedMode,
          providerId: category.providerId,
          title: category.title,
          alias: _aliasFor(category.databaseId, rows),
          activeSub: _activeSubFor(category.databaseId, rows),
        ),
    ];
    final mapped = <String, Map<String, Object?>>{
      for (var index = 0; index < rows.length; index++)
        '${rows[index]['id'] ?? ''}': {
          'dbId': '${rows[index]['id'] ?? ''}',
          'title': '${rows[index]['title'] ?? ''}',
          'alias': '${rows[index]['alias'] ?? ''}',
          'activeSub': _boolean(rows[index]['activeSub']),
        },
    };
    for (final category in resolved) {
      mapped.putIfAbsent(
        category.databaseId,
        () => {
          'dbId': category.databaseId,
          'title': category.title,
          'alias': '',
          'activeSub': false,
        },
      );
    }
    final allowed = const DesktopApiCategorySearch().search(
      rows: searchRows,
      accountId: accountKey,
      mode: normalizedMode,
      term: search,
    );
    if (search.trim().isEmpty) {
      return [for (final category in resolved) mapped[category.databaseId]!];
    }
    final matches = {for (final item in allowed) '${item['dbId']}'};
    return [
      for (final category in resolved)
        if (matches.contains(category.databaseId)) mapped[category.databaseId]!,
    ];
  }

  /// Returns the Java legacy Category DTO shape from the local cache.
  ///
  /// A null result means Java would require a live provider category request
  /// because this account has caching disabled. The caller must not treat that
  /// case as an empty catalogue.
  List<Map<String, Object?>>? legacyCategories({
    required String accountId,
    required String mode,
  }) {
    final accountKey = accountId.trim();
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      throw ArgumentError.value(mode, 'mode', 'must be itv, vod, or series');
    }
    final accountRows = _database.query(
      'SELECT id, type, cacheEnabled FROM Account WHERE id = ?',
      [int.tryParse(accountKey) ?? -1],
    );
    if (accountRows.isEmpty) return const [];
    final account = accountRows.single;
    final type = '${account['type'] ?? ''}';
    final cacheEnabled = _boolean(account['cacheEnabled'], defaultValue: true);
    final isM3u = const {'M3U8_LOCAL', 'M3U8_URL'}.contains(type);
    if (!isM3u && !cacheEnabled) return null;
    if (isM3u && normalizedMode != 'itv') return const [];

    final table = switch (normalizedMode) {
      'vod' => 'VodCategory',
      'series' => 'SeriesCategory',
      _ => 'Category',
    };
    final rows = _database.query(
      'SELECT id, accountId, accountType, categoryId, title, alias, '
      'activeSub, censored${table == 'Category' ? '' : ', extraJson'} '
      'FROM $table WHERE accountId = ? AND accountType = ? ORDER BY id',
      [accountKey, normalizedMode],
    );
    if (isM3u && !cacheEnabled && rows.isEmpty) return null;
    final source = [
      for (final row in rows)
        CategoryResolverCategory(
          databaseId: '${row['id'] ?? ''}',
          providerId: '${row['categoryId'] ?? ''}',
          title: '${row['title'] ?? ''}',
        ),
    ];
    final resolved = CategoryResolver().resolveCategories(
      CategoryResolverAccount(
        kind: _providerKind(type),
        cacheEnabled: cacheEnabled,
      ),
      source,
      hasCachedLiveChannels: (databaseId) =>
          _hasCachedLiveChannels(databaseId, accountKey),
    );
    final rowsById = {'all': <String, Object?>{}};
    for (final row in rows) {
      rowsById['${row['id'] ?? ''}'] = row;
    }
    return [
      for (final category in resolved)
        () {
          final row = rowsById[category.databaseId];
          return <String, Object?>{
            'dbId': category.databaseId,
            'accountId': row?['accountId'],
            'accountType': row?['accountType'],
            'categoryId': category.providerId,
            'title': category.title,
            'alias': row?['alias'] ?? category.title,
            'extraJson': row?['extraJson'] ?? '',
            'activeSub': _boolean(row?['activeSub']),
            'censored': row?['censored'] ?? 0,
          };
        }(),
    ];
  }

  /// Returns the Java legacy Channel DTOs for a cached ITV category.
  ///
  /// A null result signals that the requested mode or account needs provider
  /// operations that this SQLite-only store cannot perform.
  List<Map<String, Object?>>? legacyLiveChannels({
    required String accountId,
    required String categoryId,
    required String mode,
    String movieId = '',
  }) {
    final accountKey = accountId.trim();
    var normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      normalizedMode = 'itv';
    }
    final accountRows = _database.query(
      'SELECT id, cacheEnabled FROM Account WHERE id = ?',
      [int.tryParse(accountKey) ?? -1],
    );
    if (accountRows.isEmpty) return const [];
    if (normalizedMode != 'itv' || movieId.trim().isNotEmpty) return null;
    if (!_boolean(accountRows.single['cacheEnabled'], defaultValue: true)) {
      return null;
    }

    final categoryKey = categoryId.trim();
    final categoryRows = _database.query(
      'SELECT id, title FROM Category WHERE accountId = ? AND accountType = ? '
      'ORDER BY id',
      [accountKey, normalizedMode],
    );
    final isAll = categoryKey.toLowerCase() == CategoryResolver.allCategoryId;
    final selectedCategoryIds = isAll
        ? [
            for (final row in categoryRows)
              if ('${row['title'] ?? ''}'.trim().toLowerCase() != 'all')
                '${row['id']}',
          ]
        : [
            for (final row in categoryRows)
              if ('${row['id']}' == categoryKey) '${row['id']}',
          ];
    final ids = selectedCategoryIds.isEmpty && isAll
        ? [for (final row in categoryRows) '${row['id']}']
        : selectedCategoryIds;
    if (ids.isEmpty) return const [];

    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = _database.query(
      'SELECT c.* FROM Channel c JOIN Category cat ON cat.id = c.categoryId '
      'WHERE cat.accountId = ? AND cat.accountType = ? AND c.categoryId IN '
      '($placeholders) ORDER BY c.id',
      [accountKey, normalizedMode, ...ids],
    );
    final seen = <String>{};
    return [
      for (final row in rows)
        if (seen.add('${row['id']}'))
          <String, Object?>{
            'dbId': '${row['id']}',
            'channelId': '${row['channelId'] ?? ''}',
            'categoryId': '${row['categoryId'] ?? ''}',
            'name': '${row['name'] ?? ''}',
            if (row['number'] != null) 'number': row['number'],
            if (row['cmd'] != null) 'cmd': row['cmd'],
            if (row['cmd_1'] != null) 'cmd_1': row['cmd_1'],
            if (row['cmd_2'] != null) 'cmd_2': row['cmd_2'],
            if (row['cmd_3'] != null) 'cmd_3': row['cmd_3'],
            if (row['logo'] != null) 'logo': row['logo'],
            'censored': row['censored'] ?? 0,
            'status': row['status'] ?? 0,
            'hd': row['hd'] ?? 0,
            'watched': false,
            if (row['drmType'] != null) 'drmType': row['drmType'],
            if (row['drmLicenseUrl'] != null)
              'drmLicenseUrl': row['drmLicenseUrl'],
            if (row['clearKeysJson'] != null)
              'clearKeysJson': row['clearKeysJson'],
            if (row['inputstreamaddon'] != null)
              'inputstreamaddon': row['inputstreamaddon'],
            if (row['manifestType'] != null)
              'manifestType': row['manifestType'],
            if (row['extraJson'] != null) 'extraJson': row['extraJson'],
          },
    ];
  }

  /// Lists persisted live channels when Java would serve the account cache.
  /// Returns null for provider requests that still need the live API path.
  Map<String, Object?>? cachedLiveChannels({
    required String accountId,
    required String categoryDatabaseId,
    required String mode,
    required int page,
    required int pageSize,
  }) {
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      throw ArgumentError.value(mode, 'mode', 'must be itv, vod, or series');
    }
    if (page < 1) throw ArgumentError.value(page, 'page', 'must be positive');
    if (pageSize < 1 || pageSize > 200) {
      throw ArgumentError.value(pageSize, 'pageSize', 'must be 1..200');
    }
    // Series and VOD DTOs carry opaque watch-action IDs and provider metadata.
    // Keep those requests on their application services until those contracts
    // are composed locally as well.
    if (normalizedMode != 'itv') return null;

    final accountRows = _database.query(
      'SELECT id, accountName, type, cacheEnabled FROM Account WHERE id = ?',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (accountRows.isEmpty) return null;
    final account = accountRows.single;
    final accountKey = '${account['id']}';
    final accountName = '${account['accountName'] ?? ''}';
    final type = '${account['type'] ?? ''}';
    final isM3u = const {'M3U8_LOCAL', 'M3U8_URL'}.contains(type);
    if (!isM3u && !_boolean(account['cacheEnabled'], defaultValue: true)) {
      return null;
    }

    final requestedCategory = categoryDatabaseId.trim();
    final allCategories = requestedCategory == CategoryResolver.allCategoryId;
    if (!allCategories) {
      final category = _database.query(
        'SELECT id FROM Category WHERE id = ? AND accountId = ? AND accountType = ?',
        [int.tryParse(requestedCategory) ?? -1, accountKey, normalizedMode],
      );
      if (category.isEmpty) {
        if (isM3u &&
            !_boolean(account['cacheEnabled'], defaultValue: true)) {
          return null;
        }
        return _emptyPage(page);
      }
    }

    final where = allCategories
        ? 'categoryId IN (SELECT id FROM Category WHERE accountId = ? AND accountType = ?)'
        : 'categoryId = ?';
    final categoryArgs = allCategories
        ? <Object?>[accountKey, normalizedMode]
        : <Object?>[int.tryParse(requestedCategory) ?? -1];
    final total =
        _database
                .query(
                  'SELECT COUNT(*) FROM Channel WHERE $where',
                  categoryArgs,
                )
                .single
                .values
                .single
            as int;
    if (isM3u &&
        !_boolean(account['cacheEnabled'], defaultValue: true) &&
        total == 0) {
      return null;
    }
    final offset = (page - 1) * pageSize;
    final rows = offset >= total
        ? const <Map<String, Object?>>[]
        : _database.query(
            'SELECT id, channelId, name, number, logo, cmd, status, hd '
            'FROM Channel WHERE $where ORDER BY id LIMIT ? OFFSET ?',
            [...categoryArgs, pageSize, offset],
          );
    final bookmarked = <String, String>{};
    if (rows.isNotEmpty) {
      final bookmarkRows = _database.query(
        'SELECT id, channelId FROM Bookmark WHERE accountName = ? AND '
        '(accountAction IS NULL OR lower(accountAction) = ?)',
        [accountName, 'itv'],
      );
      for (final bookmark in bookmarkRows) {
        final channelId = '${bookmark['channelId'] ?? ''}';
        if (channelId.isNotEmpty) {
          bookmarked.putIfAbsent(channelId, () => '${bookmark['id'] ?? ''}');
        }
      }
    }

    final items = [
      for (final row in rows)
        () {
          final channelId = '${row['channelId'] ?? ''}';
          final bookmarkId = bookmarked[channelId] ?? '';
          final command = '${row['cmd'] ?? ''}';
          return <String, Object?>{
            'dbId': '${row['id'] ?? ''}',
            'playbackId': '',
            'name': '${row['name'] ?? ''}',
            'number': '${row['number'] ?? ''}',
            'logo': '${row['logo'] ?? ''}',
            'description': '',
            'playable': command.trim().isNotEmpty,
            'bookmarkId': bookmarkId,
            'isBookmarked': bookmarkId.isNotEmpty,
            'watchingNow': false,
            'watched': false,
            'hd': row['hd'] ?? 0,
            'status': row['status'] ?? 0,
          };
        }(),
    ];
    return {
      'items': items,
      'nextPage': page + 1,
      'hasMore': offset + rows.length < total,
      // Cached Java catalogue paging reports the provider offset unchanged at
      // zero because it slices the persisted result list locally.
      'apiOffset': 0,
    };
  }

  Map<String, Object?> _emptyPage(int page) => {
    'items': const <Map<String, Object?>>[],
    'nextPage': page + 1,
    'hasMore': false,
    'apiOffset': 0,
  };

  /// Removes selected cached rows using Java's local category row IDs while
  /// retaining provider category IDs for VOD and series child rows.
  Map<String, Object?>? removeCachedCategories({
    required String accountId,
    required String mode,
    required List<String> categoryIds,
  }) {
    final accountKey = accountId.trim();
    if (accountKey.isEmpty) {
      throw ArgumentError.value(accountId, 'accountId', 'must not be empty');
    }
    if (!const {'itv', 'vod', 'series'}.contains(mode)) {
      throw ArgumentError.value(mode, 'mode', 'must be itv, vod, or series');
    }
    if (categoryIds.isEmpty) {
      throw ArgumentError.value(
        categoryIds,
        'categoryIds',
        'must not be empty',
      );
    }
    final ids = <String>{};
    for (final rawId in categoryIds) {
      final id = rawId.trim();
      if (id.isEmpty) {
        throw ArgumentError.value(
          categoryIds,
          'categoryIds',
          'must contain non-empty strings',
        );
      }
      if (id.toLowerCase() == CategoryResolver.allCategoryId) {
        throw ArgumentError.value(id, 'categoryIds', 'All cannot be removed');
      }
      ids.add(id);
    }
    final accountRows = _database.query('SELECT id FROM Account WHERE id = ?', [
      int.tryParse(accountKey) ?? -1,
    ]);
    if (accountRows.isEmpty) return null;

    final categoryTable = switch (mode) {
      'vod' => 'VodCategory',
      'series' => 'SeriesCategory',
      _ => 'Category',
    };
    final idPlaceholders = List.filled(ids.length, '?').join(', ');
    return _database.transaction(() {
      final selected = _database.query(
        'SELECT id, categoryId FROM $categoryTable WHERE accountId = ? AND '
        'accountType = ? AND id IN ($idPlaceholders)',
        [accountKey, mode, ...ids],
      );
      if (selected.isEmpty) {
        return {
          'mode': mode,
          'requestedCategoryCount': ids.length,
          'removedCategoryCount': 0,
          'removedItemCount': 0,
        };
      }

      final rowIds = selected.map((row) => '${row['id']}').toSet().toList();
      final providerIds = selected
          .map((row) => '${row['categoryId'] ?? ''}'.trim())
          .toSet()
          .toList();
      final rowPlaceholders = List.filled(rowIds.length, '?').join(', ');
      final providerPlaceholders = List.filled(
        providerIds.length,
        '?',
      ).join(', ');
      var removedItems = 0;
      switch (mode) {
        case 'itv':
          removedItems = _database.execute(
            'DELETE FROM Channel WHERE categoryId IN ($rowPlaceholders)',
            rowIds,
          );
        case 'vod':
          removedItems = _database.execute(
            'DELETE FROM VodChannel WHERE accountId = ? AND categoryId IN '
            '($providerPlaceholders)',
            [accountKey, ...providerIds],
          );
        case 'series':
          removedItems =
              _database.execute(
                'DELETE FROM SeriesChannel WHERE accountId = ? AND categoryId '
                'IN ($providerPlaceholders)',
                [accountKey, ...providerIds],
              ) +
              _database.execute(
                'DELETE FROM SeriesEpisode WHERE accountId = ? AND categoryId '
                'IN ($providerPlaceholders)',
                [accountKey, ...providerIds],
              );
      }
      final removedCategories = _database.execute(
        'DELETE FROM $categoryTable WHERE accountId = ? AND accountType = ? '
        'AND id IN ($rowPlaceholders)',
        [accountKey, mode, ...rowIds],
      );
      return {
        'mode': mode,
        'requestedCategoryCount': ids.length,
        'removedCategoryCount': removedCategories,
        'removedItemCount': removedItems,
      };
    });
  }

  bool _hasCachedLiveChannels(String categoryDatabaseId, String accountId) {
    final result = _database
        .query(
          'SELECT COUNT(*) FROM Channel WHERE categoryId = ? AND '
          'categoryId IN (SELECT id FROM Category WHERE accountId = ?)',
          [categoryDatabaseId, accountId],
        )
        .single
        .values
        .single;
    return result is num && result > 0;
  }

  String _aliasFor(String databaseId, List<Map<String, Object?>> rows) {
    for (final row in rows) {
      if ('${row['id'] ?? ''}' == databaseId) return '${row['alias'] ?? ''}';
    }
    return '';
  }

  bool _activeSubFor(String databaseId, List<Map<String, Object?>> rows) {
    for (final row in rows) {
      if ('${row['id'] ?? ''}' == databaseId) {
        return _boolean(row['activeSub']);
      }
    }
    return false;
  }

  CategoryProviderKind _providerKind(String type) => switch (type) {
    'M3U8_LOCAL' || 'M3U8_URL' => CategoryProviderKind.m3u,
    'STALKER_PORTAL' => CategoryProviderKind.stalker,
    'XTREME_API' => CategoryProviderKind.xtream,
    _ => CategoryProviderKind.other,
  };

  bool _boolean(Object? value, {bool defaultValue = false}) {
    if (value == null) return defaultValue;
    if (value is bool) return value;
    return const {
      '1',
      'true',
      'yes',
      'on',
    }.contains('$value'.trim().toLowerCase());
  }
}
