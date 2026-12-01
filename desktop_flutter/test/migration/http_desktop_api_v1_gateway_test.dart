import 'package:desktop_flutter/backend/http_desktop_api_v1_gateway_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const gateway = HttpDesktopApiV1GatewayCoverageContract();

  group('HttpDesktopApiV1GatewayServerTest backend API cases', () {
    test('accountCanBeCreatedWithoutExposingItInTheSummaryResponse', () {
      expect(gateway.accountCreation(), {
        "status": 201,
        "detail": {
                "accountName": "created-account",
                "type": "M3U8_URL",
                "m3u8Path": "http://playlist.test/list.m3u",
                "cacheEnabled": false
        },
        "summaryContainsPlaylistUrl": false,
        "summaryContainsPasswordField": false
});
    });

    test('accountDetailsCanBeUpdatedAndDeletedByDatabaseId', () {
      expect(gateway.accountUpdateAndDelete(), {
        "getStatus": 200,
        "detailDbIdMatches": true,
        "detailPassword": "old-password",
        "detailMac": "00:11:22:33:44:55",
        "detailPinned": true,
        "detailLeaksToken": false,
        "updateStatus": 200,
        "savedUsername": "new-user",
        "savedPassword": "new-password",
        "savedUrl": "http://updated-provider.test/",
        "cacheEnabledAfterUpdate": false,
        "pinnedAfterUpdate": false,
        "deleteStatus": 200,
        "accountsRemaining": 0
});
    });

    test('macVerificationIsLimitedToSavedStalkerAccounts', () {
      expect(gateway.unsupportedMacVerification(), {
        "unsupportedAccountStatus": 400,
        "errorMentionsStalkerOnly": true,
        "wrongMethodStatus": 405,
        "allowHeader": "POST"
});
    });

    test('stalkerMacVerificationReturnsSafeValidityAndAccountInfo', () {
      expect(gateway.safeMacVerification(), {
        "status": 200,
        "macAddress": "00:AA:BB:CC:DD:EE",
        "valid": true,
        "expiryDate": "2027-04-14 00:00:00",
        "statusLabel": "unknown",
        "leaksProviderToken": false,
        "leaksStoredPassword": false
});
    });

    test('accountUpdateRejectsUnknownFieldsAndWrongValueTypes', () {
      expect(gateway.invalidAccountUpdate(), {
        "unknownFieldStatus": 400,
        "wrongTypeStatus": 400,
        "pinToTopRemainsFalse": true
});
    });

    test('categoryContextRemovalUsesTheSelectedModeAndLocalCategoryIds', () {
      expect(gateway.removeCategoryContext(), {
        "status": 200,
        "removedCategoryCount": 1,
        "categoriesRemaining": 0
});
    });

    test('categoryContextRemovalRejectsTheAllCategorySentinel', () {
      expect(gateway.rejectAllCategoryRemoval(), {
        "status": 400
});
    });

    test('bulkImportUsesExistingParserAndDoesNotReturnPlaylistCredentials', () {
      expect(gateway.safeBulkImport(), {
        "status": 201,
        "count": 1,
        "itemsLength": 1,
        "verificationAccountIdsLength": 1,
        "accountCount": 1,
        "responseLeaksCredentialUrl": false,
        "responseLeaksPasswordParameter": false,
        "responseLeaksUsername": false,
        "responseLeaksSecret": false
});
    });

    test('bulkImportRejectsUnknownFormatAndEmptyData', () {
      expect(gateway.rejectInvalidBulkImport(), {
        "unknownFormatStatus": 400,
        "emptyDataStatus": 400
});
    });

    test('logsAreRedactedAndAboutReturnsRuntimeMetadata', () {
      expect(gateway.redactedLogsAndAbout(), {
        "clearStatus": 200,
        "logsStatus": 200,
        "containsRedactionMarker": true,
        "leaksUsername": false,
        "leaksPassword": false,
        "leaksToken": false,
        "aboutStatus": 200,
        "versionNonblank": true,
        "runtimeVersionNonblank": true,
        "projectUrl": "https://github.com/xixogo5105/uiptv"
});
    });

    test('desktopSettingsSaveValidatedValuesWithoutReturningSecrets', () {
      expect(gateway.desktopSettingsPersistence(), {
        "initialStatus": 200,
        "tmdbTokenConfigured": true,
        "filterLockConfigured": true,
        "pauseFilteringPresent": true,
        "lightweightModeInitiallyEnabled": false,
        "embeddedPlayerPath": "__embedded_player__",
        "webBrowserPlayerPath": "__web_browser_player__",
        "getLeaksTmdbToken": false,
        "getLeaksFilterHash": false,
        "saveStatus": 200,
        "savedDefaultPlayerPath": "__web_browser_player__",
        "savedThemeMode": "dark",
        "savedServerPort": "8181",
        "savedZoomPercent": 125,
        "savedCacheExpiryDays": 42,
        "restartRequired": true,
        "putLeaksTmdbToken": false,
        "putLeaksFilterHash": false,
        "persistedThemeMode": "dark",
        "persistedEpgEnabled": true,
        "persistedEmbeddedPlayer": false,
        "persistedLightweightMode": true
});
    });

    test('desktopSettingsRejectInvalidPortsWithoutChangingStoredValues', () {
      expect(gateway.rejectInvalidServerPort(), {
        "status": 400,
        "storedPortUnchanged": true
});
    });

    test('filterLockRequiresUnlockBeforeReturningOrUpdatingProtectedKeywords', () {
      expect(gateway.filterLockLifecycle(), {
        "setPasswordStatus": 200,
        "setResponseLeaksPassword": false,
        "setResponseLeaksHashFormat": false,
        "lockedFiltersStatus": 423,
        "wrongPasswordStatus": 401,
        "unlockStatus": 200,
        "unlocked": true,
        "updateStatus": 200,
        "savedCategoryFilter": "adult,xxx",
        "savedChannelFilter": "restricted",
        "pauseFiltering": false,
        "lockedAfterRelock": false
});
    });

    test('backupArchiveCanBeExportedAndRestoredThroughTheLocalApi', () {
      expect(gateway.backupExportRestore(), {
        "exportStatus": 200,
        "contentType": "application/zip",
        "archiveLengthGreaterThanFour": true,
        "zipSignature": "PK",
        "restoreStatus": 200,
        "restoredServerPort": "8177",
        "databaseBytesPositive": true,
        "archiveBytesPositive": true
});
    });

    test('cacheReloadJobSkipsDisabledCacheAccountsWithoutProviderRequests', () async {
      expect(await gateway.disabledCacheReloadJob(), {
        "availableStatus": 200,
        "availableAccountCount": 1,
        "accountCacheEnabled": false,
        "availableLeaksPassword": false,
        "startStatus": 202,
        "startLeaksPassword": false,
        "jobStatus": "completed",
        "accountJobStatus": "skipped",
        "providerCalls": 0,
        "statusLeaksPassword": false,
        "statusLeaksProviderHost": false
});
    });

    test('watchingNowEpisodesUseOpaqueIdsAndKeepProviderCommandsOnTheJavaSide', () {
      expect(gateway.safeWatchingNowEpisodes(), {
        "status": 200,
        "itemCount": 2,
        "firstTitle": "Episode One",
        "season": "1",
        "playbackIdLengthGreaterThanTwenty": true,
        "leaksProviderEpisodeId": false,
        "leaksProviderHost": false,
        "leaksCommandField": false
});
    });

    test('bookmarkListReturnsBoundedSafeDtos', () {
      expect(gateway.safeBookmarkList(), {
        "status": 200,
        "itemCount": 1,
        "channelName": "Station",
        "leaksProviderChannelId": false,
        "leaksPassword": false,
        "leaksProviderUrl": false
});
    });

    test('bookmarkCategoriesReturnsPersistedSafeCategoryValues', () {
      expect(gateway.safeBookmarkCategoryList(), {
        "status": 200,
        "itemCount": 1,
        "idNonblank": true,
        "name": "Sports"
});
    });

    test('bookmarkCategoriesCanBeAddedAndRemoved', () {
      expect(gateway.bookmarkCategoryCrud(), {
        "createStatus": 201,
        "listCountAfterCreate": 1,
        "deleteStatus": 200,
        "categoryCountAfterDelete": 0
});
    });

    test('watchingNowSeriesDetailsLoadsMetadataWithoutAccountOrProviderCalls', () {
      expect(gateway.watchingNowMetadataOnly(), {
        "status": 200,
        "name": "Dark",
        "poster": "https://images.test/tmdb-poster.png",
        "plot": "A family mystery unfolds across time.",
        "firstEpisodeMetadataTitle": "Secrets",
        "metadataLookupCalled": true,
        "handshakeCalls": 0,
        "providerFetchCalls": 0
});
    });

    test('bookmarkListCanFilterBySavedBookmarkCategoryId', () {
      expect(gateway.bookmarkCategoryFilter(), {
        "status": 200,
        "itemCount": 1,
        "categoryId": "saved-category",
        "channelName": "Station"
});
    });

    test('recentBookmarksAreSeparateFromSavedBookmarksAndCanBeCleared', () {
      expect(gateway.recentBookmarksAndClear(), {
        "listStatus": 200,
        "itemCount": 1,
        "channelName": "Recent station",
        "idPrefix": "recent:",
        "isBookmarked": false,
        "mode": "itv",
        "leaksSecret": false,
        "leaksProviderHost": false,
        "clearStatus": 200,
        "recentCountAfterClear": 0
});
    });

    test('recentBookmarkCanBeMovedToCategoryAndRemovedWithoutRemovingFavourite', () {
      expect(gateway.moveAndRemoveRecentBookmark(), {
        "moveStatus": 200,
        "savedCategoryMatches": true,
        "removeRecentStatus": 200,
        "recentCountAfterRemoval": 0,
        "savedFavouriteCount": 1
});
    });

    test('bookmarkCreationResolvesCachedRowsFromLocalIds', () {
      expect(gateway.bookmarkCreationUsesLocalIds(), {
        "status": 200,
        "result": "saved",
        "bookmarkIdNonblank": true,
        "leaksProviderChannelId": false,
        "leaksStreamSecret": false
});
    });

    test('watchingNowReturnsSafeSeriesSummariesAndBoundsPagination', () {
      expect(gateway.safeWatchingNowList(), {
        "status": 200,
        "episodeName": "Episode One",
        "playbackIdNonblank": true,
        "leaksSeriesId": false,
        "leaksEpisodeId": false,
        "leaksCategoryId": false,
        "leaksAccountPassword": false,
        "limit201Status": 400
});
    });

    test('watchingNowSearchRunsBeforePagination', () {
      expect(gateway.watchingNowSearchBeforePagination(), {
        "status": 200,
        "seriesCount": 1,
        "seriesTitle": "Target outside first page",
        "hasMoreSeries": false
});
    });

    test('categorySearchUsesProviderIdAndReturnsLocalId', () {
      expect(gateway.categorySearchIdentity(), {
        "searchStatus": 200,
        "matchCount": 1,
        "resultDbIdMatchesLocalRow": true,
        "responseLeaksProviderId": false,
        "aliasMatchCount": 0
});
    });

    test('publicationPersistsSettingsUsedByThePublishedPlaylist', () {
      expect(gateway.publicationSettingsPersistence(), {
        "saveStatus": 200,
        "publishedMode": "original",
        "publishedAccountIds": [
                "__bookmarks__"
        ]
});
    });

    test('episodeReloadInvokesProviderServiceWithWatchingHistoryIdentity', () {
      expect(gateway.watchingNowEpisodeReload(), {
        "status": 200,
        "providerServiceCalledWithLocalAccountAndProviderSeriesIdentity": true
});
    });

    test('xtremeAccountUpdatePersistsAlternatesAndChangesTheDefaultCredential', () {
      expect(gateway.xtremeCredentialUpdate(), {
        "status": 200,
        "responseDefaultUsername": "new",
        "responseCredentialCount": 2,
        "persistedUsername": "new",
        "persistedPassword": "new-pass"
});
    });

    test('remoteSyncApprovalWaitsForAnExplicitDesktopDecision', () {
      expect(gateway.remoteSyncApprovalDecision(), {
        "incomingStatus": 200,
        "promptContainsVerificationCode": true,
        "decisionPendingBeforeRequest": true,
        "denyStatus": 200,
        "decisionResult": false
});
    });

  });
}
