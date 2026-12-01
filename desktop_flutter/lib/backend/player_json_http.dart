import 'dart:convert';

class DesktopPlaybackAccount {
  const DesktopPlaybackAccount({
    this.action,
    this.databaseId,
    this.webPlaybackProxy = false,
    this.username,
    this.password,
  });

  final String? action;
  final String? databaseId;
  final bool webPlaybackProxy;
  final String? username;
  final String? password;
}

class DesktopPlaybackChannel {
  const DesktopPlaybackChannel({
    required this.channelId,
    this.categoryId,
    this.name,
    this.logo,
    this.command,
    this.drmType,
    this.drmLicenseUrl,
    this.clearKeysJson,
    this.inputstreamAddon,
    this.manifestType,
    this.season,
    this.episodeNumber,
  });

  final String channelId;
  final String? categoryId;
  final String? name;
  final String? logo;
  final String? command;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? clearKeysJson;
  final String? inputstreamAddon;
  final String? manifestType;
  final String? season;
  final String? episodeNumber;
}

class DesktopPlayerHttpRequest {
  const DesktopPlayerHttpRequest({
    this.accountId,
    this.categoryId,
    this.channelId,
    this.seriesId,
    this.episodeId,
    this.mode,
    this.name,
    this.logo,
    this.command,
    this.drmType,
    this.drmLicenseUrl,
    this.inputstreamAddon,
    this.manifestType,
  });

  final String? accountId;
  final String? categoryId;
  final String? channelId;
  final String? seriesId;
  final String? episodeId;
  final String? mode;
  final String? name;
  final String? logo;
  final String? command;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? inputstreamAddon;
  final String? manifestType;
}

class DesktopPlayerHttpResult {
  const DesktopPlayerHttpResult({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

class DesktopPlayerResponse {
  DesktopPlayerResponse({
    required this.url,
    this.account,
    this.channel,
    this.drmType,
    this.drmLicenseUrl,
    this.clearKeysJson,
    this.inputstreamAddon,
    this.manifestType,
  });

  String url;
  final DesktopPlaybackAccount? account;
  final DesktopPlaybackChannel? channel;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? clearKeysJson;
  final String? inputstreamAddon;
  final String? manifestType;
}

class DesktopPlayerMediaInfo {
  const DesktopPlayerMediaInfo({
    required this.strategy,
    required this.videoCodec,
    required this.audioCodec,
    this.formatName = '',
    this.durationMs = 0,
  });

  final String strategy;
  final String videoCodec;
  final String audioCodec;
  final String formatName;
  final int durationMs;
}

class DesktopPlayerIOException implements Exception {
  const DesktopPlayerIOException(this.message, [this.cause]);

  final String message;
  final Object? cause;
}

class DesktopPlayerJsonHttpHandlers {
  const DesktopPlayerJsonHttpHandlers();

  String buildJsonResponse(
    DesktopPlayerResponse? response,
    DesktopPlayerMediaInfo? mediaInfo,
  ) {
    final json = <String, Object?>{
      'url': response?.url ?? '',
      'strategyHint': determineStrategyHint(response),
    };
    final action = sanitizeParam(response?.account?.action);
    if (action.isNotEmpty) json['mode'] = action;
    final channel = response?.channel;
    if (channel != null && _hasChannelMetadata(channel)) {
      json['channel'] = {
        'channelId': channel.channelId,
        'name': channel.name ?? '',
        'logo': channel.logo ?? '',
        'season': channel.season ?? '',
        'episodeNum': channel.episodeNumber ?? '',
      };
      if (_notBlank(channel.name)) json['title'] = channel.name;
    }
    if (hasDrmMetadata(response)) {
      final drm = <String, Object?>{};
      _putIfNotBlank(drm, 'type', response!.drmType);
      _putIfNotBlank(drm, 'licenseUrl', response.drmLicenseUrl);
      final keys = parseClearKeysJson(response.clearKeysJson);
      if (keys != null && keys.isNotEmpty) drm['clearKeys'] = keys;
      _putIfNotBlank(drm, 'inputstreamaddon', response.inputstreamAddon);
      _putIfNotBlank(drm, 'manifestType', response.manifestType);
      json['drm'] = drm;
    }
    if (mediaInfo != null) {
      json['mediaInfo'] = {
        'strategy': mediaInfo.strategy,
        'formatName': mediaInfo.formatName,
        'videoCodec': mediaInfo.videoCodec,
        'audioCodec': mediaInfo.audioCodec,
        'durationMs': mediaInfo.durationMs,
      };
    }
    return jsonEncode(json);
  }

  bool shouldInspectMedia(
    DesktopPlayerResponse? response,
    String mode,
    String directUrl,
  ) {
    if (response == null || response.url.trim().isEmpty) return false;
    if (sanitizeParam(directUrl).isNotEmpty) return false;
    final normalizedMode = mode.trim().toLowerCase();
    if (normalizedMode != 'vod' && normalizedMode != 'series') return false;
    return !hasDrmMetadata(response);
  }

  String resolveRequestedMode(String path, String requestedMode) {
    if (requestedMode.trim().isNotEmpty) return requestedMode;
    switch (path.toLowerCase()) {
      case '/player/bingewatch':
      case '/player/series':
        return 'series';
      case '/player/vod':
        return 'vod';
      case '/player/live':
        return 'itv';
      default:
        return '';
    }
  }

  String determineStrategyHint(DesktopPlayerResponse? response) {
    if (response == null || response.url.trim().isEmpty) return 'NATIVE';
    final url = response.url.toLowerCase();
    if (hasDrmMetadata(response) || url.contains('.mpd')) return 'SHAKA';
    final uri = Uri.tryParse(response.url);
    if (uri != null &&
        uri.path.toLowerCase() == '/proxy-stream' &&
        uri.query.split('&').any((item) => item.startsWith('src='))) {
      return 'NATIVE_PROXY';
    }
    return 'NATIVE';
  }

  bool hasDrmMetadata(DesktopPlayerResponse? response) =>
      response != null &&
      (_notBlank(response.drmType) ||
          _notBlank(response.inputstreamAddon) ||
          _notBlank(response.manifestType));

  Map<String, dynamic>? parseClearKeysJson(String? clearKeysJson) {
    if (!_notBlank(clearKeysJson)) return null;
    try {
      final decoded = jsonDecode(clearKeysJson!);
      if (decoded is! Map) return null;
      return {for (final entry in decoded.entries) entry.key.toString(): entry.value};
    } on FormatException {
      return null;
    }
  }

  bool isClientDisconnect(Object? error) {
    Object? current = error;
    while (current != null) {
      if (current is DesktopPlayerIOException) {
        final message = sanitizeParam(current.message).toLowerCase();
        if (message.contains('broken pipe') ||
            message.contains('connection reset') ||
            message.contains('stream closed')) {
          return true;
        }
        current = current.cause;
      } else {
        return false;
      }
    }
    return false;
  }

  String sanitizeParam(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty ||
        normalized.toLowerCase() == 'null' ||
        normalized.toLowerCase() == 'undefined') {
      return '';
    }
    return normalized;
  }

  void applyWebPlaybackProcessing(
    DesktopPlayerResponse response, {
    required String mode,
    required bool globalProxyEnabled,
    required String localServerUrl,
  }) =>
      _applyWebPlaybackProcessing(
        response,
        mode: mode,
        globalProxyEnabled: globalProxyEnabled,
        localServerUrl: localServerUrl,
      );

  DesktopPlayerHttpResult handleDirectPlayback(
    DesktopPlayerHttpRequest request, {
    required DesktopPlaybackAccount? Function(String accountId) accountById,
    required DesktopPlaybackChannel? Function(
      String channelId,
      String categoryId,
    )
    liveChannelById,
    required DesktopPlaybackChannel? Function(
      String channelId,
      String categoryId,
      String accountId,
    )
    vodChannelByCategory,
    required DesktopPlaybackChannel? Function(
      String channelId,
      String accountId,
    )
    vodChannelByAccount,
    required DesktopPlayerResponse? Function(
      DesktopPlaybackAccount? account,
      DesktopPlaybackChannel? channel,
      String? seriesId,
      String? episodeId,
      String? mode,
    )
    player,
    required String Function(DesktopPlayerResponse? response) encodeResponse,
  }) => _handleDirectPlayback(
    request,
    accountById: accountById,
    liveChannelById: liveChannelById,
    vodChannelByCategory: vodChannelByCategory,
    vodChannelByAccount: vodChannelByAccount,
    player: player,
    encodeResponse: encodeResponse,
  );

  int writeJsonResponse({
    required String body,
    required void Function(String body) writeBody,
    required void Function(String message) logError,
  }) => _writeJsonResponse(
    body: body,
    writeBody: writeBody,
    logError: logError,
  );

  void _applyWebPlaybackProcessing(
    DesktopPlayerResponse response, {
    required String mode,
    required bool globalProxyEnabled,
    required String localServerUrl,
  }) {
    if (response.url.trim().isEmpty) return;
    var url = _normalizeWebPlaybackUrl(mode, response.url);
    final scheme = Uri.tryParse(url.trim())?.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return;
    final proxyEnabled = globalProxyEnabled ||
        (response.account?.webPlaybackProxy ?? false);
    if (proxyEnabled) {
      if (!_isLocalProxyUrl(url)) {
        url = '${localServerUrl.replaceFirst(RegExp(r'/$'), '')}'
            '/proxy-stream?src=${Uri.encodeComponent(url)}';
      }
    } else if (_isLocalProxyUrl(url)) {
      url = Uri.parse(url).queryParameters['src'] ?? url;
    }
    response.url = url;
  }

  DesktopPlayerHttpResult _handleDirectPlayback(
    DesktopPlayerHttpRequest request, {
    required DesktopPlaybackAccount? Function(String accountId) accountById,
    required DesktopPlaybackChannel? Function(String channelId, String categoryId)
    liveChannelById,
    required DesktopPlaybackChannel? Function(
      String channelId,
      String categoryId,
      String accountId,
    )
    vodChannelByCategory,
    required DesktopPlaybackChannel? Function(String channelId, String accountId)
    vodChannelByAccount,
    required DesktopPlayerResponse? Function(
      DesktopPlaybackAccount? account,
      DesktopPlaybackChannel? channel,
      String? seriesId,
      String? episodeId,
      String? mode,
    )
    player,
    required String Function(DesktopPlayerResponse? response) encodeResponse,
  }) {
    final accountId = sanitizeParam(request.accountId);
    final originalAccount = accountId.isEmpty ? null : accountById(accountId);
    final requestedMode = sanitizeParam(request.mode).toLowerCase();
    final action = requestedMode == 'vod' || requestedMode == 'series'
        ? requestedMode
        : requestedMode.isEmpty
        ? (originalAccount?.action ?? 'itv')
        : 'itv';
    final account = originalAccount == null
        ? null
        : DesktopPlaybackAccount(
            action: action,
            databaseId: originalAccount.databaseId,
            webPlaybackProxy: originalAccount.webPlaybackProxy,
            username: originalAccount.username,
            password: originalAccount.password,
          );
    final channelId = sanitizeParam(request.channelId);
    final categoryId = sanitizeParam(request.categoryId);
    DesktopPlaybackChannel? channel;
    if (action == 'vod') {
      if (accountId.isNotEmpty) {
        channel = vodChannelByCategory(channelId, categoryId, accountId) ??
            vodChannelByAccount(channelId, accountId);
      }
    } else {
      channel = liveChannelById(channelId, categoryId);
    }
    channel = _mergeRequestChannel(channel, request, channelId, categoryId);
    final response = player(account, channel, request.seriesId, null, '');
    return DesktopPlayerHttpResult(
      statusCode: 200,
      body: encodeResponse(response),
    );
  }

  int _writeJsonResponse({
    required String body,
    required void Function(String body) writeBody,
    required void Function(String message) logError,
  }) {
    try {
      writeBody(body);
    } catch (error) {
      if (!isClientDisconnect(error)) {
        logError('HttpPlayerJsonServer failed: $error');
      }
    }
    return 200;
  }

  DesktopPlaybackChannel _mergeRequestChannel(
    DesktopPlaybackChannel? channel,
    DesktopPlayerHttpRequest request,
    String channelId,
    String categoryId,
  ) {
    return DesktopPlaybackChannel(
      channelId: _notBlank(channel?.channelId) ? channel!.channelId : channelId,
      categoryId: _nonblank(channel?.categoryId) ?? categoryId,
      name: _nonblank(channel?.name) ?? _nonblank(sanitizeParam(request.name)),
      logo: _nonblank(channel?.logo) ?? _nonblank(sanitizeParam(request.logo)),
      command: _nonblank(channel?.command) ??
          _nonblank(sanitizeParam(request.command)),
      drmType: _nonblank(channel?.drmType) ??
          _nonblank(sanitizeParam(request.drmType)),
      drmLicenseUrl: _nonblank(channel?.drmLicenseUrl) ??
          _nonblank(sanitizeParam(request.drmLicenseUrl)),
      inputstreamAddon: _nonblank(channel?.inputstreamAddon) ??
          _nonblank(sanitizeParam(request.inputstreamAddon)),
      manifestType: _nonblank(channel?.manifestType) ??
          _nonblank(sanitizeParam(request.manifestType)),
      clearKeysJson: _nonblank(channel?.clearKeysJson),
    );
  }

  bool _notBlank(String? value) => value != null && value.trim().isNotEmpty;

  bool _hasChannelMetadata(DesktopPlaybackChannel channel) =>
      _notBlank(channel.channelId) ||
      _notBlank(channel.name) ||
      _notBlank(channel.logo) ||
      _notBlank(channel.command) ||
      _notBlank(channel.drmType) ||
      _notBlank(channel.drmLicenseUrl) ||
      _notBlank(channel.inputstreamAddon) ||
      _notBlank(channel.manifestType);

  String? _nonblank(String? value) => _notBlank(value) ? value : null;

  void _putIfNotBlank(Map<String, Object?> target, String key, String? value) {
    if (_notBlank(value)) target[key] = value;
  }

  String _normalizeWebPlaybackUrl(String mode, String url) {
    final normalizedMode = mode.trim().toLowerCase();
    if (normalizedMode != 'vod' && normalizedMode != 'series') return url;
    final lower = url.toLowerCase();
    if (lower.startsWith('https://') &&
        (lower.contains('/live/play/') || lower.contains('/play/movie.php'))) {
      return 'http://${url.substring('https://'.length)}';
    }
    return url;
  }

  bool _isLocalProxyUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.path.toLowerCase() == '/proxy-stream' &&
        uri.query.split('&').any((item) => item.startsWith('src='));
  }
}
