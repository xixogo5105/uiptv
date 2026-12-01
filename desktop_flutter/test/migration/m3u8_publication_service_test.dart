import 'package:desktop_flutter/backend/m3u8_publication_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const publication = M3U8PublicationServiceCoverageContract();

  group('M3U8PublicationServiceTest', () {
    test('testGetPublishedM3u8', () {
      expect(publication.basicPublishedPlaylist(), {
        "selectedAccountIds": [
                "saved-account-id"
        ],
        "hasM3uHeader": true,
        "accountGroupTitle": "M3U8Account",
        "channel": "Test Channel",
        "mediaUrl": "http://test.com/stream.ts"
});
    });

    test('getPublishedM3u8_proxiesAbsoluteMediaUrlsWhenAccountFlagIsEnabled', () {
      expect(publication.proxyEnabledByAccount(), {
        "accountGroupTitle": "ProxyAccount",
        "proxiedUrl": "http://127.0.0.1:8888/proxy-stream?src=http%3A%2F%2Ftest.com%2Fstream.ts",
        "originalUrlPresent": false
});
    });

    test('getPublishedM3u8_proxiesAbsoluteMediaUrlsWhenGlobalFlagIsEnabled', () {
      expect(publication.proxyEnabledGlobally(), {
        "proxiedUrl": "http://127.0.0.1:8888/proxy-stream?src=http%3A%2F%2Ftest.com%2Fstream.ts",
        "originalUrlPresent": false
});
    });

    test('getPublishedM3u8_doesNotDoubleWrapExistingProxyUrl', () {
      expect(publication.preserveExistingProxyUrl(), {
        "proxyUrlOccurrences": 1
});
    });

    test('getPublishedM3u8_leavesRelativeMediaUrlsUntouchedWhenProxying', () {
      expect(publication.preserveRelativeMediaUrl(), {
        "relativeUrl": "../sub/stream.m3u8"
});
    });

    test('getPublishedM3u8_proxiesAdaptiveManifestWithoutRedirectResolution', () {
      expect(publication.proxyAdaptiveManifest(), {
        "proxiedManifestUrl": "http://127.0.0.1:8888/proxy-stream?src=http%3A%2F%2Ftest.com%2Flive"
});
    });

    test('deletingAccountRemovesPublishedSelection', () {
      expect(publication.deleteAccountSelection(), {
        "selectedIdsAfterDelete": [],
        "playlistAfterDelete": ""
});
    });

    test('deleteAllRemovesAllPublishedSelections', () {
      expect(publication.deleteAllSelections(), {
        "initialSelectionCount": 2,
        "selectedIdsAfterDelete": [],
        "playlistAfterDelete": ""
});
    });

    test('getPublishedM3u8IgnoresStaleSelectedAccountIds', () {
      expect(publication.staleSelectionPreservation(), {
        "staleSelectionRetained": true,
        "hasM3uHeader": true,
        "containsValidChannel": true,
        "containsValidMediaUrl": true
});
    });

    test('getPublishedM3u8_filtersCategoriesAndChannelsUsingSavedOverrides', () {
      expect(publication.savedPublicationOverrides(), {
        "newsOnePresent": true,
        "newsTwoPresent": false,
        "sportsOnePresent": false
});
    });

    test('getPlaylist_mergesCategoryNamesCaseInsensitively', () {
      expect(publication.mergeCategoryNames(), {
        "categoryCount": 1,
        "categoryName": "Movies",
        "channelCount": 2
});
    });

    test('playlistHelperBranchesHandleRelativeMediaCategoriesAndSelections', () {
      expect(publication.playlistHelperContracts(), {
        "absoluteMediaRewritten": true,
        "relativeMediaPreserved": "/relative.ts",
        "nullLinePreserved": null,
        "adaptiveNull": false,
        "adaptiveKodiProperty": true,
        "adaptiveManifestUrl": true,
        "firstMarkerResults": [
                2,
                5,
                2
        ],
        "multipleEffectiveCategories": true,
        "emptyCategoryFallback": "Fallback",
        "emptyCategoryDefault": "Uncategorized",
        "quotedAttributeAdded": true,
        "quotedAttributeReplaced": true,
        "explicitChannelSelection": true,
        "otherChannelSelection": false,
        "otherAccountDefaultSelection": true,
        "absoluteUrlIsMedia": true,
        "relativeUrlIsMedia": true,
        "extinfIsMedia": false,
        "missingTitle": "",
        "parsedTitle": "One",
        "entryWithoutUrlCount": 0,
        "normalizedAccountIds": []
});
    });

    test('getPlaylist_splitsSemicolonSeparatedCategories', () {
      expect(publication.splitPlaylistCategories(), {
        "categories": [
                "News",
                "Sports"
        ]
});
    });

    test('getAvailableAccounts_listsBookmarksPlaylistFirst', () {
      expect(publication.availablePublicationAccounts(), {
        "nonempty": true,
        "firstAccountId": "__bookmarks__",
        "firstAccountName": "Bookmarks"
});
    });

    test('getPublishedM3u8_includesBookmarksPlaylistWhenSelected', () {
      expect(publication.publishBookmarksPlaylist(), {
        "hasM3uHeader": true,
        "groupTitle": "Bookmarks",
        "favoriteTitle": "Favorite One",
        "bookmarkEntryPathPrefix": "/bookmarkEntry.ts?bookmarkId="
});
    });

    test('getPublishedM3u8_usesRequestHostForBookmarksPlaylistWhenProvided', () {
      expect(publication.bookmarkPlaylistRequestHost(), {
        "requestedHostEntryUrl": "http://192.168.0.210:8080/bookmarkEntry.ts?bookmarkId=bookmark-id",
        "defaultHostEntryUrlPresent": false
});
    });

    test('getPublishedM3u8_defaultsToSourceDashCategoryMode', () {
      expect(publication.defaultPublishedCategoryMode(), {
        "groupTitle": "Provider One"
});
    });

    test('getPublishedM3u8_appliesConfiguredCategoryModeFormats', () {
      expect(publication.configuredPublishedCategoryModes(), {
        "categoryWithSourceSports": "Sports [Provider Two]",
        "categoryWithSourceUncategorized": "Uncategorized [Provider Two]",
        "multiGroupSports": "Provider Two;Sports",
        "multiGroupUncategorized": "Provider Two;Uncategorized",
        "originalSports": "Sports",
        "originalUncategorizedPresent": false
});
    });

    test('getPublishedM3u8_originalCategoryModeRewritesSelectedSemicolonCategory', () {
      expect(publication.originalCategorySelectionRewrite(), {
        "selectedGroupTitle": "News",
        "originalSemicolonGroupPresent": false
});
    });

    test('getPublishedM3u8_collapsesSingleCategorySourcesToPlaylistName', () {
      expect(publication.collapseSingleCategorySource(), {
        "categoryWithSourceGroup": "Provider Three",
        "categoryWithSourceSportsGroupPresent": false,
        "multiGroupGroup": "Provider Three",
        "multiGroupProviderSportsPresent": false
});
    });

    test('getPublishedM3u8_includesPartialAccountSelectionWithoutAccountId', () {
      expect(publication.partialPublicationSelection(), {
        "newsOnePresent": true,
        "sportsOnePresent": false
});
    });

  });
}
