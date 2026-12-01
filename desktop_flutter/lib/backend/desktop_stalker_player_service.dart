import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'handshake_profile.dart';
import 'ping_stalker_portal.dart';
import 'stalker_playback_resolution.dart';

typedef StalkerPlayerTransport = Future<http.Response> Function(
  Uri uri,
  Map<String, String> headers,
  String method,
  String? body,
);

/// Resolves cached Stalker commands with the portal handshake/create_link flow.
class DesktopStalkerPlayerService {
  DesktopStalkerPlayerService({
    required StalkerPlayerTransport send,
    int Function()? timestampMilliseconds,
    this.ping = const PingStalkerPortal(),
    Future<void> Function(String accountId, String endpoint)?
    onPortalEndpointResolved,
    this.urlUtils = const StalkerPlaybackUrlUtils(),
  }) : _send = send,
       _onPortalEndpointResolved = onPortalEndpointResolved,
       _timestampMilliseconds = timestampMilliseconds ?? _currentMilliseconds;

  final StalkerPlayerTransport _send;
  final PingStalkerPortal ping;
  final Future<void> Function(String accountId, String endpoint)?
  _onPortalEndpointResolved;
  final int Function() _timestampMilliseconds;
  final StalkerPlaybackUrlUtils urlUtils;
  final Map<String, String> _uncachedCommands = {};
  final Map<String, String> _uncachedM3uCommands = {};

  void rememberUncachedM3uCommands(
    String accountId,
    List<Map<String, Object?>> channels,
  ) {
    if (_uncachedM3uCommands.length > 50000) _uncachedM3uCommands.clear();
    for (final channel in channels) {
      final id = '${channel['channelId'] ?? ''}'.trim();
      final command = '${channel['cmd'] ?? ''}'.trim();
      if (id.isNotEmpty && command.isNotEmpty) {
        _uncachedM3uCommands['$accountId:$id'] = command;
      }
    }
  }

  String? uncachedM3uCommand(String accountId, String channelId) =>
      _uncachedM3uCommands['$accountId:$channelId'];

  void rememberUncachedCommands(
    String accountId,
    List<Map<String, Object?>> channels,
  ) {
    if (_uncachedCommands.length > 50000) _uncachedCommands.clear();
    for (final channel in channels) {
      final id = '${channel['channelId'] ?? channel['id'] ?? ''}'.trim();
      final command = '${channel['cmd'] ?? ''}'.trim();
      if (id.isNotEmpty && command.isNotEmpty) {
        _uncachedCommands['$accountId:$id'] = command;
      }
    }
  }

  Future<String> resolve({
    required Map<String, Object?> account,
    required Map<String, Object?> channel,
    required String action,
    String series = '',
  }) async {
    final command = _bestCommand(channel, action);
    final originalCommand = command.isNotEmpty
        ? command
        : _uncachedCommands['${account['id']}:${channel['channelId']}'] ?? '';
    if (originalCommand.isEmpty) return '';
    final configuredEndpoint = '${account['serverPortalUrl'] ?? ''}'.trim();
    final baseUrl = configuredEndpoint.isNotEmpty
        ? _baseUrl(configuredEndpoint)
        : await _discoverPortalEndpoint(account);
    if (baseUrl.isEmpty) {
      return _normalizePlaybackUrl(
        originalCommand,
        account,
        configuredEndpoint,
      );
    }
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final mac = _value(account['macAddress'], '');
    if (mac.isEmpty)
      return _normalizePlaybackUrl(originalCommand, account, baseUrl);
    final timezone = _value(account['timezone'], 'Europe/London');
    final headers = <String, String>{
      'User-Agent': _userAgent,
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Referer': configuredEndpoint.isNotEmpty ? configuredEndpoint : baseUrl,
      'Accept': '*/*',
      'Pragma': 'no-cache',
      'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    };

    var token = await _handshake(baseUrl, method, headers);
    if (token.isEmpty)
      return _normalizePlaybackUrl(originalCommand, account, baseUrl);
    final seriesParam = action.toLowerCase() == 'series'
        ? (series.trim().isNotEmpty
              ? series.trim()
              : _value(channel['episodeNum'], _value(channel['channelId'], '')))
        : '';
    final candidates = action.toLowerCase() == 'itv'
        ? _liveCandidates(channel, originalCommand)
        : [originalCommand];

    Future<String?> tryCandidates(String requestToken) async {
      for (final command in candidates) {
        String? result;
        try {
          result = await _createLink(
            baseUrl,
            method,
            {...headers, 'Authorization': 'Bearer $requestToken'},
            action,
            command,
            seriesParam,
          );
        } on TimeoutException {
          continue;
        } on Object {
          continue;
        }
        if (result == null || result.trim().isEmpty) continue;
        if (action.toLowerCase() == 'series') {
          result = urlUtils.normalizeSeriesStreamPlaceholder(
            result,
            seriesParam,
          );
        }
        result = urlUtils.mergeMissingQueryParams(result, command);
        if (action.toLowerCase() != 'itv' ||
            urlUtils.isUsableResolvedLiveUrl(result)) {
          return _normalizePlaybackUrl(result, account, baseUrl);
        }
      }
      return null;
    }

    var result = await tryCandidates(token);
    if (result != null) return result;
    token = await _handshake(baseUrl, method, headers);
    if (token.isEmpty)
      return _normalizePlaybackUrl(originalCommand, account, baseUrl);
    result = await tryCandidates(token);
    return _normalizePlaybackUrl(result ?? originalCommand, account, baseUrl);
  }

  Future<String> _handshake(
    String baseUrl,
    String method,
    Map<String, String> headers,
  ) async {
    try {
      final response = await _request(baseUrl, method, headers, {
        'type': 'stb',
        'action': 'handshake',
        'token': '',
        'JsHttpRequest': '${_timestampMilliseconds()}-xml',
      });
      if (response.statusCode < 200 || response.statusCode >= 300) return '';
      return const HandshakeProfileReader().parseJasonToken(response.body);
    } on Object {
      return '';
    }
  }

  Future<String?> _createLink(
    String baseUrl,
    String method,
    Map<String, String> headers,
    String action,
    String command,
    String series,
  ) async {
    final parameters = urlUtils.createLinkParameters(
      action: action,
      command: command,
      series: series,
      timestampMilliseconds: _timestampMilliseconds(),
    );
    // Java sends create_link using GET, regardless of the account's method.
    final response = await _request(baseUrl, 'GET', headers, parameters);
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    return urlUtils.parseCreateLinkUrl(response.body);
  }

  Future<http.Response> _request(
    String baseUrl,
    String method,
    Map<String, String> headers,
    Map<String, String> parameters,
  ) {
    final uri = Uri.parse(baseUrl);
    final query = {...uri.queryParameters, ...parameters};
    final isPost = method == 'POST';
    return _send(
      isPost ? uri : uri.replace(queryParameters: query),
      isPost
          ? {...headers, 'Content-Type': 'application/x-www-form-urlencoded'}
          : headers,
      method,
      isPost
          ? query.entries
                .map(
                  (entry) =>
                      '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
                )
                .join('&')
          : null,
    ).timeout(const Duration(seconds: 3));
  }

  List<String> _liveCandidates(Map<String, Object?> channel, String fallback) {
    final extra = _object(channel['extraJson']);
    return urlUtils.liveCommandCandidates([
      '${channel['cmd'] ?? ''}',
      '${channel['cmd_1'] ?? ''}',
      '${channel['cmd_2'] ?? ''}',
      '${channel['cmd_3'] ?? ''}',
      '${extra['cmd_1'] ?? ''}',
      '${extra['cmd_2'] ?? ''}',
      '${extra['cmd_3'] ?? ''}',
      fallback,
    ]);
  }

  String _bestCommand(Map<String, Object?> channel, String action) {
    final extra = _object(channel['extraJson']);
    final commands = urlUtils.liveCommandCandidates([
      '${channel['cmd'] ?? ''}',
      '${channel['cmd_1'] ?? ''}',
      '${channel['cmd_2'] ?? ''}',
      '${channel['cmd_3'] ?? ''}',
      '${extra['cmd_1'] ?? ''}',
      '${extra['cmd_2'] ?? ''}',
      '${extra['cmd_3'] ?? ''}',
    ]);
    if (commands.isEmpty) return '';
    if (action.toLowerCase() != 'itv') return commands.first;
    for (final command in commands) {
      if (urlUtils.isUsableResolvedLiveUrl(command)) return command;
    }
    return commands.first;
  }

  Map<String, Object?> _object(Object? value) {
    if (value is Map) return Map<String, Object?>.from(value);
    if (value is! String || value.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(value);
      return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
    } on FormatException {
      return const {};
    }
  }

  String _baseUrl(String value) {
    var source = value.trim();
    if (source.isEmpty) return '';
    if (!source.contains('://')) source = 'http://$source';
    final uri = Uri.tryParse(source);
    if (uri == null || uri.host.isEmpty) return '';
    if (uri.path.toLowerCase().endsWith('load.php') ||
        uri.path.toLowerCase().endsWith('portal.php')) {
      return source;
    }
    return source.endsWith('/')
        ? '${source}server/load.php'
        : '$source/server/load.php';
  }

  Future<String> _discoverPortalEndpoint(Map<String, Object?> account) async {
    final mac = _value(account['macAddress'], '');
    final sourceUrl = _value(account['url'], '');
    if (mac.isEmpty || sourceUrl.isEmpty) return _baseUrl(sourceUrl);
    final method = _value(account['httpMethod'], 'GET').toUpperCase();
    final endpoint = await ping.ping(
      StalkerPingAccount(
        url: sourceUrl,
        macAddress: mac,
        timezone: _value(account['timezone'], 'Europe/London'),
        httpMethod: method,
      ),
      sendRequest: (url, headers, requestMethod) async {
        final response = await _send(
          Uri.parse(url),
          headers,
          requestMethod,
          null,
        ).timeout(const Duration(seconds: 3));
        return StalkerPingResponse(
          statusCode: response.statusCode,
          body: response.body,
        );
      },
    );
    if (endpoint.trim().isEmpty) return _baseUrl(sourceUrl);
    await _onPortalEndpointResolved?.call('${account['id'] ?? ''}', endpoint);
    return endpoint;
  }

  String _normalizePlaybackUrl(
    String value,
    Map<String, Object?> account,
    String portalUrl,
  ) {
    var result = value.trim();
    if (result.isEmpty) return result;
    final lower = result.toLowerCase();
    for (final prefix in const ['ffmpeg ', 'ffmpeg+', 'ffmpeg%20']) {
      if (lower.startsWith(prefix)) {
        result = result.substring(prefix.length).trim();
        break;
      }
    }
    final uri = Uri.tryParse(result);
    final portal = Uri.tryParse(portalUrl);
    if (uri == null) return result;
    if (uri.hasScheme && uri.host.isNotEmpty) {
      if (account['type'] == 'STALKER_PORTAL' &&
          portal?.scheme == 'http' &&
          uri.scheme == 'https' &&
          (result.toLowerCase().contains('/live/play/') ||
              result.toLowerCase().contains('/play/movie.php'))) {
        return uri.replace(scheme: 'http').toString();
      }
      return result;
    }
    if (portal == null || portal.host.isEmpty) return result;
    if (result.startsWith('//')) return '${portal.scheme}:$result';
    if (result.startsWith('/')) {
      final port = portal.hasPort ? ':${portal.port}' : '';
      return '${portal.scheme}://${portal.host}$port$result';
    }
    if (RegExp(r'^[a-zA-Z0-9.-]+(?::\d+)?/').hasMatch(result)) {
      return '${portal.scheme}://$result';
    }
    return result;
  }

  String _value(Object? value, String fallback) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  static int _currentMilliseconds() => DateTime.now().millisecondsSinceEpoch;

  static const _userAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 '
      '(KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';
}
