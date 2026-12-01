import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'player_json_http.dart';
import 'sqlite_database.dart';
import 'server_addressing.dart';
import 'playback_selection_store.dart';
import 'catalogue_models.dart';
import 'desktop_binge_watch_runtime_service.dart';
import 'desktop_stalker_player_service.dart';
import 'provider_playback_proxy.dart';
import 'xtreme_player_url.dart';
import 'playback_media_inspector.dart';

/// Production adapter for provider URLs, cached catalogue rows, and current
/// process Watching Now selections.
class DesktopPlayerRuntimeService {
  DesktopPlayerRuntimeService({
    required this.database,
    required this.addressing,
    required this.bingeWatch,
    required this.providerPlaybackProxy,
    required this.stalkerPlayer,
    this.mediaProbe,
  });

  final SqliteDatabase database;
  final ServerAddressing addressing;
  final DesktopBingeWatchRuntimeService bingeWatch;
  final ProviderPlaybackProxy providerPlaybackProxy;
  final DesktopStalkerPlayerService stalkerPlayer;
  final AsyncPlaybackProbeTransport? mediaProbe;
  final DesktopPlayerJsonHttpHandlers _json =
      const DesktopPlayerJsonHttpHandlers();
  final PlaybackMediaInspector _mediaInspector =
      const PlaybackMediaInspector();
  final HttpClient _mediaProbeClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 4);

  void close() => _mediaProbeClient.close(force: true);

  Future<Response> handle(Request request) async {
    final originalQuery = request.requestedUri.queryParameters;
    final requestedUrl = originalQuery['url']?.trim() ?? '';
    final bingeToken = originalQuery['bingeWatchToken']?.trim() ?? '';
    final bingeEpisode = bingeToken.isEmpty
        ? null
        : bingeWatch.resolvePlayerEpisode(
            token: bingeToken,
            episodeId: originalQuery['episodeId'] ?? '',
          );
    if (bingeToken.isNotEmpty && bingeEpisode == null) {
      return Response(
        HttpStatus.notFound,
        body: jsonEncode({'error': 'Binge Watch session or episode not found'}),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
    final watchingNowId = originalQuery['watchingNowId']?.trim() ?? '';
    final watchingSelection = watchingNowId.isEmpty
        ? null
        : const DesktopWatchingNowPlaybackStore().resolve(watchingNowId);
    if (watchingNowId.isNotEmpty && watchingSelection == null) {
      return Response(
        HttpStatus.notFound,
        body: jsonEncode({'error': 'Watching item not found or expired'}),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
    final bookmarkId = originalQuery['bookmarkId']?.trim() ?? '';
    final bookmarkSelection =
        bookmarkId.isEmpty || requestedUrl.isNotEmpty || bingeEpisode != null
        ? null
        : _resolveBookmark(bookmarkId, originalQuery);
    if (bookmarkId.isNotEmpty &&
        requestedUrl.isEmpty &&
        bingeEpisode == null &&
        bookmarkSelection == null) {
      return Response(
        HttpStatus.notFound,
        body: jsonEncode({'error': 'Bookmark not found or its account is unavailable'}),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
    if (watchingSelection != null &&
        originalQuery['mode']?.trim().isNotEmpty == true &&
        originalQuery['mode']!.trim().toLowerCase() != watchingSelection.mode) {
      return Response(
        HttpStatus.badRequest,
        body: jsonEncode({'error': 'Watching item mode does not match'}),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
    final query = watchingSelection == null
        ? originalQuery
        : {
            ...originalQuery,
            'accountId': watchingSelection.accountId,
            'categoryId': watchingSelection.categoryDbId,
            'channelId': watchingSelection.episodeId,
            'seriesId': watchingSelection.seriesId,
            'mode': watchingSelection.mode,
          };
    final resolvedQuery = watchingSelection != null
        ? query
        : bingeEpisode != null
        ? {
            ...query,
            'accountId': bingeEpisode['accountId']!,
            'categoryId': bingeEpisode['categoryId']!,
            'seriesId': bingeEpisode['seriesId']!,
            'channelId': bingeEpisode['channelId']!,
            'mode': 'series',
          }
        : bookmarkSelection == null
        ? query
        : {
            ...query,
            for (final entry in bookmarkSelection.entries)
              if (entry.value != null) entry.key: '${entry.value}',
          };
    final pathMode = _json.resolveRequestedMode(
      request.requestedUri.path,
      _json.sanitizeParam(resolvedQuery['mode']),
    );
    final resolved = watchingSelection != null &&
            watchingSelection.channel != null
        ? _selectionChannel(watchingSelection.channel!)
        : bookmarkSelection != null
        ? bookmarkSelection
        : bingeEpisode != null
        ? <String, Object?>{
            ...bingeEpisode,
            'logo': '',
          }
        : _json.sanitizeParam(resolvedQuery['url']).isNotEmpty
        ? null
        : watchingSelection == null || watchingSelection.channel == null
        ? _resolveCachedChannel(resolvedQuery, pathMode)
        : _selectionChannel(watchingSelection.channel!);
    final directUrl = watchingSelection != null || bingeEpisode != null
        ? _json.sanitizeParam((resolved?['cmd'] ?? resolvedQuery['cmd'])?.toString())
        : _json.sanitizeParam(resolvedQuery['url']).isNotEmpty
        ? _json.sanitizeParam(resolvedQuery['url'])
        : _json.sanitizeParam((resolved?['cmd'] ?? resolvedQuery['cmd'])?.toString());
    final accountRows = _json.sanitizeParam(resolvedQuery['accountId']).isEmpty
        ? const <Map<String, Object?>>[]
        : database.query(
            'SELECT id, type, username, password, url, m3u8Path, '
            'serverPortalUrl, macAddress, httpMethod, timezone, '
            'webPlaybackProxy FROM Account WHERE id = ? LIMIT 1',
            [int.tryParse(resolvedQuery['accountId']!) ?? -1],
          );
    var playerUrl = directUrl;
    var mediaProbeUrl = directUrl;
    var providerProxied = false;
    if (accountRows.isNotEmpty &&
        accountRows.single['type'] == 'XTREME_API' &&
        _json.sanitizeParam(resolvedQuery['url']).isEmpty) {
      final accountRow = accountRows.single;
      final target = const XtremePlayerUrl().resolve(
        action: pathMode.isEmpty ? 'itv' : pathMode,
        baseUrl: _json.sanitizeParam(
          '${accountRow['m3u8Path'] ?? ''}'.isNotEmpty
              ? '${accountRow['m3u8Path']}'
              : '${accountRow['url'] ?? ''}',
        ),
        username: '${accountRow['username'] ?? ''}',
        password: '${accountRow['password'] ?? ''}',
        channelId: _value(resolvedQuery, resolved, 'channelId'),
        command: directUrl,
        parentSeriesId: _json.sanitizeParam(
          resolvedQuery['seriesId'] ?? resolvedQuery['seriesParentId'],
        ),
      );
      if (target.trim().isNotEmpty) {
        mediaProbeUrl = target;
        final token = providerPlaybackProxy.issue(target);
        playerUrl = '${addressing.loopbackUrl}/provider-playback/$token';
        providerProxied = true;
      }
    }
    if (accountRows.isNotEmpty &&
        accountRows.single['type'] == 'STALKER_PORTAL' &&
        _json.sanitizeParam(resolvedQuery['url']).isEmpty &&
        resolved != null) {
      final target = await stalkerPlayer.resolve(
        account: accountRows.single,
        channel: resolved,
        action: pathMode.isEmpty ? 'itv' : pathMode,
        series: _json.sanitizeParam(
          resolvedQuery['seriesId'] ?? resolvedQuery['seriesParentId'],
        ),
      );
      if (target.isNotEmpty) {
        mediaProbeUrl = target;
        final token = providerPlaybackProxy.issue(target);
        playerUrl = '${addressing.loopbackUrl}/provider-playback/$token';
        providerProxied = true;
      }
    }
    if (accountRows.isNotEmpty &&
        const {'M3U8_URL', 'M3U8_LOCAL'}.contains(accountRows.single['type']) &&
        _json.sanitizeParam(resolvedQuery['url']).isEmpty) {
      final target =
          stalkerPlayer.uncachedM3uCommand(
            '${accountRows.single['id']}',
            _value(resolvedQuery, resolved, 'channelId'),
          ) ??
          directUrl;
      if (target.trim().isNotEmpty) {
        mediaProbeUrl = target;
        if (_isHttpPlaybackTarget(target)) {
          final token = providerPlaybackProxy.issue(target);
          playerUrl = '${addressing.loopbackUrl}/provider-playback/$token';
          providerProxied = true;
        } else {
          playerUrl = target;
        }
      }
    }
    if (playerUrl.isEmpty) {
      return Response(
        HttpStatus.notImplemented,
        body: 'Provider-backed player resolution is not connected.',
        headers: const {'Content-Type': 'text/plain; charset=utf-8'},
      );
    }
    final account = accountRows.isEmpty
        ? null
        : DesktopPlaybackAccount(
            action: pathMode.isEmpty ? 'itv' : pathMode,
            databaseId: '${accountRows.single['id']}',
            webPlaybackProxy: _truthy(accountRows.single['webPlaybackProxy']),
          );
    final channelId = _value(resolvedQuery, resolved, 'channelId');
    final name = _value(resolvedQuery, resolved, 'name');
    final logo = _value(resolvedQuery, resolved, 'logo');
    final command = _value(resolvedQuery, resolved, 'cmd');
    final drmType = _value(resolvedQuery, resolved, 'drmType');
    final license = _value(resolvedQuery, resolved, 'drmLicenseUrl');
    final inputstream = _value(resolvedQuery, resolved, 'inputstreamaddon');
    final manifest = _value(resolvedQuery, resolved, 'manifestType');
    final season = _value(resolvedQuery, resolved, 'season');
    final episode = _value(resolvedQuery, resolved, 'episodeNum');
    final hasMetadata = [
      channelId,
      name,
      logo,
      command,
      drmType,
      license,
      inputstream,
      manifest,
    ].any((value) => value.isNotEmpty);
    final channel = hasMetadata
        ? DesktopPlaybackChannel(
            channelId: channelId,
            name: name,
            logo: logo,
            command: command,
            drmType: drmType,
            drmLicenseUrl: license,
            inputstreamAddon: inputstream,
            manifestType: manifest,
            season: season,
            episodeNumber: episode,
          )
        : null;
    final response = DesktopPlayerResponse(
      url: playerUrl,
      account: account,
      channel: channel,
      drmType: drmType,
      drmLicenseUrl: license,
      clearKeysJson: _json.sanitizeParam(resolvedQuery['clearKeysJson']),
      inputstreamAddon: inputstream,
      manifestType: manifest,
    );
    final configuration = database.query(
      'SELECT webPlaybackProxyEnabled FROM Configuration LIMIT 1',
    );
    final proxyEnabled =
        configuration.isNotEmpty &&
        _truthy(configuration.single['webPlaybackProxyEnabled']);
    final mode = pathMode.isEmpty ? 'itv' : pathMode;
    final nativePlayback = request.requestedUri.path == '/api/v1/player' &&
        request.requestedUri.queryParameters['output'] == 'native';
    if (!nativePlayback && !providerProxied) {
      _json.applyWebPlaybackProcessing(
        response,
        mode: mode,
        globalProxyEnabled: proxyEnabled,
        localServerUrl: addressing.loopbackUrl,
      );
    }
    DesktopPlayerMediaInfo? mediaInfo;
    if (!nativePlayback &&
        _json.shouldInspectMedia(response, mode, requestedUrl)) {
      final account = accountRows.isEmpty
          ? null
          : PlaybackAccount(
              type: '${accountRows.single['type'] ?? ''}',
              timezone: '${accountRows.single['timezone'] ?? ''}',
            );
      final inspected = await _mediaInspector.inspectAsync(
        mediaProbeUrl,
        account: account,
        probe: mediaProbe ?? _probePlaybackMedia,
      );
      if (inspected != null) {
        mediaInfo = DesktopPlayerMediaInfo(
          strategy: inspected.strategy,
          formatName: inspected.formatName,
          videoCodec: inspected.videoCodec,
          audioCodec: inspected.audioCodec,
          durationMs: inspected.durationMs,
        );
      }
    }
    return Response.ok(
      _json.buildJsonResponse(response, mediaInfo),
      headers: const {
        'Content-Type': 'application/json; charset=UTF-8',
        'Cache-Control': 'no-store',
      },
    );
  }

  Future<PlaybackProbeResponse> _probePlaybackMedia(
    PlaybackProbeRequest probe,
  ) async {
    final uri = Uri.tryParse(probe.url);
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      throw const FormatException('Playback probe URL must use HTTP or HTTPS');
    }
    final request = await _mediaProbeClient
        .openUrl(probe.method, uri)
        .timeout(const Duration(seconds: 4));
    request.maxRedirects = 5;
    probe.headers.forEach(request.headers.set);
    final response = await request.close().timeout(const Duration(seconds: 4));
    final bytes = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in response) {
      final remaining = probe.maximumBytes - length;
      if (remaining <= 0) break;
      final count = chunk.length > remaining ? remaining : chunk.length;
      bytes.add(chunk.sublist(0, count));
      length += count;
      if (length >= probe.maximumBytes) break;
    }
    final headers = <String, List<String>>{};
    response.headers.forEach((name, value) {
      headers[name] = List<String>.unmodifiable(value);
    });
    return PlaybackProbeResponse(
      statusCode: response.statusCode,
      headers: Map<String, List<String>>.unmodifiable(headers),
      body: bytes.takeBytes(),
    );
  }

  Map<String, Object?> _selectionChannel(CatalogueChannel channel) => {
    'channelId': channel.channelId,
    'name': channel.name,
    'number': channel.number ?? '',
    'cmd': channel.command ?? '',
    'logo': channel.logo ?? '',
    'extraJson': channel.extraJson ?? '',
    'drmType': channel.playbackMetadata?.drmType ?? '',
    'drmLicenseUrl': channel.playbackMetadata?.drmLicenseUrl ?? '',
    'clearKeysJson': channel.clearKeysJson ?? '',
    'inputstreamaddon': channel.playbackMetadata?.inputStreamAddon ?? '',
    'manifestType': channel.playbackMetadata?.manifestType ?? '',
    'season': channel.season ?? '',
    'episodeNum': channel.episodeNumber ?? '',
  };

  Map<String, Object?>? _resolveBookmark(
    String bookmarkId,
    Map<String, String> query,
  ) {
    final id = int.tryParse(bookmarkId);
    if (id == null || id <= 0) return null;
    final rows = database.query(
      'SELECT b.accountName, b.categoryId, b.channelId, b.channelName, b.logo, '
      'b.cmd, b.accountAction, b.drmType, b.drmLicenseUrl, b.clearKeysJson, '
      'b.inputstreamaddon, b.manifestType, b.categoryJson, b.channelJson, '
      'b.vodJson, b.seriesJson, a.id AS accountId FROM Bookmark b '
      'LEFT JOIN Account a ON a.accountName = b.accountName '
      'WHERE b.id = ? LIMIT 1',
      [id],
    );
    if (rows.isEmpty || rows.single['accountId'] == null) return null;
    final row = rows.single;
    Map<String, Object?>? snapshot;
    final series = _decodeObject(row['seriesJson']?.toString());
    if (series != null) {
      final info = series['info'] is Map
          ? Map<String, Object?>.from(series['info']! as Map)
          : const <String, Object?>{};
      snapshot = {
        'channelId': series['id'],
        'name': series['title'],
        'cmd': series['cmd'],
        'logo': info['movieImage'],
        'season': series['season'],
        'episodeNum': series['episodeNum'],
      };
    }
    snapshot ??= _decodeObject(row['channelJson']?.toString());
    snapshot ??= _decodeObject(row['vodJson']?.toString());
    snapshot ??= const <String, Object?>{};
    final category = _decodeObject(row['categoryJson']?.toString()) ??
        const <String, Object?>{};
    final mode = '${row['accountAction'] ?? ''}'.trim().isEmpty
        ? _json.resolveRequestedMode('', _json.sanitizeParam(query['mode']))
        : '${row['accountAction']}'.trim().toLowerCase();
    return {
      'accountId': '${row['accountId']}',
      'categoryId': '${category['categoryId'] ?? category['dbId'] ?? row['categoryId'] ?? ''}',
      'seriesId': query['seriesParentId'] ?? query['seriesId'] ?? '',
      'channelId': '${snapshot['channelId'] ?? row['channelId'] ?? ''}',
      'name': '${snapshot['name'] ?? row['channelName'] ?? ''}',
      'logo': '${snapshot['logo'] ?? row['logo'] ?? ''}',
      'cmd': _decodeCommand('${snapshot['cmd'] ?? row['cmd'] ?? ''}'),
      'mode': mode.isEmpty ? 'itv' : mode,
      'season': '${snapshot['season'] ?? ''}',
      'episodeNum': '${snapshot['episodeNum'] ?? ''}',
      'drmType': '${snapshot['drmType'] ?? row['drmType'] ?? ''}',
      'drmLicenseUrl': '${snapshot['drmLicenseUrl'] ?? row['drmLicenseUrl'] ?? ''}',
      'clearKeysJson': '${snapshot['clearKeysJson'] ?? row['clearKeysJson'] ?? ''}',
      'inputstreamaddon': '${snapshot['inputstreamaddon'] ?? row['inputstreamaddon'] ?? ''}',
      'manifestType': '${snapshot['manifestType'] ?? row['manifestType'] ?? ''}',
    };
  }

  Map<String, Object?>? _decodeObject(String? source) {
    if (source == null || source.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(source);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } on Object {
      return null;
    }
  }

  String _decodeCommand(String source) {
    try {
      return Uri.decodeQueryComponent(source);
    } on FormatException {
      return source;
    }
  }

  Map<String, Object?>? _resolveCachedChannel(
    Map<String, String> query,
    String mode,
  ) {
    final accountId = _json.sanitizeParam(query['accountId']);
    final categoryId = _json.sanitizeParam(query['categoryId']);
    final channelId = _json.sanitizeParam(query['channelId']);
    if (accountId.isEmpty || channelId.isEmpty) return null;
    final accounts = database.query(
      'SELECT cacheEnabled, type FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId) ?? -1],
    );
    if (accounts.isEmpty) return null;
    if (!_truthy(accounts.single['cacheEnabled'])) {
      if (accounts.single['type'] == 'STALKER_PORTAL' && mode == 'itv') {
        return {
          'channelId': channelId,
          'name': _json.sanitizeParam(query['name']),
          'cmd': '',
          'logo': _json.sanitizeParam(query['logo']),
        };
      }
      return null;
    }
    final rows = switch (mode) {
      'vod' => database.query(
        'SELECT v.channelId, v.name, v.number, v.cmd, v.logo, v.drmType, '
        'v.drmLicenseUrl, v.clearKeysJson, v.inputstreamaddon, v.manifestType, '
        'v.extraJson FROM VodChannel v LEFT JOIN VodCategory g '
        'ON g.accountId = v.accountId AND g.categoryId = v.categoryId '
        'WHERE v.accountId = ? AND v.channelId = ? '
        'AND (v.categoryId = ? OR g.id = ?) ORDER BY v.id LIMIT 1',
        [accountId, channelId, categoryId, int.tryParse(categoryId) ?? -1],
      ),
      'series' => database.query(
        'SELECT e.channelId, e.name, e.cmd, e.logo, e.season, '
        'e.episodeNum, e.extraJson, NULL AS drmType, NULL AS drmLicenseUrl, '
        'NULL AS clearKeysJson, NULL AS inputstreamaddon, '
        'NULL AS manifestType FROM SeriesEpisode e LEFT JOIN SeriesCategory g '
        'ON g.accountId = e.accountId AND g.categoryId = e.categoryId '
        'WHERE e.accountId = ? AND e.channelId = ? AND e.seriesId = ? '
        'AND (e.categoryId = ? OR g.id = ?) ORDER BY e.id LIMIT 1',
        [
          accountId,
          channelId,
          _json.sanitizeParam(query['seriesId']),
          categoryId,
          int.tryParse(categoryId) ?? -1,
        ],
      ),
      '' || 'itv' => database.query(
        'SELECT c.channelId, c.name, c.number, c.cmd, c.cmd_1, c.cmd_2, '
        'c.cmd_3, c.logo, c.drmType, '
        'c.drmLicenseUrl, c.clearKeysJson, c.inputstreamaddon, c.manifestType, '
        'c.extraJson FROM Channel c JOIN Category g ON g.id = c.categoryId '
        'WHERE g.accountId = ? AND g.id = ? AND c.id = ? LIMIT 1',
        [
          int.tryParse(accountId) ?? -1,
          int.tryParse(categoryId) ?? -1,
          int.tryParse(channelId) ?? -1,
        ],
      ),
      _ => const <Map<String, Object?>>[],
    };
    if (rows.isEmpty) return null;
    return rows.single;
  }

  String _value(
    Map<String, String> query,
    Map<String, Object?>? resolved,
    String key,
  ) => _json.sanitizeParam(resolved?[key]?.toString()).isNotEmpty
      ? _json.sanitizeParam(resolved?[key]?.toString())
      : _json.sanitizeParam(query[key]);

  bool _isHttpPlaybackTarget(String target) {
    final scheme = Uri.tryParse(target.trim())?.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  bool _truthy(Object? value) => switch (value?.toString().toLowerCase()) {
    '1' || 'true' || 'yes' => true,
    _ => false,
  };
}
