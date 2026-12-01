/// Dart-side configuration value store for backend settings.
///
/// The current migration target supplies the store contents from its database
/// adapter. This class owns the Java-compatible defaults, normalization, and
/// setting resolution rules independently of that persistence mechanism.
class ConfigurationSettings {
  ConfigurationSettings([Map<String, Object?> initialValues = const {}])
    : _values = {..._defaults, ...initialValues};

  static const int defaultCacheExpiryDays = 30;
  static const int _millisecondsPerDay = 24 * 60 * 60 * 1000;
  static const String defaultVlcCachingMs = '1000';
  static const String defaultPublishedM3uCategoryMode = 'source-dash-category';
  static const Set<String> _vlcCachingOptions = {
    '',
    '1000',
    '2000',
    '3000',
    '4000',
    '5000',
    '10000',
    '15000',
    '20000',
    '25000',
    '30000',
    '60000',
  };
  static const Set<String> _publishedM3uCategoryModes = {
    'original',
    'source-dash-category',
    'category-with-source',
    'multi-group',
  };

  static const Map<String, Object?> _defaults = {
    'autoRunServerOnStartup': false,
    'httpsServerEnabled': false,
    'epgEnabled': false,
    'epgPlaybackOnly': false,
    'globalEpgSource': '',
    'epgMappingsJson': '{}',
    'epgRefreshIntervalHours': '2',
    'vlcNetworkCachingMs': null,
    'vlcLiveCachingMs': null,
    'enableVlcHttpUserAgent': true,
    'enableVlcHttpForwardCookies': true,
    'resolveChainAndDeepRedirects': false,
    'webPlaybackProxyEnabled': true,
    'showBookmarkAndAccountCounts': true,
    'publishedM3uCategoryMode': null,
  };

  Map<String, Object?> _values;

  /// Reads a detached snapshot, matching the Java service's read/save flow.
  Map<String, Object?> read() => Map<String, Object?>.of(_values);

  /// Replaces the stored configuration value set.
  void save(Map<String, Object?> values) {
    _values = Map<String, Object?>.of(values);
  }

  int getCacheExpiryDays() {
    final raw = _values['cacheExpiryDays']?.toString().trim();
    if (raw == null || raw.isEmpty) return defaultCacheExpiryDays;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed <= 0 || parsed > 2147483647) {
      return defaultCacheExpiryDays;
    }
    return parsed;
  }

  int getCacheExpiryMilliseconds() =>
      getCacheExpiryDays() * _millisecondsPerDay;

  String normalizeVlcCachingMs(Object? rawValue) {
    if (rawValue == null) return defaultVlcCachingMs;
    final value = rawValue.toString().trim();
    return _vlcCachingOptions.contains(value) ? value : defaultVlcCachingMs;
  }

  bool isWebPlaybackProxyEnabled({bool accountOverride = false}) =>
      _boolean('webPlaybackProxyEnabled', defaultValue: true) ||
      accountOverride;

  bool isResolveChainAndDeepRedirectsEnabled({bool accountOverride = false}) =>
      _boolean('resolveChainAndDeepRedirects') || accountOverride;

  String getPublishedM3uCategoryMode() {
    final raw = _values['publishedM3uCategoryMode']?.toString().trim();
    if (raw == null || raw.isEmpty) return defaultPublishedM3uCategoryMode;
    final normalized = raw.toLowerCase();
    return _publishedM3uCategoryModes.contains(normalized)
        ? normalized
        : defaultPublishedM3uCategoryMode;
  }

  bool _boolean(String key, {bool defaultValue = false}) {
    final value = _values[key];
    if (value is bool) return value;
    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
          return true;
        case 'false':
        case '0':
          return false;
      }
    }
    return defaultValue;
  }
}
