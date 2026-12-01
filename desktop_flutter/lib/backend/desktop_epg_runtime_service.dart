import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'epg_guide.dart';
import 'epg_time_parser.dart';
import 'player_epg.dart';
import 'sqlite_database.dart';
import 'desktop_stalker_cache_reload_service.dart';
import 'xtreme_catalogue.dart';

/// Live, account-scoped EPG endpoints used by the legacy web client and
/// Desktop API. It deliberately keeps guide data out of catalogue rows/cache.
class DesktopEpgRuntimeService {
  DesktopEpgRuntimeService({
    required this.database,
    http.Client? providerClient,
    DesktopStalkerCacheReloadService? stalker,
  }) : _catalogue = const XtremeCatalogue(),
       _stalker = stalker ?? DesktopStalkerCacheReloadService(
         database: database,
         client: providerClient,
       );

  final SqliteDatabase database;
  final XtremeCatalogue _catalogue;
  final DesktopStalkerCacheReloadService _stalker;

  Future<Response> player(Request request) async {
    if (request.method.toUpperCase() != 'GET') {
      return Response(405, headers: const {'Allow': 'GET'});
    }
    final query = request.requestedUri.queryParameters;
    return _playerResponse(
      accountId: query['accountId'],
      channelId: query['channelId'],
      categoryId: query['categoryId'],
      bookmarkId: query['bookmarkId'],
      providerChannelId: query['providerChannelId'],
      channelName: query['channelName'],
      epgId: query['epgId'],
      details: query['details'] == '1',
      limit: query['limit'],
    );
  }

  Future<Response> playerResponse({
    String? accountId,
    String? channelId,
    String? categoryId,
    String? bookmarkId,
    String? providerChannelId,
    String? channelName,
    String? epgId,
    bool details = false,
    String? limit,
  }) => _playerResponse(
    accountId: accountId,
    channelId: channelId,
    categoryId: categoryId,
    bookmarkId: bookmarkId,
    providerChannelId: providerChannelId,
    channelName: channelName,
    epgId: epgId,
    details: details,
    limit: limit,
  );

  Future<Response> _playerResponse({
    String? accountId,
    String? channelId,
    String? categoryId,
    String? bookmarkId,
    String? providerChannelId,
    String? channelName,
    String? epgId,
    required bool details,
    String? limit,
  }) async {
    final service = _playerService();
    final result = await service.lookupGuide((
      accountId: accountId,
      channelId: channelId,
      categoryId: categoryId,
      bookmarkId: bookmarkId,
      providerChannelId: providerChannelId,
      channelName: channelName,
      epgId: epgId,
    ));
    final summary = result.summary;
    final json = <String, Object?>{
      'channelName': summary.channelName,
      'guideStatus': summary.guideStatus,
      'now': _programmeJson(summary.now),
      'next': _programmeJson(summary.next),
    };
    if (details) {
      var boundedLimit = int.tryParse(limit ?? '') ?? 100;
      boundedLimit = boundedLimit.clamp(1, 100);
      json['programmes'] = [
        for (final programme in result.programmes.take(boundedLimit))
          _programmeJson(programme),
      ];
    }
    return _jsonResponse(json, noStore: true);
  }

  Future<Response> live(Request request) async {
    if (request.method.toUpperCase() != 'GET') {
      return Response(405, headers: const {'Allow': 'GET'});
    }
    final settings = _settings();
    if (!settings.enabled) return _jsonResponse(const [], noStore: true);
    final query = request.requestedUri.queryParameters;
    final accountId = query['accountId']?.trim() ?? '';
    final ids = (query['visibleIds'] ?? '')
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    final rows = accountId.isEmpty
        ? _bookmarkRows(ids)
        : _channelRows(accountId, ids);
    return _jsonResponse(rows, noStore: true);
  }

  PlayerEpgApplicationService _playerService() {
    final applicationEpg = EpgApplicationService(
      readSettings: _settings,
      now: DateTime.now,
      nativeSchedule: (account, channel) async {
        final native = NativeEpgSchedule(
          isEnabled: () => _settings().enabled,
          now: DateTime.now,
          fetchStalker: (account, channel) => _stalker.fetchEpgPayloads(
            accountId: account.dbId ?? '',
            channelId: channel.channelId,
          ),
          fetchXtream: (account, action, channelId) async {
            final client = http.Client();
            try {
              return await _catalogue.fetchEpg(
                account,
                action,
                channelId,
                client,
              );
            } finally {
              client.close();
            }
          },
        );
        return native.schedule(account, channel);
      },
    );
    return PlayerEpgApplicationService(
      isEnabled: () => _settings().enabled,
      nativeSchedule: applicationEpg.schedule,
      nowMilliseconds: () => DateTime.now().millisecondsSinceEpoch,
      accountByDatabaseId: _accountLookup,
      channelByDatabaseIds: _channelByDatabaseIds,
      providerChannelById: _providerChannelById,
      bookmarkResolver: _bookmarkResolver,
      categoryBelongsToAccount: _categoryBelongsToAccount,
    );
  }

  EpgSettings _settings() {
    final rows = database.query('SELECT epgEnabled FROM Configuration LIMIT 1');
    return (
      enabled: rows.isNotEmpty && _boolean(rows.single['epgEnabled']),
      globalSource: '',
      legacyPlaybackOnly: true,
    );
  }

  Future<Account?> _accountLookup(String databaseId) async =>
      _findAccountById(databaseId);

  Account? _findAccountById(String databaseId) {
    final id = int.tryParse(databaseId.trim());
    if (id == null || id <= 0) return null;
    final rows = database.query('SELECT * FROM Account WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return _account(rows.single);
  }

  Account _account(Map<String, Object?> row) {
    final id = '${row['id'] ?? ''}';
    final info = database.query(
      'SELECT profileJson FROM AccountInfo WHERE accountId = ? LIMIT 1',
      [id],
    );
    final profile = info.isEmpty
        ? const <String, Object?>{}
        : _object(info.single['profileJson']);
    final type = '${row['type'] ?? ''}';
    final providerSettings = <String, Object?>{
      'type': type,
      'url': _text(row['url']),
      'm3u8Path': _text(row['m3u8Path']),
      'epg': _text(row['epg']),
      'username': _text(row['username']),
      'password': _text(row['password']),
      'timezone': _text(row['timezone']),
      'token': profile['token'] ?? profile['auth_token'],
      'macAddress': _text(row['macAddress']),
      'serialNumber': _text(row['serialNumber']),
      'deviceId1': _text(row['deviceId1']),
      'deviceId2': _text(row['deviceId2']),
      'signature': _text(row['signature']),
    };
    return Account(
      accountName: _text(row['accountName']),
      dbId: id,
      token: providerSettings['token']?.toString(),
      portalUrl: _text(row['url']),
      action: AccountAction.itv,
      cacheEnabled: _boolean(row['cacheEnabled'], fallback: true),
      providerSettings: providerSettings,
    );
  }

  Future<CatalogueChannel?> _channelByDatabaseIds(
    String accountId,
    String channelDatabaseId,
    String categoryDatabaseId,
  ) async {
    final rows = database.query(
      'SELECT c.* FROM Channel c JOIN Category g ON g.id = c.categoryId '
      'WHERE c.id = ? AND g.id = ? AND g.accountId = ? LIMIT 1',
      [
        int.tryParse(channelDatabaseId) ?? -1,
        int.tryParse(categoryDatabaseId) ?? -1,
        accountId,
      ],
    );
    return rows.isEmpty ? null : _channel(rows.single);
  }

  Future<CatalogueChannel?> _providerChannelById(
    String accountId,
    String providerChannelId,
  ) async {
    final rows = database.query(
      'SELECT c.* FROM Channel c JOIN Category g ON g.id = c.categoryId '
      'WHERE c.channelId = ? AND g.accountId = ? ORDER BY c.id LIMIT 1',
      [providerChannelId, accountId],
    );
    return rows.isEmpty ? null : _channel(rows.single);
  }

  CatalogueChannel _channel(Map<String, Object?> row) => CatalogueChannel(
    channelId: _text(row['channelId']),
    dbId: _text(row['id']),
    categoryId: _text(row['categoryId']),
    name: _text(row['name']),
    number: _text(row['number']),
    command: _text(row['cmd']),
    logo: _text(row['logo']),
    extraJson: _text(row['extraJson']),
  );

  bool _categoryBelongsToAccount(String accountId, String categoryDatabaseId) =>
      database.query(
        'SELECT 1 FROM Category WHERE id = ? AND accountId = ? LIMIT 1',
        [int.tryParse(categoryDatabaseId) ?? -1, accountId],
      ).isNotEmpty;

  Future<(Account, CatalogueChannel)?> _bookmarkResolver(
    String bookmarkId,
  ) async {
    final rows = database.query(
      'SELECT b.*, a.id AS ownerId, a.accountName AS ownerName, '
      'a.type AS ownerType, a.url AS ownerUrl, a.m3u8Path AS ownerM3u8, '
      'a.epg AS ownerEpg, a.username AS ownerUsername, '
      'a.password AS ownerPassword, a.timezone AS ownerTimezone, '
      'a.cacheEnabled AS ownerCache FROM Bookmark b '
      'LEFT JOIN Account a ON a.accountName = b.accountName '
      'WHERE b.id = ? LIMIT 1',
      [int.tryParse(bookmarkId) ?? -1],
    );
    if (rows.isEmpty || rows.single['ownerId'] == null) return null;
    final row = rows.single;
    final action = _text(row['accountAction']).toLowerCase();
    if (action.isNotEmpty && action != 'itv') return null;
    final account = _account({
      'id': row['ownerId'],
      'accountName': row['ownerName'],
      'type': row['ownerType'],
      'url': row['ownerUrl'],
      'm3u8Path': row['ownerM3u8'],
      'epg': row['ownerEpg'],
      'username': row['ownerUsername'],
      'password': row['ownerPassword'],
      'timezone': row['ownerTimezone'],
      'cacheEnabled': row['ownerCache'],
    });
    final snapshot = _object(row['channelJson']);
    final channel = CatalogueChannel(
      channelId: _text(row['channelId']),
      dbId: _text(row['id']),
      categoryId: _text(row['categoryId']),
      name: _text(snapshot['name']).isNotEmpty
          ? _text(snapshot['name'])
          : _text(row['channelName']),
      command: _text(snapshot['cmd'] ?? row['cmd']),
      logo: _text(snapshot['logo'] ?? row['logo']),
      extraJson: _text(snapshot['extraJson']),
    );
    return (account, channel);
  }

  List<Map<String, Object?>> _channelRows(String accountId, Set<String> ids) {
    final account = _findAccountById(accountId);
    if (account == null) return const [];
    final channels = database.query(
      'SELECT c.* FROM Channel c JOIN Category g ON g.id = c.categoryId '
      'WHERE g.accountId = ? AND lower(g.accountType) = ? ORDER BY c.id',
      [accountId, 'itv'],
    );
    final rows = <Map<String, Object?>>[];
    for (final channelRow in channels) {
      final channel = _channel(channelRow);
      if (ids.isNotEmpty && !ids.contains(channel.dbId)) continue;
      rows.add(
        _liveRow(
          accountId: account.dbId ?? accountId,
          accountName: account.accountName,
          channel: channel,
          native: _isNative(account),
        ),
      );
      if (ids.isNotEmpty && rows.length == 32) break;
    }
    return rows;
  }

  List<Map<String, Object?>> _bookmarkRows(Set<String> ids) {
    final rows = database.query('SELECT * FROM Bookmark ORDER BY id');
    final result = <Map<String, Object?>>[];
    final seen = <String>{};
    for (final row in rows) {
      if (_text(row['accountAction']).isNotEmpty &&
          _text(row['accountAction']).toLowerCase() != 'itv') {
        continue;
      }
      final ownerRows = database.query(
        'SELECT * FROM Account WHERE accountName = ? LIMIT 1',
        [_text(row['accountName'])],
      );
      if (ownerRows.isEmpty) continue;
      final account = _account(ownerRows.single);
      final cachedRows = database.query(
        'SELECT c.* FROM Channel c JOIN Category g ON g.id = c.categoryId '
        'WHERE c.channelId = ? AND g.accountId = ? ORDER BY c.id LIMIT 1',
        [_text(row['channelId']), account.dbId ?? ''],
      );
      final channel = cachedRows.isEmpty
          ? _bookmarkChannel(row)
          : _channel(cachedRows.single);
      final key = '${account.dbId}|${channel.channelId}';
      if (!seen.add(key)) continue;
      final bookmarkId = _text(row['id']);
      if (ids.isNotEmpty &&
          !ids.contains(bookmarkId) &&
          !ids.contains(channel.dbId)) {
        continue;
      }
      result.add(
        _liveRow(
          accountId: account.dbId ?? '',
          accountName: account.accountName,
          bookmarkId: bookmarkId,
          channel: channel,
          native: _isNative(account),
        ),
      );
      if (ids.isNotEmpty && result.length == 32) break;
    }
    return result;
  }

  CatalogueChannel _bookmarkChannel(Map<String, Object?> row) {
    final snapshot = _object(row['channelJson']);
    return CatalogueChannel(
      channelId: _text(row['channelId']),
      dbId: '',
      categoryId: _text(row['categoryId']),
      name: _text(snapshot['name']).isNotEmpty
          ? _text(snapshot['name'])
          : _text(row['channelName']),
      number: _text(snapshot['number']),
      command: _text(snapshot['cmd'] ?? row['cmd']),
      logo: _text(snapshot['logo'] ?? row['logo']),
      extraJson: _text(snapshot['extraJson']),
    );
  }

  Map<String, Object?> _liveRow({
    required String accountId,
    required String accountName,
    required CatalogueChannel channel,
    required bool native,
    String bookmarkId = '',
  }) => {
    'accountId': accountId,
    'accountName': accountName,
    'nativePending': false,
    'nativeProvider': native,
    'bookmarkId': bookmarkId,
    'channel': {
      'dbId': channel.dbId,
      'channelId': channel.channelId,
      'categoryId': channel.categoryId,
      'name': channel.name,
      'number': channel.number,
      'cmd': channel.command,
      'logo': channel.logo,
      'extraJson': channel.extraJson,
    },
    'programmes': const <Object?>[],
  };

  bool _isNative(Account account) =>
      account.providerSettings['type'] == 'XTREME_API' ||
      account.providerSettings['type'] == 'STALKER_PORTAL';

  Map<String, Object?> _object(Object? raw) {
    try {
      final decoded = jsonDecode(raw?.toString() ?? '');
      return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
    } on Object {
      return const {};
    }
  }

  String _text(Object? value) => value?.toString() ?? '';

  bool _boolean(Object? value, {bool fallback = false}) =>
      switch (value?.toString().trim().toLowerCase()) {
        '1' || 'true' || 'yes' => true,
        '0' || 'false' || 'no' => false,
        _ => fallback,
      };

  Map<String, Object?>? _programmeJson(EpgProgramme? programme) =>
      programme == null
      ? null
      : {
          'title': programme.title,
          'description': programme.description,
          'start': programme.start,
          'stop': programme.stop,
        };

  Response _jsonResponse(Object value, {bool noStore = false}) => Response.ok(
    jsonEncode(value),
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      if (noStore) 'Cache-Control': 'no-store',
    },
  );
}
