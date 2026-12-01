import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'handshake_profile.dart';
import 'ping_stalker_portal.dart';
import 'provider_metadata.dart';
import 'sqlite_database.dart';
import 'stalker_cache_reload_engine.dart';
import 'stalker_category_paging.dart';

typedef StalkerReloadTransport = Future<http.Response> Function(
  Uri uri,
  Map<String, String> headers,
  String method,
  String? body,
);

/// Production cache refresh for Stalker Portal accounts.
///
/// Provider data is completely fetched and parsed before the existing live
/// cache is replaced. SQLite publishes the live catalogue and secondary mode
/// categories in one transaction.
class DesktopStalkerCacheReloadService {
  DesktopStalkerCacheReloadService({
    required this.database,
    StalkerReloadTransport? send,
    http.Client? client,
    this.ping = const PingStalkerPortal(),
    this.engine = const StalkerCacheReloadEngine(),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null {
    _send = send ?? _sendUsingClient;
  }

  final SqliteDatabase database;
  final PingStalkerPortal ping;
  final StalkerCacheReloadEngine engine;
  final http.Client _client;
  final bool _ownsClient;
  late final StalkerReloadTransport _send;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// Reads provider categories for a cache-disabled account without writing
  /// any provider data to SQLite.
  Future<List<Map<String, Object?>>> loadCategories(
    String accountId, {
    required String mode,
  }) async {
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      throw ArgumentError.value(mode, 'mode');
    }
    final numericId = int.tryParse(accountId.trim());
    if (numericId == null) throw ArgumentError('Account no longer exists');
    final rows = database.query(
      'SELECT id, type, url, serverPortalUrl, macAddress, httpMethod, timezone '
      'FROM Account WHERE id = ? LIMIT 1',
      [numericId],
    );
    if (rows.isEmpty || '${rows.single['type'] ?? ''}' != 'STALKER_PORTAL') {
      throw ArgumentError('Account type is not Stalker Portal');
    }
    final account = rows.single;
    final mac = '${account['macAddress'] ?? ''}'.trim();
    if (mac.isEmpty) throw StateError('Stalker account has no MAC address');
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final timezone = _value(account['timezone'], 'Europe/London');
    final apiUrl = '${account['serverPortalUrl'] ?? ''}'.trim().isNotEmpty
        ? '${account['serverPortalUrl']}'.trim()
        : await ping.ping(
            StalkerPingAccount(
              url: '${account['url'] ?? ''}',
              macAddress: mac,
              timezone: timezone,
              httpMethod: method,
            ),
            sendRequest: (url, headers, verb) async {
              final response = await _send(Uri.parse(url), headers, verb, null);
              return StalkerPingResponse(
                statusCode: response.statusCode,
                body: response.body,
              );
            },
          );
    if (apiUrl.isEmpty)
      throw StateError('Unable to resolve Stalker portal URL');
    final baseHeaders = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': apiUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    };
    final handshake = await _request(apiUrl, method, baseHeaders, {
      'type': 'stb',
      'action': 'handshake',
      'token': '',
    });
    final token = const HandshakeProfileReader().parseJasonToken(handshake);
    if (token.isEmpty) throw StateError('Stalker handshake failed');
    final body = await _request(
      apiUrl,
      method,
      {...baseHeaders, 'Authorization': 'Bearer $token'},
      {
        'type': normalizedMode,
        'action': normalizedMode == 'itv' ? 'get_genres' : 'get_categories',
      },
    );
    return _rows(body);
  }

  Future<int> reload(
    String accountId, {
    FutureOr<void> Function(String)? log,
  }) async {
    final numericId = int.tryParse(accountId.trim());
    if (numericId == null) throw ArgumentError('Account no longer exists');
    final rows = database.query(
      'SELECT id, accountName, type, url, serverPortalUrl, macAddress, '
      'serialNumber, deviceId1, deviceId2, signature, httpMethod, timezone, '
      'cacheEnabled FROM Account WHERE id = ? LIMIT 1',
      [numericId],
    );
    if (rows.isEmpty) throw ArgumentError('Account no longer exists');
    final account = rows.single;
    if ('${account['type'] ?? ''}' != 'STALKER_PORTAL') {
      throw ArgumentError('Account type is not Stalker Portal');
    }
    if (_disabled(account['cacheEnabled'])) return 0;
    final mac = '${account['macAddress'] ?? ''}'.trim();
    if (mac.isEmpty) throw StateError('Stalker account has no MAC address');
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final timezone = _value(account['timezone'], 'Europe/London');
    final apiUrl = '${account['serverPortalUrl'] ?? ''}'.trim().isNotEmpty
        ? '${account['serverPortalUrl']}'.trim()
        : await ping.ping(
            StalkerPingAccount(
              url: '${account['url'] ?? ''}',
              macAddress: mac,
              timezone: timezone,
              httpMethod: method,
            ),
            sendRequest: (url, headers, verb) async {
              final response = await _send(Uri.parse(url), headers, verb, null);
              return StalkerPingResponse(
                statusCode: response.statusCode,
                body: response.body,
              );
            },
          );
    if (apiUrl.isEmpty)
      throw StateError('Unable to resolve Stalker portal URL');

    final baseHeaders = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': apiUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    };
    final handshake = await _request(apiUrl, method, baseHeaders, {
      'type': 'stb',
      'action': 'handshake',
      'token': '',
    });
    final token = const HandshakeProfileReader().parseJasonToken(handshake);
    if (token.isEmpty) throw StateError('Stalker handshake failed');
    final headers = {...baseHeaders, 'Authorization': 'Bearer $token'};

    Future<String> request(Map<String, String> parameters) async =>
        _request(apiUrl, method, headers, parameters);

    final existing = _existingSnapshot(accountId);
    final snapshot = await engine.reload(
      fetchGenres: () async {
        try {
          return _rows(await request({'type': 'itv', 'action': 'get_genres'}));
        } on Object catch (error) {
          await log?.call(
            'Stalker get_genres failed; attempting catalogue fallback: $error',
          );
          return const [];
        }
      },
      fetchBulk: (parameters) async {
        try {
          final body = await request(parameters);
          return StalkerBulkHttpResult(
            statusCode: body.isEmpty
                ? HttpStatus.serviceUnavailable
                : HttpStatus.ok,
            body: body,
          );
        } on Object catch (error) {
          await log?.call('Stalker get_all_channels failed: $error');
          return StalkerBulkHttpResult(
            statusCode: -1,
            body: '',
            transportError: '$error',
          );
        }
      },
      fetchCategoryPage: ({required categoryId, required page}) async {
        final body = await request({
          'type': 'itv',
          'action': 'get_ordered_list',
          'genre': categoryId,
          'force_ch_link_check': '',
          'fav': '0',
          'sortby': 'added',
          'hd': '1',
          'p': '$page',
          'per_page': '999',
          'max_count': '0',
        });
        final payload = _payload(body);
        return {
          'data': payload['data'] ?? const <Object?>[],
          'total_items': payload['total_items'],
          'max_page_items': payload['max_page_items'],
        };
      },
      fetchOtherModeCategories: (action) async {
        try {
          return _rows(
            await request({'type': action, 'action': 'get_categories'}),
          );
        } on Object catch (error) {
          await log?.call(
            '$action category request failed; keeping previous categories: $error',
          );
          return _existingModeCategories(accountId, action);
        }
      },
      existing: existing,
    );

    if (!snapshot.cacheReplaced) {
      throw StateError(
        'Stalker catalogue fetch failed; keeping existing cache',
      );
    }
    _saveSnapshot(accountId, snapshot);
    await log?.call('Found Categories ${snapshot.categories.length}');
    await log?.call('Found Channels ${snapshot.channels.length}');
    return snapshot.channels.length;
  }

  Future<List<Map<String, Object?>>> reloadSeriesEpisodes({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) async {
    final numericId = int.tryParse(accountId.trim());
    if (numericId == null || seriesId.trim().isEmpty) return const [];
    final rows = database.query(
      'SELECT id, type, url, serverPortalUrl, macAddress, httpMethod, timezone, '
      'cacheEnabled FROM Account WHERE id = ? LIMIT 1',
      [numericId],
    );
    if (rows.isEmpty || '${rows.single['type'] ?? ''}' != 'STALKER_PORTAL') {
      throw StateError('Stalker account not found');
    }
    final account = rows.single;
    final mac = '${account['macAddress'] ?? ''}'.trim();
    if (mac.isEmpty) throw StateError('Stalker account has no MAC address');
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final timezone = _value(account['timezone'], 'Europe/London');
    final apiUrl = '${account['serverPortalUrl'] ?? ''}'.trim().isNotEmpty
        ? '${account['serverPortalUrl']}'.trim()
        : await ping.ping(
            StalkerPingAccount(
              url: '${account['url'] ?? ''}',
              macAddress: mac,
              timezone: timezone,
              httpMethod: method,
            ),
            sendRequest: (url, headers, verb) async {
              final response = await _send(Uri.parse(url), headers, verb, null);
              return StalkerPingResponse(
                statusCode: response.statusCode,
                body: response.body,
              );
            },
          );
    if (apiUrl.isEmpty)
      throw StateError('Unable to resolve Stalker portal URL');
    final baseHeaders = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': apiUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    };
    final handshake = await _request(apiUrl, method, baseHeaders, {
      'type': 'stb',
      'action': 'handshake',
      'token': '',
    });
    final token = const HandshakeProfileReader().parseJasonToken(handshake);
    if (token.isEmpty) throw StateError('Stalker handshake failed');
    final headers = {...baseHeaders, 'Authorization': 'Bearer $token'};
    final episodes = <Map<String, Object?>>[];
    final seen = <String>{};
    var startedAt = 0;
    for (var page = 0; page < 200; page++) {
      final String body;
      try {
        body = await _request(apiUrl, method, headers, {
          'type': 'series',
          'action': 'get_ordered_list',
          'genre': categoryId,
          'force_ch_link_check': '',
          'fav': '0',
          'sortby': 'added',
          'movie_id': seriesId,
          'category': categoryId,
          'season_id': '0',
          'episode_id': '0',
          'hd': '1',
          'p': '$page',
          'per_page': '999',
          'max_count': '0',
        });
      } on Object {
        break;
      }
      final raw = _payload(body)['data'];
      if (raw is! List || raw.isEmpty) {
        if (page == 0) continue;
        break;
      }
      for (final value in raw) {
        if (value is! Map) continue;
        final row = Map<String, Object?>.from(value);
        final ids = row['series'] is List
            ? (row['series']! as List).map((id) => '$id').toList()
            : <String>[_value(row['id'], '')];
        for (final id in ids) {
          if (id.trim().isEmpty || !seen.add(id.toLowerCase())) continue;
          final name = _value(row['name'], '');
          final episodeName = row['series'] is List
              ? '$name - Episode $id'
              : name;
          final info = <String, Object?>{
            ...row,
            'tv_genre_id': row['tv_genre_id'] ?? categoryId,
          };
          episodes.add({
            'channelId': id,
            'name': episodeName,
            'cmd': _value(row['cmd'], ''),
            'logo': _firstNonBlank([
              row['screenshot_uri'],
              row['stream_icon'],
              row['cover'],
              row['movie_image'],
              row['logo'],
            ]),
            'season':
                _firstNumber(episodeName, r'\bS(\d{1,2})(?=\b|E\d+)') ?? '1',
            'episodeNum':
                _firstNumber(episodeName, r'(?:\bE|episode\s*)(\d{1,3})') ?? '',
            'description': _firstNonBlank([row['plot'], row['description']]),
            'releaseDate': _firstNonBlank([
              row['releaseDate'],
              row['release_date'],
              row['released'],
            ]),
            'rating': _value(row['rating'], ''),
            'duration': _value(row['duration'], ''),
            'extraJson': const ChannelExtraJsonCompactor().compactObject(info),
          });
        }
      }
      final pageInfo = _payload(body);
      final total = int.tryParse('${pageInfo['total_items'] ?? ''}') ?? 0;
      final pageSize = int.tryParse('${pageInfo['max_page_items'] ?? ''}') ?? 0;
      if (total > 0 && pageSize > 0 && page >= (total / pageSize).ceil() - 1) {
        break;
      }
      if (episodes.length == startedAt) break;
      startedAt = episodes.length;
    }
    if (episodes.isEmpty && !_disabled(account['cacheEnabled'])) {
      return [
        for (final row in database.query(
          'SELECT channelId, name, cmd, logo, season, episodeNum, description, '
          'releaseDate, rating, duration, extraJson FROM SeriesEpisode '
          'WHERE accountId = ? AND categoryId = ? AND seriesId = ? ORDER BY '
          'CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
          [accountId, categoryId, seriesId],
        ))
          Map<String, Object?>.from(row),
      ];
    }
    if (episodes.isEmpty) return const [];
    if (!_disabled(account['cacheEnabled'])) {
      database.transaction(() {
        database.execute(
          'DELETE FROM SeriesEpisode WHERE accountId = ? AND categoryId = ? '
          'AND seriesId = ?',
          [accountId, categoryId, seriesId],
        );
        for (final episode in episodes) {
          database.execute(
            'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, '
            'channelId, name, cmd, logo, season, episodeNum, description, '
            'releaseDate, rating, duration, extraJson, cachedAt) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              accountId,
              categoryId,
              seriesId,
              episode['channelId'],
              episode['name'],
              episode['cmd'],
              episode['logo'],
              episode['season'],
              episode['episodeNum'],
              episode['description'],
              episode['releaseDate'],
              episode['rating'],
              episode['duration'],
              episode['extraJson'],
              DateTime.now().millisecondsSinceEpoch,
            ],
          );
        }
      });
    }
    return episodes;
  }

  /// Reads a page of live Stalker channels without mutating the local cache.
  Future<List<Map<String, Object?>>> loadLiveChannels({
    required String accountId,
    required String categoryId,
  }) => loadChannels(accountId: accountId, categoryId: categoryId, mode: 'itv');

  /// Reads any Java-supported Stalker catalogue mode without persisting it.
  Future<List<Map<String, Object?>>> loadChannels({
    required String accountId,
    required String categoryId,
    required String mode,
  }) async {
    final normalizedMode = mode.trim().toLowerCase();
    if (!const {'itv', 'vod', 'series'}.contains(normalizedMode)) {
      throw ArgumentError.value(mode, 'mode');
    }
    final numericId = int.tryParse(accountId.trim());
    if (numericId == null) throw ArgumentError('Account no longer exists');
    final rows = database.query(
      'SELECT type, url, serverPortalUrl, macAddress, httpMethod, timezone '
      'FROM Account WHERE id = ? LIMIT 1',
      [numericId],
    );
    if (rows.isEmpty || '${rows.single['type'] ?? ''}' != 'STALKER_PORTAL') {
      throw ArgumentError('Account type is not Stalker Portal');
    }
    final account = rows.single;
    final mac = '${account['macAddress'] ?? ''}'.trim();
    if (mac.isEmpty) throw StateError('Stalker account has no MAC address');
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final timezone = _value(account['timezone'], 'Europe/London');
    final apiUrl = '${account['serverPortalUrl'] ?? ''}'.trim().isNotEmpty
        ? '${account['serverPortalUrl']}'.trim()
        : await ping.ping(
            StalkerPingAccount(
              url: '${account['url'] ?? ''}',
              macAddress: mac,
              timezone: timezone,
              httpMethod: method,
            ),
            sendRequest: (url, headers, verb) async {
              final response = await _send(Uri.parse(url), headers, verb, null);
              return StalkerPingResponse(
                statusCode: response.statusCode,
                body: response.body,
              );
            },
          );
    if (apiUrl.isEmpty)
      throw StateError('Unable to resolve Stalker portal URL');
    final baseHeaders = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': apiUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    };
    final handshake = await _request(apiUrl, method, baseHeaders, {
      'type': 'stb',
      'action': 'handshake',
      'token': '',
    });
    final token = const HandshakeProfileReader().parseJasonToken(handshake);
    if (token.isEmpty) throw StateError('Stalker handshake failed');
    final headers = {...baseHeaders, 'Authorization': 'Bearer $token'};
    final prefix = 'live:$accountId:';
    final genre = categoryId.startsWith(prefix)
        ? categoryId.substring(prefix.length)
        : categoryId;
    final result = <Map<String, Object?>>[];
    final seen = <String>{};
    for (var page = 0; page < 200; page++) {
      final body = await _request(apiUrl, method, headers, {
        'type': normalizedMode,
        'action': 'get_ordered_list',
        'genre': genre.toLowerCase() == 'all' ? '' : genre,
        'force_ch_link_check': '',
        'fav': '0',
        'sortby': 'added',
        if (normalizedMode == 'series') ...{
          'movie_id': '0',
          'category': genre,
          'season_id': '0',
          'episode_id': '0',
        },
        'hd': '1',
        'p': '$page',
        'per_page': '999',
        'max_count': '0',
      });
      final payload = _payload(body);
      final data = payload['data'];
      if (data is! List || data.isEmpty) break;
      for (final value in data) {
        if (value is! Map) continue;
        final row = Map<String, Object?>.from(value);
        final parentId = _value(row['id'], '').trim();
        if (parentId.isEmpty) continue;
        final seriesIds = normalizedMode == 'series' && row['series'] is List
            ? (row['series']! as List).map((value) => '$value').toList()
            : const <String>[];
        final channelRows = seriesIds.isEmpty
            ? [row]
            : [
                for (final episodeId in seriesIds)
                  <String, Object?>{
                    ...row,
                    'id': episodeId,
                    'name': '${_value(row['name'], '')} - Episode $episodeId',
                    'number': parentId,
                  },
              ];
        for (final channel in channelRows) {
          final id = _value(channel['id'], '').trim();
          if (id.isEmpty || !seen.add(id)) continue;
          final extra = <String, Object?>{...channel};
          extra.remove('cmd');
          result.add({
            'dbId': id,
            'channelId': id,
            'categoryId': _value(channel['tv_genre_id'], genre),
            'name': _value(channel['name'], ''),
            'number': _value(channel['number'], ''),
            // Kept only in the in-process resolver callback; the HTTP DTO
            // strips this command before it leaves the backend.
            'cmd': _value(channel['cmd'], ''),
            'cmd_1': '',
            'cmd_2': '',
            'cmd_3': '',
            'logo': _firstNonBlank([channel['logo'], channel['stream_icon']]),
            'censored': 0,
            'status': 0,
            'hd': 0,
            'watched': false,
            'extraJson': const ChannelExtraJsonCompactor().compactObject(extra),
          });
        }
      }
      final total = int.tryParse('${payload['total_items'] ?? ''}') ?? 0;
      final pageSize = int.tryParse('${payload['max_page_items'] ?? ''}') ?? 0;
      if (total > 0 && pageSize > 0 && page >= (total / pageSize).ceil() - 1) {
        break;
      }
    }
    return result;
  }

  /// Fetches live native guide payloads in Java's action order. No guide data
  /// or session token is persisted.
  Future<List<String>> fetchEpgPayloads({
    required String accountId,
    required String channelId,
  }) async {
    final numericId = int.tryParse(accountId.trim());
    if (numericId == null || channelId.trim().isEmpty) return const [];
    final rows = database.query(
      'SELECT type, url, serverPortalUrl, macAddress, httpMethod, timezone '
      'FROM Account WHERE id = ? LIMIT 1',
      [numericId],
    );
    if (rows.isEmpty || '${rows.single['type'] ?? ''}' != 'STALKER_PORTAL') {
      return const [];
    }
    final account = rows.single;
    final mac = '${account['macAddress'] ?? ''}'.trim();
    if (mac.isEmpty) return const [];
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final apiUrl = '${account['serverPortalUrl'] ?? ''}'.trim().isNotEmpty
        ? '${account['serverPortalUrl']}'.trim()
        : await ping.ping(
            StalkerPingAccount(
              url: '${account['url'] ?? ''}',
              macAddress: mac,
              timezone: 'UTC',
              httpMethod: method,
            ),
            sendRequest: (url, headers, verb) async {
              final response = await _send(Uri.parse(url), headers, verb, null);
              return StalkerPingResponse(
                statusCode: response.statusCode,
                body: response.body,
              );
            },
          );
    if (apiUrl.isEmpty) return const [];
    final baseHeaders = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': apiUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=UTC;',
    };
    final handshake = await _request(apiUrl, method, baseHeaders, {
      'type': 'stb',
      'action': 'handshake',
      'token': '',
    });
    final token = const HandshakeProfileReader().parseJasonToken(handshake);
    if (token.isEmpty) return const [];
    final headers = {...baseHeaders, 'Authorization': 'Bearer $token'};
    final payloads = <String>[];
    for (final action in const ['get_short_epg', 'get_epg_info']) {
      try {
        payloads.add(
          await _request(apiUrl, method, headers, {
            'type': 'itv',
            'action': action,
            'ch_id': channelId,
            'period': '24',
            'size': '100',
          }),
        );
      } on Object {
        payloads.add('');
      }
    }
    return payloads;
  }

  String _firstNonBlank(List<Object?> values) {
    for (final value in values) {
      final text = '${value ?? ''}'.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  String? _firstNumber(String value, String pattern) =>
      RegExp(pattern, caseSensitive: false).firstMatch(value)?.group(1);

  Future<String> _request(
    String baseUrl,
    String method,
    Map<String, String> headers,
    Map<String, String> parameters,
  ) async {
    final uri = Uri.parse(baseUrl);
    final query = {
      ...uri.queryParameters,
      ...parameters,
      'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
    };
    final target = method == 'POST' ? uri : uri.replace(queryParameters: query);
    final response = await _send(
      target,
      method == 'POST'
          ? {...headers, 'Content-Type': 'application/x-www-form-urlencoded'}
          : headers,
      method,
      method == 'POST' ? _form(query) : null,
    ).timeout(const Duration(minutes: 3));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Stalker request failed with HTTP ${response.statusCode}',
      );
    }
    return response.body;
  }

  Map<String, Object?> _payload(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map)
      throw const FormatException('Invalid Stalker response');
    final js = decoded['js'];
    if (js is Map) return Map<String, Object?>.from(js);
    return Map<String, Object?>.from(decoded);
  }

  List<Map<String, Object?>> _rows(String body) {
    if (body.trim().isEmpty) return const [];
    final payload = _payload(body);
    final data = payload['data'];
    if (data is! List) return const [];
    return [
      for (final row in data)
        if (row is Map) Map<String, Object?>.from(row),
    ];
  }

  StalkerCacheSnapshot _existingSnapshot(String accountId) {
    final categories = database.query(
      'SELECT id, categoryId, title FROM Category '
      'WHERE accountId = ? AND accountType = ? ORDER BY id',
      [accountId, 'itv'],
    );
    final channels = database.query(
      'SELECT c.channelId, c.name, ca.categoryId FROM Channel c '
      'JOIN Category ca ON ca.id = c.categoryId '
      'WHERE ca.accountId = ? AND ca.accountType = ? ORDER BY c.id',
      [accountId, 'itv'],
    );
    return StalkerCacheSnapshot(
      categoryTitles: [for (final row in categories) '${row['title'] ?? ''}'],
      channels: [
        for (final row in channels)
          StalkerChannel(
            id: '${row['channelId'] ?? ''}',
            name: '${row['name'] ?? ''}',
            categoryId: '${row['categoryId'] ?? ''}',
          ),
      ],
    );
  }

  List<Map<String, Object?>> _existingModeCategories(
    String accountId,
    String action,
  ) {
    final table = action == 'vod' ? 'VodCategory' : 'SeriesCategory';
    return [
      for (final row in database.query(
        'SELECT categoryId AS id, title, alias, extraJson FROM $table '
        'WHERE accountId = ? ORDER BY id',
        [accountId],
      ))
        Map<String, Object?>.from(row),
    ];
  }

  void _saveSnapshot(String accountId, StalkerCacheReloadSnapshot snapshot) {
    database.transaction(() {
      final old = database.query(
        'SELECT id FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      for (final row in old) {
        database.execute('DELETE FROM Channel WHERE categoryId = ?', [
          row['id'],
        ]);
      }
      database.execute(
        'DELETE FROM Category WHERE accountId = ? AND accountType = ?',
        [accountId, 'itv'],
      );
      final localIds = <String, String>{};
      for (final category in snapshot.categories) {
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
        localIds[category.categoryId] = database.lastInsertRowId.toString();
      }
      for (final channel in snapshot.channels) {
        final categoryId = localIds[channel.categoryId];
        if (categoryId == null) continue;
        database.execute(
          'INSERT INTO Channel (channelId, categoryId, name, number, cmd, logo, censored, status, hd, extraJson) '
          'VALUES (?, ?, ?, ?, ?, ?, 0, 0, 0, ?)',
          [
            channel.channelId,
            categoryId,
            channel.name,
            channel.number,
            channel.command,
            channel.logo,
            channel.extraJson,
          ],
        );
      }
      _replaceModeCategories(
        accountId,
        'vod',
        snapshot.otherModeCategories['vod'] ?? const [],
      );
      _replaceModeCategories(
        accountId,
        'series',
        snapshot.otherModeCategories['series'] ?? const [],
      );
    });
  }

  void _replaceModeCategories(
    String accountId,
    String action,
    List<Map<String, Object?>> categories,
  ) {
    final table = action == 'vod' ? 'VodCategory' : 'SeriesCategory';
    database.execute('DELETE FROM $table WHERE accountId = ?', [accountId]);
    for (final category in categories) {
      final id = '${category['id'] ?? category['categoryId'] ?? ''}'.trim();
      final title = '${category['title'] ?? ''}'.trim();
      if (id.isEmpty || title.isEmpty) continue;
      database.execute(
        'INSERT INTO $table (categoryId, accountId, accountType, title, alias, url, activeSub, censored, extraJson, cachedAt) '
        'VALUES (?, ?, ?, ?, ?, ?, 1, 0, ?, ?)',
        [
          id,
          accountId,
          'STALKER_PORTAL',
          title,
          '${category['alias'] ?? title}',
          '',
          jsonEncode(category),
          DateTime.now().millisecondsSinceEpoch,
        ],
      );
    }
  }

  bool _disabled(Object? value) =>
      value == false ||
      value == 0 ||
      value == '0' ||
      '$value'.toLowerCase() == 'false';

  String _value(Object? value, String fallback) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  String _form(Map<String, String> values) => values.entries
      .map(
        (entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
      )
      .join('&');

  Future<http.Response> _sendUsingClient(
    Uri uri,
    Map<String, String> headers,
    String method,
    String? body,
  ) async {
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = body;
    return http.Response.fromStream(await _client.send(request));
  }

  static const _userAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 '
      '(KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';
}
