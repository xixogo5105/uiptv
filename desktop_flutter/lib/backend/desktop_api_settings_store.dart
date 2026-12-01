class DesktopApiSettingsStore {
  DesktopApiSettingsStore({Map<String, Object?> initialValues = const {}})
    : _values = {
        'playerPath1': '',
        'playerPath2': '',
        'playerPath3': '',
        'defaultPlayerPath': '__embedded_player__',
        'embeddedPlayer': true,
        'wideView': false,
        'themeMode': 'system',
        'serverPort': '8888',
        'httpsServerPort': '',
        'httpsServerEnabled': false,
        'autoRunServerOnStartup': false,
        'uiZoomPercent': '100',
        'cacheExpiryDays': '30',
        'languageLocale': 'en-US',
        'epgEnabled': false,
        'lightweightModeEnabled': false,
        'pauseFiltering': true,
        ...initialValues,
      } {
    _tmdbReadAccessToken = initialValues['tmdbReadAccessToken'] as String?;
    _filterLockHash = initialValues['filterLockHash'] as String?;
    _values.remove('tmdbReadAccessToken');
    _values.remove('filterLockHash');
  }

  static const _stringFields = <String>{
    'playerPath1', 'playerPath2', 'playerPath3', 'defaultPlayerPath',
    'serverPort', 'httpsServerPort', 'cacheExpiryDays', 'uiZoomPercent',
    'languageLocale', 'themeMode', 'tmdbReadAccessToken',
  };
  static const _booleanFields = <String>{
    'embeddedPlayer', 'wideView', 'autoRunServerOnStartup',
    'httpsServerEnabled', 'enableThumbnails', 'resolveChainAndDeepRedirects',
    'webPlaybackProxyEnabled', 'showBookmarkAndAccountCounts', 'epgEnabled',
    'lightweightModeEnabled',
  };
  static const _zoomOptions = <int>{
    50, 75, 80, 90, 95, 100, 105, 110, 115, 120, 125, 133, 140, 150, 170,
    200, 250, 300,
  };

  final Map<String, Object?> _values;
  String? _tmdbReadAccessToken;
  String? _filterLockHash;

  Map<String, Object?> read({bool restartRequired = false}) => {
    for (final entry in _values.entries)
      if (entry.key != 'pauseFiltering') entry.key: entry.value,
    'embeddedPlayerPath': '__embedded_player__',
    'webBrowserPlayerPath': '__web_browser_player__',
    'pauseFiltering': _values['pauseFiltering'],
    'uiZoomPercent': int.tryParse('${_values['uiZoomPercent']}') ?? 100,
    'cacheExpiryDays': int.tryParse('${_values['cacheExpiryDays']}') ?? 30,
    'tmdbTokenConfigured': (_tmdbReadAccessToken ?? '').trim().isNotEmpty,
    'filterLockConfigured': (_filterLockHash ?? '').trim().isNotEmpty,
    'restartRequired': restartRequired,
  };

  int save(Map<String, Object?> request) {
    if (request.keys.any((key) =>
        !_stringFields.contains(key) && !_booleanFields.contains(key))) {
      return 400;
    }
    for (final key in request.keys) {
      if (_stringFields.contains(key) && request[key] is! String) return 400;
      if (_booleanFields.contains(key) && request[key] is! bool) return 400;
      if (request[key] is String && (request[key] as String).length > 4096) {
        return 400;
      }
    }

    final next = Map<String, Object?>.of(request);
    final serverPort = next['serverPort'];
    if (serverPort != null) {
      final parsed = int.tryParse((serverPort as String).trim());
      if (parsed == null || parsed < 1 || parsed > 65535) return 400;
      next['serverPort'] = '$parsed';
    }
    final httpsPort = next['httpsServerPort'];
    if (httpsPort != null && (httpsPort as String).trim().isNotEmpty) {
      final parsed = int.tryParse(httpsPort.trim());
      if (parsed == null || parsed < 1 || parsed > 65535) return 400;
      next['httpsServerPort'] = '$parsed';
    }
    final expiry = next['cacheExpiryDays'];
    if (expiry != null) {
      final parsed = int.tryParse((expiry as String).trim());
      if (parsed == null || parsed < 1 || parsed > 3650) return 400;
      next['cacheExpiryDays'] = '$parsed';
    }
    final zoom = next['uiZoomPercent'];
    if (zoom != null) {
      final parsed = int.tryParse((zoom as String).trim());
      if (parsed == null || !_zoomOptions.contains(parsed)) return 400;
      next['uiZoomPercent'] = '$parsed';
    }
    if (next['themeMode'] case final String theme
        when !const {'light', 'dark', 'system'}.contains(theme.toLowerCase())) {
      return 400;
    }

    final previousServerPort = _values['serverPort'];
    final previousHttpsPort = _values['httpsServerPort'];
    final previousHttpsEnabled = _values['httpsServerEnabled'];
    final previousEmbedded = _values['embeddedPlayer'];
    for (final entry in next.entries) {
      if (entry.key == 'tmdbReadAccessToken') {
        _tmdbReadAccessToken = (entry.value as String).trim();
      } else {
        _values[entry.key] = entry.value is String
            ? (entry.value as String).trim()
            : entry.value;
      }
    }
    _values['restartRequired'] =
        (next.containsKey('serverPort') &&
            _values['serverPort'] != previousServerPort) ||
        (next.containsKey('httpsServerPort') &&
            _values['httpsServerPort'] != previousHttpsPort) ||
        (next.containsKey('httpsServerEnabled') &&
            _values['httpsServerEnabled'] != previousHttpsEnabled) ||
        (next.containsKey('embeddedPlayer') &&
            _values['embeddedPlayer'] != previousEmbedded);
    return 200;
  }

  void setFilterLockHash(String? value) => _filterLockHash = value;
}
