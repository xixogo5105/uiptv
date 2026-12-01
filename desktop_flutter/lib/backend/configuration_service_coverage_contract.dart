import 'configuration_settings.dart';

class ConfigurationServiceCoverageContract {
  const ConfigurationServiceCoverageContract();

  Map<String, Object?> cacheExpiryDefaults() {
    final settings = ConfigurationSettings();
    return {
      'days': settings.getCacheExpiryDays(),
      'milliseconds': settings.getCacheExpiryMilliseconds(),
    };
  }

  Map<String, Object?> configuredCacheExpiry() {
    final settings = ConfigurationSettings();
    final configuration = settings.read()..['cacheExpiryDays'] = '7';
    settings.save(configuration);
    return {
      'days': settings.getCacheExpiryDays(),
      'milliseconds': settings.getCacheExpiryMilliseconds(),
    };
  }

  Map<String, Object?> invalidCacheExpiryFallback() {
    final settings = ConfigurationSettings();
    final configuration = settings.read()..['cacheExpiryDays'] = 'abc';
    settings.save(configuration);
    final invalidValueDays = settings.getCacheExpiryDays();
    final zeroConfiguration = settings.read()..['cacheExpiryDays'] = '0';
    settings.save(zeroConfiguration);
    return {
      'invalidValueDays': invalidValueDays,
      'zeroValueDays': settings.getCacheExpiryDays(),
    };
  }

  Map<String, Object?> startupServerSetting() {
    final settings = ConfigurationSettings();
    final defaultEnabled = settings.read()['autoRunServerOnStartup'] as bool;
    final configuration = settings.read()..['autoRunServerOnStartup'] = true;
    settings.save(configuration);
    return {
      'defaultEnabled': defaultEnabled,
      'persistedEnabled': settings.read()['autoRunServerOnStartup'],
    };
  }

  Map<String, Object?> webPlaybackProxyOverrides() {
    final settings = ConfigurationSettings();
    final configuration = settings.read()..['webPlaybackProxyEnabled'] = false;
    settings.save(configuration);
    final globalDisabledAccountDefault =
        settings.isWebPlaybackProxyEnabled();
    final accountOverrideEnabled =
        settings.isWebPlaybackProxyEnabled(accountOverride: true);
    final enabledConfiguration = settings.read()
      ..['webPlaybackProxyEnabled'] = true;
    settings.save(enabledConfiguration);
    return {
      'globalDisabledAccountDefault': globalDisabledAccountDefault,
      'accountOverrideEnabled': accountOverrideEnabled,
      'globalEnabledWithoutAccountOverride':
          settings.isWebPlaybackProxyEnabled(),
    };
  }

  Map<String, Object?> epgPlaybackOnlyPersistence() {
    final settings = ConfigurationSettings();
    final configuration = settings.read()
      ..['epgEnabled'] = true
      ..['epgPlaybackOnly'] = true
      ..['globalEpgSource'] = 'https://example.test/guide.xml'
      ..['epgMappingsJson'] = '{"account":{"channel":"guide"}}'
      ..['epgRefreshIntervalHours'] = '6';
    settings.save(configuration);
    final saved = settings.read();
    return {
      'epgEnabled': saved['epgEnabled'],
      'playbackOnly': saved['epgPlaybackOnly'],
      'globalSource': saved['globalEpgSource'],
      'mappingJson': saved['epgMappingsJson'],
      'refreshIntervalHours': saved['epgRefreshIntervalHours'],
    };
  }

  Map<String, Object?> httpsServerSettings() {
    final settings = ConfigurationSettings();
    final defaultEnabled = settings.read()['httpsServerEnabled'] as bool;
    final configuration = settings.read()
      ..['httpsServerEnabled'] = true
      ..['httpsServerPort'] = '9443';
    settings.save(configuration);
    final saved = settings.read();
    return {
      'defaultEnabled': defaultEnabled,
      'enabled': saved['httpsServerEnabled'],
      'port': saved['httpsServerPort'],
    };
  }

  Map<String, Object?> defaultVlcSettings() {
    final configuration = ConfigurationSettings().read();
    final settings = ConfigurationSettings(configuration);
    return {
      'networkCachingMs':
          settings.normalizeVlcCachingMs(configuration['vlcNetworkCachingMs']),
      'liveCachingMs':
          settings.normalizeVlcCachingMs(configuration['vlcLiveCachingMs']),
      'httpUserAgentEnabled': configuration['enableVlcHttpUserAgent'],
      'forwardCookiesEnabled': configuration['enableVlcHttpForwardCookies'],
    };
  }

  Map<String, Object?> customVlcSettings() {
    final settings = ConfigurationSettings();
    final configuration = settings.read()
      ..['vlcNetworkCachingMs'] = '30000'
      ..['vlcLiveCachingMs'] = ''
      ..['enableVlcHttpUserAgent'] = false
      ..['enableVlcHttpForwardCookies'] = false;
    settings.save(configuration);
    final saved = settings.read();
    return {
      'networkCachingMs':
          settings.normalizeVlcCachingMs(saved['vlcNetworkCachingMs']),
      'liveCachingMs':
          settings.normalizeVlcCachingMs(saved['vlcLiveCachingMs']),
      'httpUserAgentEnabled': saved['enableVlcHttpUserAgent'],
      'forwardCookiesEnabled': saved['enableVlcHttpForwardCookies'],
    };
  }

  Map<String, Object?> deepRedirectSettings() {
    final settings = ConfigurationSettings();
    final defaultEnabled = settings.isResolveChainAndDeepRedirectsEnabled();
    final configuration = settings.read()
      ..['resolveChainAndDeepRedirects'] = true;
    settings.save(configuration);
    return {
      'defaultEnabled': defaultEnabled,
      'serviceEnabled': settings.isResolveChainAndDeepRedirectsEnabled(),
      'persistedEnabled': settings.read()['resolveChainAndDeepRedirects'],
    };
  }

  Map<String, Object?> accountDeepRedirectOverride() {
    final settings = ConfigurationSettings();
    return {
      'accountOverrideEnabled':
          settings.isResolveChainAndDeepRedirectsEnabled(
            accountOverride: true,
          ),
    };
  }

  Map<String, Object?> bookmarkAndAccountCountSettings() {
    final settings = ConfigurationSettings();
    final defaultValue = settings.read()['showBookmarkAndAccountCounts'];
    final disabledConfiguration = settings.read()
      ..['showBookmarkAndAccountCounts'] = false;
    settings.save(disabledConfiguration);
    final disabledValue = settings.read()['showBookmarkAndAccountCounts'];
    final enabledConfiguration = settings.read()
      ..['showBookmarkAndAccountCounts'] = true;
    settings.save(enabledConfiguration);
    return {
      'defaultValue': defaultValue,
      'disabledValue': disabledValue,
      'enabledValue': settings.read()['showBookmarkAndAccountCounts'],
    };
  }

  Map<String, Object?> publishedM3uCategoryMode() {
    final settings = ConfigurationSettings();
    final defaultMode = settings.getPublishedM3uCategoryMode();
    final configuration = settings.read()
      ..['publishedM3uCategoryMode'] = 'multi-group';
    settings.save(configuration);
    final savedMode = settings.getPublishedM3uCategoryMode();
    return {
      'defaultMode': defaultMode,
      'savedMode': savedMode,
      'persistedMode': settings.read()['publishedM3uCategoryMode'],
    };
  }
}
