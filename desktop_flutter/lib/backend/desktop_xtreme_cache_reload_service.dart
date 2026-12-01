import 'dart:async';

import 'package:http/http.dart' as http;

import 'account_media_context.dart';
import 'sqlite_database.dart';
import 'xtreme_catalogue.dart';
import 'xtreme_credentials.dart';

/// Reloads an Xtream account using its configured credential set and publishes
/// a complete live catalogue atomically. A failed or empty provider response
/// leaves the prior live cache in place.
class DesktopXtremeCacheReloadService {
  DesktopXtremeCacheReloadService({
    required this.database,
    http.Client? client,
    this.catalogue = const XtremeCatalogue(),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final SqliteDatabase database;
  final XtremeCatalogue catalogue;
  final http.Client _client;
  final bool _ownsClient;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// Reads provider categories without writing to the local cache.
  Future<List<XtremeCategory>> loadCategories(
    String accountId, {
    AccountAction action = AccountAction.itv,
  }) async {
    final rows = database.query(
      'SELECT id, accountName, type, url, m3u8Path, username, password, '
      'xtremeCredentialsJson FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final row = rows.single;
    if ('${row['type'] ?? ''}' != 'XTREME_API') {
      throw ArgumentError('Account type is not Xtream API');
    }
    final credentials = _credentials(row);
    if (credentials.isEmpty)
      throw StateError('Xtream account has no credentials');
    final account = Account(
      accountName: '${row['accountName'] ?? ''}',
      dbId: accountId,
      token: null,
      portalUrl: '${row['url'] ?? ''}',
      action: action,
      cacheEnabled: false,
      providerSettings: {
        'type': 'XTREME_API',
        'url': '${row['url'] ?? ''}',
        'm3u8Path': '${row['m3u8Path'] ?? ''}',
        'username': credentials.first.username,
        'password': credentials.first.password,
      },
    );
    return _categories(account, credentials, action);
  }

  /// Reads uncached live channels without writing provider rows to SQLite.
  Future<List<XtremeChannel>> loadLiveChannels(
    String accountId, {
    required String categoryId,
  }) => loadChannels(
    accountId,
    categoryId: categoryId,
    action: AccountAction.itv,
  );

  /// Reads live, VOD, or series catalogue rows for cache-disabled accounts.
  Future<List<XtremeChannel>> loadChannels(
    String accountId, {
    required String categoryId,
    required AccountAction action,
  }) async {
    final rows = database.query(
      'SELECT id, accountName, type, url, m3u8Path, username, password, '
      'xtremeCredentialsJson FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final row = rows.single;
    if ('${row['type'] ?? ''}' != 'XTREME_API') {
      throw ArgumentError('Account type is not Xtream API');
    }
    final credentials = _credentials(row);
    if (credentials.isEmpty)
      throw StateError('Xtream account has no credentials');
    final account = Account(
      accountName: '${row['accountName'] ?? ''}',
      dbId: accountId,
      token: null,
      portalUrl: '${row['url'] ?? ''}',
      action: action,
      cacheEnabled: false,
      providerSettings: {
        'type': 'XTREME_API',
        'url': '${row['url'] ?? ''}',
        'm3u8Path': '${row['m3u8Path'] ?? ''}',
        'username': credentials.first.username,
        'password': credentials.first.password,
      },
    );
    final trimmedCategory = categoryId.trim();
    final allCategory = trimmedCategory.toLowerCase() == 'all';
    final prefix = 'live:$accountId:';
    final providerCategory = trimmedCategory.startsWith(prefix)
        ? trimmedCategory.substring(prefix.length)
        : trimmedCategory;
    final merged = <String, XtremeChannel>{};
    for (final credential in credentials) {
      _setCredential(account, credential);
      final channels = await catalogue
          .channels(
            account,
            _client,
            categoryId: allCategory ? null : providerCategory,
          )
          .timeout(const Duration(minutes: 3));
      for (final channel in channels) {
        merged.putIfAbsent(_channelKey(channel), () => channel);
      }
    }
    return merged.values.toList(growable: false);
  }

  /// Reads provider detail metadata without writing a cache row.
  Future<Map<String, Object?>> loadDetails(
    String accountId, {
    required String id,
    required AccountAction action,
  }) async {
    if ((action != AccountAction.vod && action != AccountAction.series) ||
        id.trim().isEmpty) {
      throw ArgumentError('A VOD or series provider ID is required');
    }
    final rows = database.query(
      'SELECT id, accountName, type, url, m3u8Path, username, password, '
      'xtremeCredentialsJson FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final row = rows.single;
    if ('${row['type'] ?? ''}' != 'XTREME_API') {
      throw ArgumentError('Account type is not Xtream API');
    }
    final credentials = _credentials(row);
    if (credentials.isEmpty)
      throw StateError('Xtream account has no credentials');
    final account = Account(
      accountName: '${row['accountName'] ?? ''}',
      dbId: accountId,
      token: null,
      portalUrl: '${row['url'] ?? ''}',
      action: action,
      cacheEnabled: false,
      providerSettings: {
        'type': 'XTREME_API',
        'url': '${row['url'] ?? ''}',
        'm3u8Path': '${row['m3u8Path'] ?? ''}',
        'username': credentials.first.username,
        'password': credentials.first.password,
      },
    );
    Object? lastError;
    for (final credential in credentials) {
      _setCredential(account, credential);
      try {
        return action == AccountAction.vod
            ? await catalogue.vodInfo(account, id, _client)
            : await catalogue.seriesInfo(account, id, _client);
      } on Object catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? StateError('Xtream details are unavailable');
  }

  Future<int> reload(
    String accountId, {
    FutureOr<void> Function(String)? log,
  }) async {
    final rows = database.query(
      'SELECT id, accountName, type, url, m3u8Path, username, password, '
      'xtremeCredentialsJson, cacheEnabled FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId.trim()) ?? -1],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final row = rows.single;
    if ('${row['type'] ?? ''}' != 'XTREME_API') {
      throw ArgumentError('Account type is not Xtream API');
    }
    if (_disabled(row['cacheEnabled'])) return 0;
    final credentials = _credentials(row);
    if (credentials.isEmpty)
      throw StateError('Xtream account has no credentials');
    final account = Account(
      accountName: '${row['accountName'] ?? ''}',
      dbId: accountId,
      token: null,
      portalUrl: '${row['url'] ?? ''}',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: {
        'type': 'XTREME_API',
        'url': '${row['url'] ?? ''}',
        'm3u8Path': '${row['m3u8Path'] ?? ''}',
        'username': credentials.first.username,
        'password': credentials.first.password,
      },
    );

    final liveCategories = await _categories(
      account,
      credentials,
      AccountAction.itv,
    );
    if (liveCategories.isEmpty) {
      await log?.call('No categories found. Keeping existing cache.');
      throw StateError(
        'Xtream live category list is empty; keeping existing cache',
      );
    }
    await log?.call('Found Categories ${liveCategories.length}');

    List<XtremeChannel> channels;
    try {
      channels = await _globalChannels(account, credentials);
    } on Object catch (error) {
      await log?.call(
        'Global Xtreme channel lookup failed (${error.runtimeType}). Falling back to category fetch.',
      );
      channels = const [];
    }
    if (channels.isEmpty) {
      await log?.call(
        'Global Xtreme channel lookup returned no channels. Falling back to category fetch.',
      );
      channels = await _categoryChannels(account, credentials, liveCategories);
    }
    if (channels.isEmpty) {
      await log?.call(
        'No channels found in any category. Keeping existing cache.',
      );
      throw StateError(
        'Xtream channel catalogue is empty; keeping existing cache',
      );
    }

    final categoriesById = <String, XtremeCategory>{
      for (final category in liveCategories)
        if (category.categoryId.isNotEmpty) category.categoryId: category,
    };
    final grouped = <String, List<XtremeChannel>>{};
    final orphans = <XtremeChannel>[];
    for (final channel in _dedupeChannels(channels)) {
      final categoryId = channel.categoryId?.trim() ?? '';
      if (categoryId.isNotEmpty && categoriesById.containsKey(categoryId)) {
        (grouped[categoryId] ??= []).add(channel);
      } else {
        orphans.add(channel);
      }
    }
    if (orphans.isNotEmpty) {
      categoriesById.putIfAbsent(
        'uncategorized',
        () => (
          categoryId: 'uncategorized',
          title: 'Uncategorized',
          extraJson: '{}',
        ),
      );
      grouped['uncategorized'] = orphans;
      await log?.call(
        'Global Xtreme channel lookup returned uncategorized rows; grouping them under Uncategorized.',
      );
    }
    final persistedChannels = grouped.values.fold<int>(
      0,
      (count, value) => count + value.length,
    );
    if (persistedChannels == 0) {
      throw StateError(
        'Xtream channel catalogue has no usable rows; keeping existing cache',
      );
    }

    final secondaryCategories = <AccountAction, List<XtremeCategory>>{};
    for (final action in [AccountAction.vod, AccountAction.series]) {
      try {
        final categories = await _categories(account, credentials, action);
        secondaryCategories[action] = categories;
        await log?.call(
          'Found ${action.name.toUpperCase()} Categories ${categories.length}',
        );
      } on Object catch (error) {
        await log?.call(
          'Global ${action.name.toUpperCase()} category list failed: $error',
        );
      }
    }

    database.transaction(() {
      final old = database.query(
        'SELECT id FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      for (final category in old) {
        database.execute('DELETE FROM Channel WHERE categoryId = ?', [
          category['id'],
        ]);
      }
      database.execute(
        'DELETE FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      for (final category in categoriesById.values) {
        database.execute(
          'INSERT INTO Category (categoryId, accountId, accountType, title, alias, activeSub, censored) '
          'VALUES (?, ?, ?, ?, ?, 1, 0)',
          [
            category.categoryId,
            accountId,
            'itv',
            category.title,
            category.title,
          ],
        );
        final localId = database.lastInsertRowId.toString();
        for (final channel
            in grouped[category.categoryId] ?? const <XtremeChannel>[]) {
          database.execute(
            'INSERT INTO Channel (channelId, categoryId, name, cmd, logo, censored, status, hd, extraJson) '
            'VALUES (?, ?, ?, ?, ?, 0, 0, 0, ?)',
            [
              channel.channelId,
              localId,
              channel.name,
              channel.command,
              channel.logo,
              channel.extraJson,
            ],
          );
        }
      }
      for (final entry in secondaryCategories.entries) {
        _replaceModeCategories(accountId, entry.key, entry.value);
      }
    });
    await log?.call(
      'Found Channels $persistedChannels. Found ${orphans.length} Orphaned channels.',
    );
    return persistedChannels;
  }

  Future<List<XtremeCategory>> _categories(
    Account account,
    List<XtremeCredential> credentials,
    AccountAction action,
  ) async {
    final original = account.action;
    account.action = action;
    try {
      final merged = <String, XtremeCategory>{};
      Object? lastFailure;
      for (final credential in credentials) {
        _setCredential(account, credential);
        try {
          for (final category
              in await catalogue
                  .categoryRows(account, _client)
                  .timeout(const Duration(seconds: 90))) {
            if (category.categoryId.isNotEmpty) {
              merged.putIfAbsent(category.categoryId, () => category);
            }
          }
        } on Object catch (error) {
          lastFailure = error;
        }
      }
      if (merged.isEmpty && lastFailure != null) {
        throw StateError('Xtream category list failed: $lastFailure');
      }
      return merged.values.toList(growable: false);
    } finally {
      account.action = original;
    }
  }

  Future<List<XtremeChannel>> _globalChannels(
    Account account,
    List<XtremeCredential> credentials,
  ) async {
    final merged = <String, XtremeChannel>{};
    for (final credential in credentials) {
      _setCredential(account, credential);
      final rows = await catalogue
          .channels(account, _client)
          .timeout(const Duration(minutes: 3));
      for (final channel in rows) {
        merged.putIfAbsent(_channelKey(channel), () => channel);
      }
    }
    return merged.values.toList(growable: false);
  }

  Future<List<XtremeChannel>> _categoryChannels(
    Account account,
    List<XtremeCredential> credentials,
    List<XtremeCategory> categories,
  ) async {
    final merged = <String, XtremeChannel>{};
    for (final category in categories) {
      for (final credential in credentials) {
        _setCredential(account, credential);
        final rows = await catalogue
            .channels(account, _client, categoryId: category.categoryId)
            .timeout(const Duration(minutes: 3));
        for (final channel in rows) {
          merged.putIfAbsent(_channelKey(channel), () => channel);
        }
      }
    }
    return merged.values.toList(growable: false);
  }

  void _replaceModeCategories(
    String accountId,
    AccountAction action,
    List<XtremeCategory> categories,
  ) {
    final table = action == AccountAction.vod
        ? 'VodCategory'
        : 'SeriesCategory';
    database.execute('DELETE FROM $table WHERE accountId = ?', [accountId]);
    for (final category in categories) {
      database.execute(
        'INSERT INTO $table (categoryId, accountId, accountType, title, alias, url, activeSub, censored, extraJson, cachedAt) '
        'VALUES (?, ?, ?, ?, ?, ?, 1, 0, ?, ?)',
        [
          category.categoryId,
          accountId,
          'XTREME_API',
          category.title,
          category.title,
          '',
          category.extraJson,
          DateTime.now().millisecondsSinceEpoch,
        ],
      );
    }
  }

  List<XtremeCredential> _credentials(Map<String, Object?> row) {
    final encoded = '${row['xtremeCredentialsJson'] ?? ''}';
    final parsed = const XtremeCredentials().parse(encoded);
    if (parsed.isNotEmpty) {
      return [
        for (final credential in parsed)
          (
            username: credential.username,
            password: credential.password,
            isDefault: credential.isDefault,
          ),
      ];
    }
    final username = '${row['username'] ?? ''}'.trim();
    final password = '${row['password'] ?? ''}';
    return username.isEmpty || password.isEmpty
        ? const []
        : [(username: username, password: password, isDefault: true)];
  }

  void _setCredential(Account account, XtremeCredential credential) {
    account.providerSettings['username'] = credential.username;
    account.providerSettings['password'] = credential.password;
  }

  bool _disabled(Object? value) =>
      const {'0', 'false'}.contains('${value ?? '1'}'.toLowerCase());

  String _channelKey(XtremeChannel channel) =>
      '${channel.channelId.toLowerCase()}|${channel.name.toLowerCase()}';

  List<XtremeChannel> _dedupeChannels(List<XtremeChannel> channels) {
    final byKey = <String, XtremeChannel>{};
    for (final channel in channels) {
      byKey.putIfAbsent(_channelKey(channel), () => channel);
    }
    return byKey.values.toList(growable: false);
  }
}
