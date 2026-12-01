import 'package:desktop_flutter/backend/configuration_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const configuration = ConfigurationServiceCoverageContract();

  group('ConfigurationServiceTest', () {
    test('cacheExpiry_defaultsTo30Days_whenNotConfigured', () {
      expect(configuration.cacheExpiryDefaults(), {'days': 30, 'milliseconds': 30 * 24 * 60 * 60 * 1000});
    });
    test('cacheExpiry_usesConfiguredPositiveDays', () {
      expect(configuration.configuredCacheExpiry(), {'days': 7, 'milliseconds': 7 * 24 * 60 * 60 * 1000});
    });
    test('cacheExpiry_fallsBackToDefault_whenInvalidOrZero', () {
      expect(configuration.invalidCacheExpiryFallback(), {'invalidValueDays': 30, 'zeroValueDays': 30});
    });
    test('autoRunServerOnStartup_defaultsToFalse_andPersistsWhenEnabled', () {
      expect(configuration.startupServerSetting(), {'defaultEnabled': false, 'persistedEnabled': true});
    });
    test('webPlaybackProxy_isEnabledByGlobalOrAccountSetting', () {
      expect(configuration.webPlaybackProxyOverrides(), {
        'globalDisabledAccountDefault': false, 'accountOverrideEnabled': true,
        'globalEnabledWithoutAccountOverride': true,
      });
    });
    test('epgPlaybackOnly_persistsWithoutShiftingOtherEpgSettings', () {
      expect(configuration.epgPlaybackOnlyPersistence(), {
        'epgEnabled': true, 'playbackOnly': true,
        'globalSource': 'https://example.test/guide.xml',
        'mappingJson': '{"account":{"channel":"guide"}}', 'refreshIntervalHours': '6',
      });
    });
    test('httpsServerSettings_defaultDisabled_andPersistWhenEnabled', () {
      expect(configuration.httpsServerSettings(), {'defaultEnabled': false, 'enabled': true, 'port': '9443'});
    });
    test('vlcSettings_defaultToOneSecondCaching_andEnabledFlags', () {
      expect(configuration.defaultVlcSettings(), {
        'networkCachingMs': '1000', 'liveCachingMs': '1000',
        'httpUserAgentEnabled': true, 'forwardCookiesEnabled': true,
      });
    });
    test('vlcSettings_persistCustomValues', () {
      expect(configuration.customVlcSettings(), {
        'networkCachingMs': '30000', 'liveCachingMs': '',
        'httpUserAgentEnabled': false, 'forwardCookiesEnabled': false,
      });
    });
    test('resolveChainAndDeepRedirects_defaultsToDisabled_andPersistsWhenEnabled', () {
      expect(configuration.deepRedirectSettings(), {'defaultEnabled': false, 'serviceEnabled': true, 'persistedEnabled': true});
    });
    test('resolveChainAndDeepRedirects_accountOverrideEnablesFeatureWhenGlobalIsDisabled', () {
      expect(configuration.accountDeepRedirectOverride(), {'accountOverrideEnabled': true});
    });
    test('showBookmarkAndAccountCounts_defaultsToEnabled_andPersistsBothValues', () {
      expect(configuration.bookmarkAndAccountCountSettings(), {'defaultValue': true, 'disabledValue': false, 'enabledValue': true});
    });
    test('publishedM3uCategoryMode_defaultsToSourceDashCategory_andPersistsCustomValue', () {
      expect(configuration.publishedM3uCategoryMode(), {
        'defaultMode': 'source-dash-category', 'savedMode': 'multi-group', 'persistedMode': 'multi-group',
      });
    });
  });
}
