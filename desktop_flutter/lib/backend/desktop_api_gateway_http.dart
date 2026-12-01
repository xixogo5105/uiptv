import 'dart:convert';

typedef DesktopApiGatewayResponse = ({
  int statusCode,
  Map<String, String> headers,
  String body,
});

class DesktopApiV1GatewayHttpHandler {
  const DesktopApiV1GatewayHttpHandler({
    this.accountExists,
    this.bookmarkExists,
    this.watchingSeriesExists,
  });

  final bool Function(String accountId)? accountExists;
  final bool Function(String bookmarkId)? bookmarkExists;
  final bool Function(String playbackId)? watchingSeriesExists;

  static const Map<String, String> _translations = {
    'autoAddTo': 'Add to',
    'autoAll': 'All',
    'autoAudioTracksSection': 'Audio',
    'autoBookmark': 'Add to Favorites',
    'autoBrowse': 'Browse...',
    'autoEmbeddedPlayer': 'Embedded Player',
    'autoEpisodeNumber': 'Episode {0}',
    'autoEpisodes': 'Episodes',
    'autoFailedToReconnectAfter5Attempts':
        'Failed to reconnect after 5 attempts.',
    'autoFit': 'Fit',
    'autoGenrePrefix': 'Genre: {0}',
    'autoHideThisBar': 'Hide this bar',
    'autoManageCategories': 'Manage Categories',
    'autoManage': 'Manage',
    'autoNoAudioTracks': 'No audio tracks',
    'autoNoOptions': 'No options',
    'autoOk': 'OK',
    'autoPinAccountOnTop': 'Pin Account on Top',
    'autoPlay': 'PLAY',
    'autoRatingPrefix': 'Rating: {0}',
    'autoReleasePrefix': 'Release: {0}',
    'autoReloadCache': 'Reload Cache',
    'autoReloadFromServer': 'Reload from server',
    'autoRemoveBookmark': 'Remove from Favorites',
    'autoRemoveFromFavorite': 'Remove from favorite',
    'autoRemoveFromWatchingNowConfirm': 'Remove "{0}" from Watching Now?',
    'autoSort': 'Sort',
    'autoSortAccountNameAscending': 'Account name A to Z',
    'autoSortAccountNameAscendingCompact': 'Account A-Z',
    'autoSortAccountNameDescending': 'Account name Z to A',
    'autoSortAccountNameDescendingCompact': 'Account Z-A',
    'autoSubtitleTracksSection': 'Subtitles',
    'autoUiptvVersion': 'UIPTV version: {0}',
    'autoUpdateAvailablePrompt':
        'Update Available: {0}\n\nRelease notes: {1}\n\nClick '
        'OK'
        ' to download.',
    'autoUpdateCheckFailed': 'Update Check Failed: {0}',
    'autoViewEpisodes': 'View Episodes...',
    'autoWatchingNow': 'Watching Now',
    'autoYouAreCurrentlyOnTheLatestVersion':
        'You are currently on the latest version.',
    'bookmarkRecent': 'Recent',
    'commonDisabled': 'Disabled',
    'commonError': 'Error',
    'commonInfo': 'Information',
    'commonLoading': 'Loading...',
    'commonSystem': 'System',
    'configDatabaseRestoreSummary': 'Restored from: {0}\nDatabase size: {1}',
    'configDatabaseSyncInProgress': 'Working...',
    'configExportDatabaseFailed': 'Backup creation failed.',
    'configExportDatabaseSuccess': 'Backup created.',
    'configImportDatabaseFailed': 'Backup restore failed.',
    'configImportDatabaseSuccess': 'Backup restored.',
    'configRestoreBackupConfirm': 'Restoring this backup will replace the current local database. Continue?',
    'epgNext': 'Next',
    'epgNoGuide': 'No programme guide available',
    'epgNow': 'Now',
    'epgOpenGuide': 'View Guide',
    'filterLockSetPasswordAction': 'Set parental lock password',
    'filterLockSetPasswordTitle': 'Set parental lock password',
    'filterLockStatusLocked': 'Parental lock controls are locked. Unlocking grants access for {0} minutes.',
    'filterLockStatusNotSet': 'No parental lock password is configured. Add one to protect blocked keywords and Stalker censored content.',
    'filterLockStatusUnlocked': 'Parental lock controls are unlocked for this session for up to {0} minutes.',
    'filterLockUnlockAction': 'Unlock',
    'playerNextItem': 'Next item',
    'playerPreviousItem': 'Previous item',
    'playerScaleCrop': 'Crop',
    'playerScaleStretch': 'Stretch',
    'remoteSyncCertificateCompareBeforeTrust': 'Compare this fingerprint with the remote device through a separate trusted channel before trusting the certificate.',
    'remoteSyncCertificateFingerprint': 'Peer certificate SHA-256 fingerprint',
    'remoteSyncCertificateTrustCleared':
        'Saved certificate trust cleared, if present.',
    'remoteSyncCertificateTrusted':
        'Certificate trusted. Retrying the connection…',
    'remoteSyncForgetCertificate': 'Forget saved certificate',
    'remoteSyncTrustCertificate': 'Trust certificate and retry',
  };

  DesktopApiGatewayResponse handle({
    required String method,
    required String requestTarget,
  }) {
    final uri = Uri.tryParse(requestTarget);
    if (uri == null) return _error(400, 'Invalid request target');
    final path = uri.path;
    final verb = method.toUpperCase();
    switch (path) {
      case '/api/v1/health':
        if (verb != 'GET') return _methodNotAllowed('GET');
        return _json(200, {'status': 'ok', 'apiVersion': 'v1'});
      case '/api/v1/channels':
        return _channels(verb, uri.queryParameters);
      case '/api/v1/categories':
        return _categories(verb, uri.queryParameters);
      case '/api/v1/translations':
        return _translationsResponse(verb, uri.queryParameters);
      case '/api/v1/watching-now/details':
        return _watchingNowDetails(verb, uri.queryParameters);
      case '/api/v1/watching-now/episodes':
        return _watchingNowEpisodes(verb, uri.queryParameters);
      case '/api/v1/cache':
        return _clearCache(verb, uri.queryParameters);
      case '/api/v1/bookmarks':
        return _deleteBookmark(verb, uri.queryParameters);
      default:
        return _error(404, 'Unknown desktop API endpoint');
    }
  }

  DesktopApiGatewayResponse _channels(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'GET') return _methodNotAllowed('GET');
    final accountId = query['accountId']?.trim() ?? '';
    final categoryId = query['categoryId']?.trim() ?? '';
    final mode = _mode(query['mode']);
    final page = _positiveInt(query['page'], 1);
    final pageSize = _positiveInt(query['pageSize'], 100);
    final apiOffset = _nonNegativeInt(query['apiOffset'], 0);
    if (accountId.isEmpty ||
        categoryId.isEmpty ||
        mode == null ||
        page == null ||
        pageSize == null ||
        pageSize > 200 ||
        apiOffset == null) {
      return _error(
        400,
        'accountId, categoryId, valid mode, and bounded pagination are required',
      );
    }
    if (!(accountExists?.call(accountId) ?? false)) {
      return _error(404, 'Account not found');
    }
    return _json(200, {
      'items': <Object?>[],
      'nextPage': page + 1,
      'hasMore': false,
      'apiOffset': apiOffset,
    });
  }

  DesktopApiGatewayResponse _categories(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'GET') return _methodNotAllowed('GET');
    final accountId = query['accountId']?.trim() ?? '';
    if (accountId.isEmpty || _mode(query['mode']) == null) {
      return _error(400, 'accountId and a valid mode are required');
    }
    if (!(accountExists?.call(accountId) ?? false)) {
      return _error(404, 'Account not found');
    }
    return _json(200, <Object?>[]);
  }

  DesktopApiGatewayResponse _translationsResponse(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'GET') return _methodNotAllowed('GET');
    final rawKeys = query['keys'];
    if (rawKeys == null || rawKeys.trim().isEmpty) {
      return _error(400, 'keys are required');
    }
    final keys = rawKeys.split(',');
    if (keys.length > _translations.length) {
      return _error(400, 'Too many translation keys');
    }
    final translated = <String, String>{};
    for (final rawKey in keys) {
      final key = rawKey.trim();
      final value = _translations[key];
      if (value == null) return _error(400, 'Unsupported translation key');
      translated[key] = value;
    }
    return _json(200, translated);
  }

  DesktopApiGatewayResponse _watchingNowDetails(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'GET') return _methodNotAllowed('GET');
    final playbackId = query['playbackId']?.trim() ?? '';
    if (playbackId.isEmpty ||
        !(watchingSeriesExists?.call(playbackId) ?? false)) {
      return _error(404, 'Watching series not found or expired');
    }
    return _error(502, 'Unable to load series details');
  }

  DesktopApiGatewayResponse _watchingNowEpisodes(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'GET' && method != 'POST') {
      return _methodNotAllowed('GET,POST');
    }
    final playbackId = query['playbackId']?.trim() ?? '';
    final offset = _nonNegativeInt(query['offset'], 0);
    final limit = _positiveInt(query['limit'], 100);
    if (playbackId.isEmpty || offset == null || limit == null || limit > 200) {
      return _error(400, 'playbackId and bounded pagination are required');
    }
    if (!(watchingSeriesExists?.call(playbackId) ?? false)) {
      return _error(404, 'Watching series not found or expired');
    }
    return _json(200, {
      'items': <Object?>[],
      'offset': offset,
      'limit': limit,
      'nextOffset': offset,
      'hasMore': false,
    });
  }

  DesktopApiGatewayResponse _clearCache(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'DELETE') return _methodNotAllowed('DELETE');
    final accountId = query['accountId'];
    if (accountId != null && !(accountExists?.call(accountId) ?? false)) {
      return _error(404, 'Account not found');
    }
    return _json(200, {'status': 'ok'});
  }

  DesktopApiGatewayResponse _deleteBookmark(
    String method,
    Map<String, String> query,
  ) {
    if (method != 'DELETE') {
      return _methodNotAllowed('GET,POST,PATCH,DELETE');
    }
    final bookmarkId = query['bookmarkId']?.trim() ?? '';
    if (bookmarkId.isEmpty) return _error(400, 'bookmarkId is required');
    if (!(bookmarkExists?.call(bookmarkId) ?? false)) {
      return _error(404, 'Favourite not found');
    }
    return _json(200, {'status': 'ok'});
  }

  DesktopApiGatewayResponse _methodNotAllowed(String allowed) =>
      _response(405, {'error': 'Method not allowed'}, {'Allow': allowed});

  DesktopApiGatewayResponse _error(int status, String message) =>
      _json(status, {'error': message});

  DesktopApiGatewayResponse _json(int status, Object body) =>
      _response(status, body, const {});

  DesktopApiGatewayResponse _response(
    int status,
    Object body,
    Map<String, String> extraHeaders,
  ) => (
    statusCode: status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...extraHeaders,
    },
    body: jsonEncode(body),
  );

  String? _mode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'itv';
    final mode = raw.trim().toLowerCase();
    return const {'itv', 'vod', 'series'}.contains(mode) ? mode : null;
  }

  int? _positiveInt(String? raw, int defaultValue) {
    if (raw == null) return defaultValue;
    final value = int.tryParse(raw);
    return value != null && value > 0 ? value : null;
  }

  int? _nonNegativeInt(String? raw, int defaultValue) {
    if (raw == null) return defaultValue;
    final value = int.tryParse(raw);
    return value != null && value >= 0 ? value : null;
  }
}
