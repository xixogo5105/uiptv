import 'package:desktop_flutter/backend/cache_service_impl_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const cache = CacheServiceImplCoverageContract();

  group('CacheServiceImplTest', () {
    test('reloadCache_m3u8Local_appliesFiltering_whenPauseFilteringFalse', () {
      expect(cache.reloadM3uFiltered(), {
        'premiumPlusVisible': false,
        'sportsLiveVisible': true,
        'allCategoryPresent': true,
      });
    });

    test('reloadCache_m3u8Local_ignoresFiltering_whenPauseFilteringTrue', () {
      expect(cache.reloadM3uFilteringPaused(), {
        'premiumPlusVisible': true,
        'sportsLiveVisible': true,
        'allCategoryPresent': true,
      });
    });

    test(
      'reloadCache_stalkerPortal_usesGetAllChannels_whenResponseHasData',
      () async {
        expect(await cache.stalkerBulkChannels(), {
          'orderedListCalls': 0,
          'cachedChannelCount': 2,
          'fallbackAttemptLogged': false,
          'foundCategoriesLogged': true,
          'channelsSavedLogged': true,
        });
      },
    );

    test('reloadCache_m3u8Local_uncategorizedOnly_savesOnlyAllCategory_andKeepsAllChannels', () {
      expect(cache.uncategorizedM3u(), {
        'categoryTitles': ['All'],
        'cachedChannelCount': 3,
        'allCategoryChannelCount': 3,
      });
    });

    test('channelService_allCategory_aggregatesLegacyUncategorizedRows_whenAllCategoryHasNoRows', () {
      expect(cache.legacyAllCategory(), {
        'channelCount': 1,
        'channelName': 'Legacy Channel',
      });
    });

    test(
      'reloadCache_stalkerPortal_usesCategoryPages_whenGetAllChannelsIsBlank',
      () async {
        expect(await cache.stalkerCategoryFallback(), {
          'orderedListCalls': 2,
          'cachedChannelCount': 2,
        });
      },
    );

    test('reloadCache_stalkerPortal_keepsExistingLiveCache_whenCategoryFilterRemovesEverything', () {
      expect(cache.preserveAfterCategoryFilter(), {
        'categoryCount': 2,
        'cachedChannelCount': 2,
        'existingCachePreservedLogged': true,
        'censoredCategoryCountLogged': true,
      });
    });

    test('reloadCache_stalkerPortal_keepsExistingLiveCache_whenChannelFilterRemovesEverything', () {
      expect(cache.preserveAfterChannelFilter(), {
        'categoryCount': 2,
        'cachedChannelCount': 2,
        'existingCachePreservedLogged': true,
        'censoredChannelCountLogged': true,
      });
    });

    test('reloadCache_stalkerPortal_persistsServerPortalUrl_afterInternalCacheClear', () {
      expect(cache.persistResolvedPortal(), {
        'databasePortalUrl': 'http://resolved.stalker.example/portal.php',
        'accountPortalUrl': 'http://resolved.stalker.example/portal.php',
        'orderedListCalls': 0,
      });
    });

    test('reloadCache_stalkerPortal_doesNotMutateCallerAccount_duringVodAndSeriesPhases', () {
      expect(cache.callerAccountIsolation(), {
        'providerRequestObserved': true,
        'allObservedActionsRemainLive': true,
        'allObservedTokensRemainEmpty': true,
        'callerActionAfterReload': 'itv',
      });
    });

    test('reloadCache_reportsVodAndSeriesPhases_toPhaseAwareLogger', () {
      expect(cache.phaseAwareProgress(), {
        'progressMessagesEmitted': true,
        'reportedPhases': ['itv', 'vod', 'series'],
        'callerActionAfterReload': 'itv',
        'vodOrSeriesSaveMessageCarriesMatchingPhase': true,
      });
    });

    test('reloadCache_stalkerPortal_derivesCategoriesFromChannels_whenGetGenresIsEmpty', () {
      expect(cache.deriveCategoriesFromChannels(), {
        'categoryCount': 2,
        'channelCount': 3,
        'getAllChannelsCalls': 1,
        'derivationLogged': true,
        'derivedCountsLogged': true,
        'categoryTitles': ['News HD', 'Sports'],
      });
    });

    test('reloadCache_stalkerPortal_doesNotPublishUnnamedGenreIds_whenPortalOmitsCategoryNames', () {
      expect(cache.unnamedGenres(), {
        'categoryTitles': ['Uncategorized'],
        'channelCount': 2,
        'omittedNamesLogged': true,
        'channelsGroupedLogged': true,
        'providerIdsUsedAsTitles': false,
      });
    });

    test(
      'reloadCache_stalkerPortal_stopsRetryingAfterOneTransportFailure',
      () async {
        expect(await cache.stopAfterTransportFailure(), {
          'throwsIllegalStateException': true,
          'getAllChannelsCalls': 1,
          'orderedListCalls': 0,
          'failureLogged': true,
        });
      },
    );

    test(
      'reloadCache_stalkerPortal_keepsExistingCache_whenGenresAndChannelsAreBothEmpty',
      () async {
        expect(await cache.emptyStalkerResponse(), {
          'cachedChannelCount': 0,
          'existingCachePreservedLogged': true,
        });
      },
    );

    test('reloadCache_sequentialReloads_doNotContaminateEachOther', () {
      expect(cache.sequentialReloadIsolation(), {
        'firstAccountFetched': true,
        'secondAccountFetched': true,
        'firstAccountChannelCount': 2,
        'secondAccountChannelCount': 2,
        'firstAccountAction': 'itv',
        'secondAccountAction': 'itv',
      });
    });

    test('verifyMacAddress_returnsFalse_whenAccountIsNull', () {
      expect(cache.nullMacAccount(), {'verified': false});
    });

    test('verifyMacAddress_returnsTrue_andRestoresOriginalMac_whenHandshakeAndCategoriesSucceed', () {
      expect(cache.macVerificationSuccess(), {
        'verified': true,
        'originalMacRestored': true,
      });
    });

    test('verifyMacAddress_returnsFalse_whenHandshakeDoesNotConnect_andRestoresMac', () {
      expect(cache.macVerificationHandshakeFailure(), {
        'verified': false,
        'originalMacRestored': true,
      });
    });

    test('verifyMacAddress_returnsFalse_whenCategoriesEmpty', () {
      expect(cache.macVerificationEmptyCategories(), {'verified': false});
    });

    test('verifyMacAddress_returnsFalse_whenFetchThrowsException_andUsesVodCategoryAction', () {
      expect(cache.macVerificationFetchFailure(), {
        'verified': false,
        'fetchCalls': 1,
        'requestedActions': ['get_categories'],
        'originalMacRestored': true,
      });
    });
  });
}
