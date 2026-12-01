import 'dart:convert';

import 'package:desktop_flutter/backend/desktop_api_gateway_http.dart';
import 'package:test/test.dart';

void main() {
  const handler = DesktopApiV1GatewayHttpHandler();

  group('HttpDesktopApiV1GatewayServerTest', () {
    test('healthReturnsV1Status', () {
      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/health',
      );
      expect(response.statusCode, 200);
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      expect(json['status'], 'ok');
      expect(json['apiVersion'], 'v1');
    });

    test('unknownEndpointReturnsJson404', () {
      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/no-such-route',
      );
      expect(response.statusCode, 404);
      expect(
        response.headers['Content-Type']?.split(';').first,
        'application/json',
      );
    });

    test('channelsRejectInvalidModeAndUnboundedPageSize', () {
      final invalidMode = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/channels?accountId=1&categoryId=2&mode=unknown',
      );
      expect(invalidMode.statusCode, 400);

      final unboundedPage = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/channels?accountId=1&categoryId=2&pageSize=201',
      );
      expect(unboundedPage.statusCode, 400);
    });

    test('categoryRouteOnlyAllowsGet', () {
      final response = handler.handle(
        method: 'POST',
        requestTarget: '/api/v1/categories',
      );
      expect(response.statusCode, 405);
      expect(response.headers['Allow'], 'GET');
    });

    test('categoryRouteReturnsNotFoundForUnknownAccount', () {
      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/categories?accountId=missing-account&mode=itv',
      );
      expect(response.statusCode, 404);
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      expect(json['error'], 'Account not found');
    });

    test('translationsReturnLocalizedAllowlistedKeysOnly', () {
      final response = handler.handle(
        method: 'GET',
        requestTarget:
            '/api/v1/translations?keys=bookmarkRecent,autoManageCategories',
      );

      expect(response.statusCode, 200);
      final translations = jsonDecode(response.body) as Map<String, dynamic>;
      expect(translations['bookmarkRecent'], 'Recent');
      expect(translations['autoManageCategories'], 'Manage Categories');

      final unsupported = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/translations?keys=missingKey',
      );
      expect(unsupported.statusCode, 400);
    });

    test('flutterShellTranslationBatchAcceptsPlayerAndFavouriteLabels', () {
      const keys = [
        'commonInfo',
        'commonLoading',
        'autoFailedToReconnectAfter5Attempts',
        'autoSubtitleTracksSection',
        'autoBrowse',
        'autoSort',
        'autoSortAccountNameAscending',
        'autoSortAccountNameAscendingCompact',
        'autoSortAccountNameDescending',
        'autoSortAccountNameDescendingCompact',
      ];

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/translations?keys=${keys.join(',')}',
      );

      expect(response.statusCode, 200);
      expect((jsonDecode(response.body) as Map).length, 10);
    });

    test('flutterSettingsAndPlayerTranslationsAreAllowlisted', () {
      const keys = [
        'configDatabaseRestoreSummary',
        'configDatabaseSyncInProgress',
        'configExportDatabaseFailed',
        'configExportDatabaseSuccess',
        'configImportDatabaseFailed',
        'configImportDatabaseSuccess',
        'configRestoreBackupConfirm',
        'filterLockSetPasswordAction',
        'filterLockSetPasswordTitle',
        'filterLockStatusLocked',
        'filterLockStatusNotSet',
        'filterLockStatusUnlocked',
        'filterLockUnlockAction',
        'autoFit',
        'playerScaleCrop',
        'playerScaleStretch',
        'commonError',
        'autoAudioTracksSection',
        'autoNoAudioTracks',
        'autoNoOptions',
        'commonDisabled',
        'commonSystem',
        'autoPlay',
        'epgNow',
        'epgNext',
        'epgNoGuide',
        'epgOpenGuide',
        'playerPreviousItem',
        'playerNextItem',
        'autoHideThisBar',
        'autoReloadCache',
        'autoPinAccountOnTop',
      ];

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/translations?keys=${keys.join(',')}',
      );

      expect(response.statusCode, 200);
      expect((jsonDecode(response.body) as Map).length, 32);
    });

    test('bookmarkContextMenuTranslationsAreAllowlisted', () {
      const keys = [
        'autoAddTo',
        'autoRemoveFromFavorite',
        'autoAll',
        'autoBookmark',
        'autoRemoveBookmark',
        'autoEmbeddedPlayer',
      ];

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/translations?keys=${keys.join(',')}',
      );

      expect(response.statusCode, 200);
      expect((jsonDecode(response.body) as Map).length, 6);
    });

    test('watchingNowAndUpdateDialogTranslationsAreAllowlisted', () {
      const keys = [
        'autoUpdateAvailablePrompt',
        'autoUpdateCheckFailed',
        'autoYouAreCurrentlyOnTheLatestVersion',
        'autoUiptvVersion',
        'autoOk',
        'autoEpisodeNumber',
        'autoEpisodes',
        'autoViewEpisodes',
        'autoReloadFromServer',
        'autoRatingPrefix',
        'autoGenrePrefix',
        'autoReleasePrefix',
        'autoWatchingNow',
        'autoRemoveFromWatchingNowConfirm',
      ];

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/translations?keys=${keys.join(',')}',
      );

      expect(response.statusCode, 200);
      final translations = jsonDecode(response.body) as Map<String, dynamic>;
      expect(translations, hasLength(14));
      expect(translations.containsKey('autoUpdateAvailablePrompt'), isTrue);
      expect(translations.containsKey('autoEpisodeNumber'), isTrue);
    });

    test('watchingNowSeriesDetailsRejectUnknownOpaqueReferences', () {
      final details = handler.handle(
        method: 'GET',
        requestTarget:
            '/api/v1/watching-now/details?playbackId=unknown-reference',
      );
      expect(details.statusCode, 404);
      expect(details.body, isNot(contains('provider')));

      final removal = handler.handle(
        method: 'DELETE',
        requestTarget: '/api/v1/watching-now?playbackId=unknown-reference',
      );
      expect(removal.statusCode, 404);
      expect(removal.body, isNot(contains('provider')));
    });

    test('watchingNowEpisodesRejectsMissingOrExpiredOpaqueReferences', () {
      final missing = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/watching-now/episodes',
      );
      expect(missing.statusCode, 400);

      final expired = handler.handle(
        method: 'GET',
        requestTarget: '/api/v1/watching-now/episodes?playbackId=unknown',
      );
      expect(expired.statusCode, 404);
    });

    test('accountCacheClearingRequiresAnExistingLocalAccountId', () {
      final unknown = handler.handle(
        method: 'DELETE',
        requestTarget: '/api/v1/cache?accountId=unknown',
      );
      expect(unknown.statusCode, 404);

      final clearAll = handler.handle(
        method: 'DELETE',
        requestTarget: '/api/v1/cache',
      );
      expect(clearAll.statusCode, 200);
    });

    test('bookmarkDeleteRequiresAnExistingId', () {
      final missingParameter = handler.handle(
        method: 'DELETE',
        requestTarget: '/api/v1/bookmarks',
      );
      expect(missingParameter.statusCode, 400);

      final missingBookmark = handler.handle(
        method: 'DELETE',
        requestTarget: '/api/v1/bookmarks?bookmarkId=missing',
      );
      expect(missingBookmark.statusCode, 404);
    });
  });
}
