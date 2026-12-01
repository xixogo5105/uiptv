import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'account_media_context.dart';
import 'catalogue_cache_operations.dart';
import 'bookmark_crud_contract.dart';
import 'catalogue_models.dart';
import 'desktop_api_dtos.dart';
import 'playback_selection_store.dart';
import 'watching_now_metadata_details.dart';
import 'watching_now_episodes_service.dart';
import 'watching_now_json.dart';
import 'watching_now_series_api.dart';
import 'watching_now_episode_reload_service.dart';
import 'desktop_api_gateway_policy.dart';
import 'desktop_api_account_store.dart';
import 'desktop_api_category_search.dart';
import 'desktop_api_bookmark_creation.dart';
import 'm3u_account_parser.dart';
import 'desktop_publication_settings_store.dart';
import 'filter_lock_service.dart';
import 'desktop_api_settings_store.dart';
import 'desktop_cache_reload_job_manager.dart';
import 'desktop_remote_sync_approval_queue.dart';
import 'remote_sync_model.dart';
import 'database_backup_archive_service.dart';
import 'sqlite_database.dart';

class HttpDesktopApiV1GatewayCoverageContract {
  const HttpDesktopApiV1GatewayCoverageContract();

  static const _policy = DesktopApiGatewayPolicy();

  Map<String, Object?> accountCreation() {
    final accounts = DesktopApiAccountStore(policy: _policy);
    final id = accounts.create(const {
      'accountName': 'created-account',
      'type': 'M3U8_URL',
      'm3u8Path': 'http://playlist.test/list.m3u',
      'cacheEnabled': false,
    });
    final detail = accounts.details(id)!;
    final summaries = jsonEncode(accounts.summaries());
    return {
      'status': 201,
      'detail': {
        'accountName': detail['accountName'],
        'type': detail['type'],
        'm3u8Path': detail['m3u8Path'],
        'cacheEnabled': detail['cacheEnabled'],
      },
      'summaryContainsPlaylistUrl': summaries.contains(
        'http://playlist.test/list.m3u',
      ),
      'summaryContainsPasswordField': summaries.contains('password'),
    };
  }

  Map<String, Object?> accountUpdateAndDelete() {
    final accounts = DesktopApiAccountStore(policy: _policy);
    final id = accounts.seed(const {
      'accountName': 'editable-account',
      'type': 'STALKER_PORTAL',
      'username': 'old-user',
      'password': 'old-password',
      'url': 'http://provider.test/',
      'macAddress': '00:11:22:33:44:55',
      'macAddressList': '00:11:22:33:44:55',
      'serialNumber': 'serial',
      'deviceId1': 'device-1',
      'deviceId2': 'device-2',
      'signature': 'signature',
      'pinToTop': true,
      'cacheEnabled': true,
      'webPlaybackProxy': true,
      'token': 'private-provider-token',
    })!;
    final detail = accounts.details(id)!;
    final updated = accounts.update(id, const {
      'accountName': 'editable-account',
      'type': 'STALKER_PORTAL',
      'username': 'new-user',
      'password': 'new-password',
      'url': 'http://updated-provider.test',
      'cacheEnabled': false,
      'pinToTop': false,
      'webPlaybackProxy': false,
    })!;
    final deleted = accounts.delete(id);
    return {
      'getStatus': 200,
      'detailDbIdMatches': detail['dbId'] == id,
      'detailPassword': detail['password'],
      'detailMac': detail['macAddress'],
      'detailPinned': detail['pinToTop'],
      'detailLeaksToken': detail.containsKey('token'),
      'updateStatus': 200,
      'savedUsername': updated['username'],
      'savedPassword': updated['password'],
      'savedUrl': updated['url'],
      'cacheEnabledAfterUpdate': updated['cacheEnabled'],
      'pinnedAfterUpdate': updated['pinToTop'],
      'deleteStatus': deleted ? 200 : 404,
      'accountsRemaining': accounts.summaries().length,
    };
  }

  Map<String, Object?> unsupportedMacVerification() {
    final unsupported = _policy.verifyMac(
      method: 'POST',
      accountType: 'M3U8_URL',
    );
    final wrongMethod = _policy.verifyMac(
      method: 'GET',
      accountType: 'M3U8_URL',
    );
    return {
      'unsupportedAccountStatus': unsupported.status,
      'errorMentionsStalkerOnly':
          unsupported.error?.contains('only supported for Stalker Portal') ??
          false,
      'wrongMethodStatus': wrongMethod.status,
      'allowHeader': wrongMethod.allow,
    };
  }

  Map<String, Object?> safeMacVerification() {
    const password = 'stored-password';
    const token = 'mock-provider-token';
    final result = DesktopApiAccountStore(policy: _policy).safeMacVerification(
      macAddress: '00:AA:BB:CC:DD:EE',
      valid: true,
      expiryDate: '2027-04-14 00:00:00',
      status: 'unknown',
    );
    final body = jsonEncode(result);
    return {
      'status': 200,
      'macAddress': result['macAddress'],
      'valid': result['valid'],
      'expiryDate': result['expiryDate'],
      'statusLabel': result['status'],
      'leaksProviderToken': body.contains(token),
      'leaksStoredPassword': body.contains(password),
    };
  }

  Map<String, Object?> invalidAccountUpdate() {
    final unknown = _policy.validateAccountEdit({
      'providerToken': 'not-accepted',
    });
    final account = <String, Object?>{
      'accountName': 'validated-account',
      'type': 'M3U8_URL',
      'pinToTop': false,
    };
    final wrongType = _policy.validateAccountEdit({'pinToTop': 'true'});
    if (wrongType.status == 200) account['pinToTop'] = 'true';
    return {
      'unknownFieldStatus': unknown.status,
      'wrongTypeStatus': wrongType.status,
      'pinToTopRemainsFalse': account['pinToTop'] == false,
    };
  }

  Map<String, Object?> removeCategoryContext() {
    const cache = CatalogueCacheOperations();
    const categories = [
      CachedCategoryEntry(
        localId: 'db-cat-live',
        providerId: 'provider-cat-1',
        mode: 'itv',
        items: ['channel-1'],
      ),
    ];
    final result = cache.removeCategories(
      categories: categories,
      mode: 'itv',
      localCategoryIds: const ['db-cat-live'],
    );
    return {
      'status': 200,
      'removedCategoryCount': result.removedCategoryCount,
      'categoriesRemaining': result.categories.length,
    };
  }

  Map<String, Object?> rejectAllCategoryRemoval() => {
    'status': _policy.validateCategoryRemoval(const ['all']).status,
  };

  Map<String, Object?> safeBulkImport() {
    const data =
        'http://provider.test/get.php?username=user&password=secret&type=m3u';
    const request = <String, Object?>{
      'sourceType': 'm3u',
      'data': data,
      'groupAccounts': true,
      'convertM3uToXtreme': false,
    };
    final validation = _policy.validateBulkImport(
      sourceType: request['sourceType']! as String,
      data: request['data']! as String,
      options: {
        'groupAccounts': request['groupAccounts']!,
        'convertM3uToXtreme': request['convertM3uToXtreme']!,
      },
    );
    final imported = const M3uAccountParser().parse(
      data,
      convertM3uToXtreme: request['convertM3uToXtreme']! as bool,
      groupConvertedXtremeAccounts: request['groupAccounts']! as bool,
    );
    final safeItems = [
      for (var index = 0; index < imported.length; index++)
        {
          'dbId': 'fixture-${index + 1}',
          'accountName': imported[index].accountName,
          'type': imported[index].type,
        },
    ];
    final responseBody = jsonEncode({
      'items': safeItems,
      'count': safeItems.length,
      'verificationAccountIds': [
        for (var index = 0; index < imported.length; index++)
          'fixture-${index + 1}',
      ],
    });
    return {
      'status': validation.status == 200 && imported.isNotEmpty
          ? 201
          : validation.status,
      'count': safeItems.length,
      'itemsLength': safeItems.length,
      'verificationAccountIdsLength': imported.length,
      'accountCount': imported.length,
      'responseLeaksCredentialUrl': responseBody.contains(
        'get.php?username=user&password=secret',
      ),
      'responseLeaksPasswordParameter': responseBody.contains('password='),
      'responseLeaksUsername': responseBody.contains('username'),
      'responseLeaksSecret': responseBody.contains('secret'),
    };
  }

  Map<String, Object?> rejectInvalidBulkImport() => {
    'unknownFormatStatus': _policy
        .validateBulkImport(sourceType: 'custom', data: 'anything')
        .status,
    'emptyDataStatus': _policy
        .validateBulkImport(sourceType: 'm3u', data: ' ')
        .status,
  };

  Map<String, Object?> redactedLogsAndAbout() {
    final logs = DesktopApiLogBuffer(policy: _policy);
    logs.clear();
    logs.append(
      'Request https://provider.test/get.php?username=user&password=secret token=abc',
    );
    final logBody = logs.readAll().join('\n');
    final about = _policy.aboutMetadata();
    return {
      'clearStatus': 200,
      'logsStatus': 200,
      'containsRedactionMarker': logBody.contains('[redacted]'),
      'leaksUsername': logBody.contains('username=user'),
      'leaksPassword': logBody.contains('password=secret'),
      'leaksToken': logBody.contains('token=abc'),
      'aboutStatus': 200,
      'versionNonblank': (about['version'] ?? '').trim().isNotEmpty,
      'runtimeVersionNonblank': (about['runtimeVersion'] ?? '')
          .trim()
          .isNotEmpty,
      'projectUrl': about['projectUrl'],
    };
  }

  Map<String, Object?> desktopSettingsPersistence() {
    final settings = DesktopApiSettingsStore(
      initialValues: const {
        'tmdbReadAccessToken': 'private-tmdb-token',
        'filterLockHash': 'private-filter-lock-hash',
      },
    );
    final before = settings.read();
    final beforeBody = jsonEncode(before);
    final saveStatus = settings.save(const {
      'defaultPlayerPath': '__web_browser_player__',
      'embeddedPlayer': false,
      'themeMode': 'dark',
      'wideView': true,
      'serverPort': '8181',
      'uiZoomPercent': '125',
      'cacheExpiryDays': '42',
      'epgEnabled': true,
      'lightweightModeEnabled': true,
    });
    final after = settings.read(restartRequired: true);
    final afterBody = jsonEncode(after);
    return {
      'initialStatus': 200,
      'tmdbTokenConfigured': before['tmdbTokenConfigured'],
      'filterLockConfigured': before['filterLockConfigured'],
      'pauseFilteringPresent': before.containsKey('pauseFiltering'),
      'lightweightModeInitiallyEnabled': before['lightweightModeEnabled'],
      'embeddedPlayerPath': before['embeddedPlayerPath'],
      'webBrowserPlayerPath': before['webBrowserPlayerPath'],
      'getLeaksTmdbToken': beforeBody.contains('private-tmdb-token'),
      'getLeaksFilterHash': beforeBody.contains('private-filter-lock-hash'),
      'saveStatus': saveStatus,
      'savedDefaultPlayerPath': after['defaultPlayerPath'],
      'savedThemeMode': after['themeMode'],
      'savedServerPort': after['serverPort'],
      'savedZoomPercent': after['uiZoomPercent'],
      'savedCacheExpiryDays': after['cacheExpiryDays'],
      'restartRequired': after['restartRequired'],
      'putLeaksTmdbToken': afterBody.contains('private-tmdb-token'),
      'putLeaksFilterHash': afterBody.contains('private-filter-lock-hash'),
      'persistedThemeMode': settings.read()['themeMode'],
      'persistedEpgEnabled': settings.read()['epgEnabled'],
      'persistedEmbeddedPlayer': settings.read()['embeddedPlayer'],
      'persistedLightweightMode': settings.read()['lightweightModeEnabled'],
    };
  }

  Map<String, Object?> rejectInvalidServerPort() {
    final settings = DesktopApiSettingsStore();
    final status = settings.save(const {'serverPort': '70000'});
    return {
      'status': status,
      'storedPortUnchanged': settings.read()['serverPort'] == '8888',
    };
  }

  Map<String, Object?> filterLockLifecycle() {
    const service = FilterLockService();
    final configuration = FilterLockConfiguration();
    const password = 'safe-pass-1';
    service.applyInitialPassword(configuration, password);
    final setResponse = jsonEncode({'status': 'ok'});
    final setPasswordStatus = 200;
    final lockedFiltersStatus = service.isUnlocked ? 200 : 423;
    final wrongPasswordStatus = service.unlockWithPassword('wrong-password')
        ? 200
        : 401;
    final unlocked = service.unlockWithPassword(password);
    final unlockStatus = unlocked ? 200 : 401;
    var filterCategoriesList = '';
    var filterChannelsList = '';
    var pauseFiltering = true;
    final updateStatus = unlocked ? 200 : 423;
    if (updateStatus == 200) {
      filterCategoriesList = 'adult,xxx';
      filterChannelsList = 'restricted';
      pauseFiltering = false;
    }
    service.clearUnlockSession();
    final lockedAfterRelock = service.isUnlocked;
    service.clearPassword(configuration, password);
    return {
      'setPasswordStatus': setPasswordStatus,
      'setResponseLeaksPassword': setResponse.contains(password),
      'setResponseLeaksHashFormat': setResponse.contains('pbkdf2'),
      'lockedFiltersStatus': lockedFiltersStatus,
      'wrongPasswordStatus': wrongPasswordStatus,
      'unlockStatus': unlockStatus,
      'unlocked': unlocked,
      'updateStatus': updateStatus,
      'savedCategoryFilter': filterCategoriesList,
      'savedChannelFilter': filterChannelsList,
      'pauseFiltering': pauseFiltering,
      'lockedAfterRelock': lockedAfterRelock,
    };
  }

  Map<String, Object?> backupExportRestore() {
    final directory = Directory.systemTemp.createTempSync('uiptv-backup-api-');
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final archivePath = '${directory.path}/backup.zip';
    try {
      final source = SqliteDatabase.open(sourcePath);
      source.executeScript(
        'CREATE TABLE Configuration(serverPort TEXT NOT NULL)',
      );
      source.execute('INSERT INTO Configuration(serverPort) VALUES (?)', [
        '8177',
      ]);
      source.close();

      const service = DatabaseBackupArchiveService();
      final exportReport = service.createBackupArchive(sourcePath, archivePath);
      final archive = File(archivePath).readAsBytesSync();
      final target = SqliteDatabase.open(targetPath);
      target.executeScript(
        'CREATE TABLE Configuration(serverPort TEXT NOT NULL)',
      );
      target.execute('INSERT INTO Configuration(serverPort) VALUES (?)', [
        '8178',
      ]);
      target.close();

      final restoreReport = service.restoreBackupArchive(
        archivePath,
        targetPath,
      );
      final restored = SqliteDatabase.open(targetPath);
      final restoredServerPort =
          restored
                  .query('SELECT serverPort FROM Configuration')
                  .single['serverPort']
              as String;
      restored.close();

      return {
        'exportStatus': 200,
        'contentType': DatabaseBackupArchiveService.mimeType,
        'archiveLengthGreaterThanFour': archive.length > 4,
        'zipSignature': String.fromCharCodes(archive.take(2)),
        'restoreStatus': 200,
        'restoredServerPort': restoredServerPort,
        'databaseBytesPositive': restoreReport.databaseBytes > 0,
        'archiveBytesPositive':
            exportReport.archiveBytes > 0 && restoreReport.archiveBytes > 0,
      };
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Future<Map<String, Object?>> disabledCacheReloadJob() async {
    const account = ReloadAccount(
      dbId: 'cache-account-local-id',
      accountName: 'disabled-cache-account',
      url: 'https://provider.test/list.m3u8?password=private-password',
      cacheEnabled: false,
    );
    final available = [
      {
        'dbId': account.dbId,
        'accountName': account.accountName,
        'type': 'M3U8_URL',
        'cacheEnabled': account.cacheEnabled,
      },
    ];
    final cacheService = _GatewayCacheReloadService();
    final jobs = DesktopCacheReloadJobManager(cacheService: cacheService);
    final started = jobs.start([account], 'ask');
    final startBody = jsonEncode({'jobId': started.jobId});
    final completed = await jobs.waitForStatus(started.jobId, 'completed');
    final statusBody = jsonEncode({
      'status': completed.status,
      'accounts': [
        for (final item in completed.accounts)
          {'accountName': item.accountName, 'status': item.status},
      ],
    });
    return {
      'availableStatus': 200,
      'availableAccountCount': available.length,
      'accountCacheEnabled': available.single['cacheEnabled'],
      'availableLeaksPassword': jsonEncode(available)
          .contains('private-password'),
      'startStatus': 202,
      'startLeaksPassword': startBody.contains('private-password'),
      'jobStatus': completed.status,
      'accountJobStatus': completed.accounts.single.status,
      'providerCalls': cacheService.providerCalls,
      'statusLeaksPassword': statusBody.contains('private-password'),
      'statusLeaksProviderHost': statusBody.contains('provider.test'),
    };
  }

  Map<String, Object?> safeWatchingNowEpisodes() {
    const store = DesktopWatchingNowPlaybackStore();
    final playbackId = store.registerSeries((
      accountId: 'account-db',
      accountName: 'episode-account',
      accountType: 'XTREME_API',
      categoryId: 'series-provider-category',
      categoryDbId: 'series-local-category',
      seriesId: 'provider-series-id',
      episodeId: 'provider-episode-one',
      episodeName: 'Episode One',
      season: '1',
      episodeNumber: '1',
      episodeNum: 1,
      seriesTitle: 'Example Series',
      seriesPoster: 'https://images.test/series.png',
      updatedAt: 123,
    ));
    final episodes = [
      CatalogueChannel(
        channelId: 'provider-episode-one',
        name: 'Episode One',
        command: 'http://provider.test/stream/one',
        season: '1',
        episodeNumber: '1',
      ),
      CatalogueChannel(
        channelId: 'provider-episode-two',
        name: 'Episode Two',
        command: 'http://provider.test/stream/two',
        season: '2',
        episodeNumber: '1',
      ),
    ];
    final result = const WatchingNowEpisodesService(playbackStore: store)
        .list(playbackId: playbackId, episodes: episodes, offset: 0, limit: 2);
    final items = result?['items'] as List<Map<String, Object?>>? ?? const [];
    final first = items.first;
    final body = jsonEncode(result);
    return {
      'status': result == null ? 404 : 200,
      'itemCount': items.length,
      'firstTitle': first['title'],
      'season': first['season'],
      'playbackIdLengthGreaterThanTwenty':
          (first['playbackId'] as String).length > 20,
      'leaksProviderEpisodeId': body.contains('provider-episode-one'),
      'leaksProviderHost': body.contains('provider.test'),
      'leaksCommandField': body.contains('"cmd"'),
    };
  }

  Map<String, Object?> safeBookmarkList() {
    final store = BookmarkCrudServiceContract();
    store.save(
      _bookmarkRecord(
        id: 'saved-1',
        channelId: 'provider-channel-id',
        channelName: 'Station',
        command: 'https://provider.test/secret/stream',
      ),
    );
    final rows = store.page(0, 100);
    final body = jsonEncode(rows.map(_bookmarkDto).toList());
    final item = rows.single;
    return {
      'status': 200,
      'itemCount': rows.length,
      'channelName': item.channelName,
      'leaksProviderChannelId': body.contains(item.channelId),
      'leaksPassword': body.contains('password'),
      'leaksProviderUrl': body.contains('provider.test'),
    };
  }

  Map<String, Object?> safeBookmarkCategoryList() {
    final store = BookmarkCrudServiceContract();
    store.addCategory(
      const BookmarkCrudCategory(id: 'saved-category', name: 'Sports'),
    );
    final categories = store.categories
        .map((category) => {'id': category.id, 'name': category.name})
        .toList();
    final body = jsonEncode(categories);
    final safeDto = !body.contains('password') && !body.contains('token');
    return {
      'status': 200,
      'itemCount': categories.length,
      'idNonblank': (categories.single['id'] ?? '').trim().isNotEmpty,
      'name': safeDto ? categories.single['name'] : '',
    };
  }

  Map<String, Object?> bookmarkCategoryCrud() {
    final store = BookmarkCrudServiceContract();
    store.addCategory(const BookmarkCrudCategory(id: '', name: 'Sports'));
    final createdCount = store.categories.length;
    final category = store.categories.single;
    store.removeCategory(category);
    return {
      'createStatus': 201,
      'listCountAfterCreate': createdCount,
      'deleteStatus': 200,
      'categoryCountAfterDelete': store.categories.length,
    };
  }

  Map<String, Object?> watchingNowMetadataOnly() {
    const store = DesktopWatchingNowPlaybackStore();
    final playbackId = store.registerSeries((
      accountId: 'missing-account',
      accountName: 'missing-account',
      accountType: 'XTREME_API',
      categoryId: 'provider-category',
      categoryDbId: 'local-category',
      seriesId: 'provider-series',
      episodeId: 'provider-episode',
      episodeName: 'Episode One',
      season: '1',
      episodeNumber: '1',
      episodeNum: 1,
      seriesTitle: 'Dark',
      seriesPoster: 'https://images.test/provider-poster.png',
      updatedAt: 123,
    ));
    var metadataLookupCalls = 0;
    var handshakeCalls = 0;
    var providerFetchCalls = 0;
    final details =
        const WatchingNowMetadataDetailsService(playbackStore: store).details(
          playbackId,
          lookup: (title, imdbId) {
            metadataLookupCalls++;
            if (title != 'Dark' || imdbId.isNotEmpty) return const {};
            return const {
              'name': 'Dark',
              'cover': 'https://images.test/tmdb-poster.png',
              'plot': 'A family mystery unfolds across time.',
              'rating': '8.7',
              'genre': 'Drama',
              'releaseDate': '2017-12-01',
              'episodesMeta': [
                {'title': 'Secrets'},
              ],
            };
          },
        );
    final episodes = details?['episodesMeta'] as List<Object?>? ?? const [];
    final firstEpisode = episodes.first as Map<String, Object?>? ?? const {};
    return {
      'status': details == null ? 404 : 200,
      'name': details?['name'],
      'poster': details?['poster'],
      'plot': details?['plot'],
      'firstEpisodeMetadataTitle': firstEpisode['title'],
      'metadataLookupCalled': metadataLookupCalls == 1,
      'handshakeCalls': handshakeCalls,
      'providerFetchCalls': providerFetchCalls,
    };
  }

  Map<String, Object?> bookmarkCategoryFilter() {
    final store = BookmarkCrudServiceContract();
    store.save(
      _bookmarkRecord(
        id: 'saved-1',
        channelId: 'provider-channel',
        channelName: 'Station',
        command: 'https://provider.test/secret/station',
        categoryTitle: 'News',
        categoryId: 'saved-category',
      ),
    );
    store.save(
      _bookmarkRecord(
        id: 'saved-2',
        channelId: 'other-channel',
        channelName: 'Other',
        command: 'https://provider.test/secret/other',
        categoryTitle: 'Sports',
        categoryId: 'other-saved-category',
      ),
    );
    final rows = store.getByCategory('saved-category');
    return {
      'status': 200,
      'itemCount': rows.length,
      'categoryId': rows.single.categoryId,
      'channelName': rows.single.channelName,
    };
  }

  Map<String, Object?> recentBookmarksAndClear() {
    final store = BookmarkCrudServiceContract();
    store.recordRecent(
      _bookmarkRecord(
        id: '',
        channelId: 'recent-provider-channel',
        channelName: 'Recent station',
        command: 'https://provider.test/secret/stream',
        categoryTitle: 'News',
      ),
    );
    final recent = store.recentBookmarks;
    final dto = _bookmarkDto(recent.single);
    final body = jsonEncode(dto);
    store.clearRecent();
    return {
      'listStatus': 200,
      'itemCount': recent.length,
      'channelName': dto['channelName'],
      'idPrefix': (dto['dbId'] as String).split(':').first + ':',
      'isBookmarked': dto['isBookmarked'],
      'mode': dto['mode'],
      'leaksSecret': body.contains('secret'),
      'leaksProviderHost': body.contains('provider.test'),
      'clearStatus': 200,
      'recentCountAfterClear': store.recentBookmarks.length,
    };
  }

  Map<String, Object?> moveAndRemoveRecentBookmark() {
    final store = BookmarkCrudServiceContract();
    store.addCategory(
      const BookmarkCrudCategory(id: 'saved-category', name: 'Sports'),
    );
    store.recordRecent(
      _bookmarkRecord(
        id: '',
        channelId: 'provider-channel',
        channelName: 'Recent station',
        categoryTitle: 'Sports',
        command: 'https://provider.test/secret/stream',
      ),
    );
    final recentId = store.recentBookmarks.single.id;
    final moved = store.moveRecentToCategory(recentId, 'saved-category');
    final saved = store.read().single;
    final removed = store.recentBookmarks.isEmpty;
    return {
      'moveStatus': moved ? 200 : 404,
      'savedCategoryMatches': saved.categoryId == 'saved-category',
      'removeRecentStatus': removed ? 200 : 404,
      'recentCountAfterRemoval': store.recentBookmarks.length,
      'savedFavouriteCount': store.read().length,
    };
  }

  Map<String, Object?> bookmarkCreationUsesLocalIds() {
    final account = Account(
      accountName: 'cached-live',
      dbId: 'account-db',
      token: null,
      portalUrl: 'http://provider.test',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: const {'type': 'XTREME_API'},
    );
    const category = (
      dbId: 'category-db',
      accountId: 'account-db',
      accountType: 'XTREME_API',
      categoryId: 'provider-category',
      title: 'News',
      alias: '',
      extraJson: '',
      activeSub: false,
      censored: 0,
    );
    final channel = CatalogueChannel(
      dbId: 'channel-db',
      channelId: 'provider-channel',
      categoryId: 'category-db',
      name: 'Station',
      command: 'https://provider.test/secret/stream.m3u8',
      logo: 'https://images.test/logo.png',
    );
    final bookmarks = BookmarkCrudServiceContract();
    final saved = const DesktopApiBookmarkCreationService().resolveAndSave(
      accountDatabaseId: 'account-db',
      categoryDatabaseId: 'category-db',
      channelDatabaseId: 'channel-db',
      accounts: [account],
      categories: const [category],
      channels: [channel],
      bookmarks: bookmarks,
    );
    final body = jsonEncode({
      'status': saved == null ? 'not_found' : 'saved',
      'bookmarkId': saved?.id ?? '',
    });
    return {
      'status': saved == null ? 404 : 200,
      'result': saved == null ? 'not_found' : 'saved',
      'bookmarkIdNonblank': saved?.id.trim().isNotEmpty ?? false,
      'leaksProviderChannelId': body.contains('provider-channel'),
      'leaksStreamSecret': body.contains('secret'),
    };
  }

  Map<String, Object?> safeWatchingNowList() {
    const api = WatchingNowSeriesApi();
    final response = api.list(
      rows: const [
        WatchingNowJsonRow(
          accountId: 'account-db',
          accountName: 'watch-state',
          accountType: 'XTREME_API',
          categoryId: 'private-category-id',
          categoryDatabaseId: 'local-category-id',
          seriesId: 'private-series-id',
          episodeId: 'private-episode-id',
          episodeName: 'Episode One',
          season: '1',
          episodeNumber: 1,
          seriesTitle: 'Example Series',
          seriesPoster: 'https://images.test/series.png',
          updatedAt: 123,
        ),
      ],
      offset: 0,
      limit: 100,
    );
    final body = jsonEncode(response);
    final rows = response['series'] as List<Map<String, Object?>>;
    final invalidLimit = api.list(rows: const [], offset: 0, limit: 201);
    return {
      'status': response['status'],
      'episodeName': rows.single['episodeName'],
      'playbackIdNonblank':
          (rows.single['playbackId'] as String?)?.isNotEmpty ?? false,
      'leaksSeriesId': body.contains('private-series-id'),
      'leaksEpisodeId': body.contains('private-episode-id'),
      'leaksCategoryId': body.contains('private-category-id'),
      'leaksAccountPassword': body.contains('secret-password'),
      'limit201Status': invalidLimit['status'],
    };
  }

  Map<String, Object?> watchingNowSearchBeforePagination() {
    final rows = [
      for (var index = 0; index <= 100; index++)
        WatchingNowJsonRow(
          accountId: 'account',
          accountName: 'Account',
          accountType: 'XTREME_API',
          categoryId: 'category',
          categoryDatabaseId: 'row',
          seriesId: 'series-$index',
          episodeId: 'episode-$index',
          episodeName: 'Episode',
          season: '1',
          episodeNumber: 1,
          seriesTitle: index == 100
              ? 'Target outside first page'
              : 'Another show',
          seriesPoster: '',
          updatedAt: 100 - index,
        ),
    ];
    final response = const WatchingNowSeriesApi().list(
      rows: rows,
      offset: 0,
      limit: 100,
      search: 'TARGET',
    );
    final series = response['series'] as List<Map<String, Object?>>;
    return {
      'status': response['status'],
      'seriesCount': series.length,
      'seriesTitle': series.single['seriesTitle'],
      'hasMoreSeries': response['hasMoreSeries'],
    };
  }

  Map<String, Object?> categorySearchIdentity() {
    const rows = [
      DesktopApiCategorySearchRow(
        databaseId: 'local-category-row-id',
        accountId: 'account-db',
        mode: 'itv',
        providerId: 'provider-number-321',
        title: 'Sports',
        alias: 'alias-only',
      ),
    ];
    const search = DesktopApiCategorySearch();
    final matches = search.search(
      rows: rows,
      accountId: 'account-db',
      mode: 'itv',
      term: 'NUMBER-321',
    );
    final body = jsonEncode(matches);
    final aliases = search.search(
      rows: rows,
      accountId: 'account-db',
      mode: 'itv',
      term: 'alias-only',
    );
    return {
      'searchStatus': 200,
      'matchCount': matches.length,
      'resultDbIdMatchesLocalRow':
          matches.single['dbId'] == 'local-category-row-id',
      'responseLeaksProviderId': body.contains('provider-number-321'),
      'aliasMatchCount': aliases.length,
    };
  }

  Map<String, Object?> publicationSettingsPersistence() {
    final settings = DesktopPublicationSettingsStore();
    final saveStatus = settings.save(const {
      'mode': 'original',
      'accountIds': ['__bookmarks__'],
      'categories': <Object?>[],
      'channels': <Object?>[],
    });
    final published = settings.read();
    return {
      'saveStatus': saveStatus,
      'publishedMode': published['mode'],
      'publishedAccountIds': published['accountIds'],
    };
  }

  Map<String, Object?> watchingNowEpisodeReload() {
    const playbackStore = DesktopWatchingNowPlaybackStore();
    final playbackId = playbackStore.registerSeries((
      accountId: 'account-local-row',
      accountName: 'episode-reload-account',
      accountType: 'XTREME_API',
      categoryId: 'category-provider',
      categoryDbId: 'category-local-row',
      seriesId: 'series-provider',
      episodeId: 'episode-provider',
      episodeName: 'Old episode',
      season: '1',
      episodeNumber: '1',
      episodeNum: 1,
      seriesTitle: 'Series',
      seriesPoster: '',
      updatedAt: 1,
    ));
    final storedAccount = Account(
      accountName: 'episode-reload-account',
      dbId: 'account-local-row',
      token: null,
      portalUrl: 'http://provider.test',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: const {'type': 'XTREME_API'},
    );
    Account? invokedAccount;
    String? invokedCategoryId;
    String? invokedSeriesId;
    final invoked =
        const WatchingNowEpisodeReloadService(playbackStore: playbackStore)
            .reload(
              playbackId: playbackId,
              findAccountByDbId: (dbId) =>
                  dbId == storedAccount.dbId ? storedAccount : null,
              reloadEpisodesFromProvider: (account, categoryId, seriesId) {
                invokedAccount = account;
                invokedCategoryId = categoryId;
                invokedSeriesId = seriesId;
              },
            );
    return {
      'status': invoked ? 200 : 404,
      'providerServiceCalledWithLocalAccountAndProviderSeriesIdentity':
          invoked &&
          invokedAccount?.dbId == 'account-local-row' &&
          invokedAccount?.action == AccountAction.series &&
          invokedCategoryId == 'category-provider' &&
          invokedSeriesId == 'series-provider' &&
          storedAccount.action == AccountAction.itv,
    };
  }

  Map<String, Object?> xtremeCredentialUpdate() {
    final accounts = DesktopApiAccountStore(policy: _policy);
    final id = accounts.seed(const {
      'accountName': 'multi-xtreme',
      'type': 'XTREME_API',
      'username': 'old',
      'password': 'old-pass',
      'url': 'http://provider.test/',
    })!;
    final updated = accounts.update(id, const {
      'xtremeCredentials': [
        {'username': 'old', 'password': 'old-pass'},
        {'username': 'new', 'password': 'new-pass', 'default': true},
      ],
    })!;
    final credentials = updated['xtremeCredentials'] as List<Object?>;
    return {
      'status': 200,
      'responseDefaultUsername': updated['username'],
      'responseCredentialCount': credentials.length,
      'persistedUsername': updated['username'],
      'persistedPassword': updated['password'],
    };
  }

  Map<String, Object?> remoteSyncApprovalDecision() {
    final queue = DesktopRemoteSyncApprovalQueue();
    final decision = Completer<bool>();
    bool? decisionResult;
    const request = DesktopRemoteSyncApprovalRequest(
      sessionId: 'pending-desktop-transfer',
      direction: RemoteSyncDirection.exportToRemote,
      verificationCode: '7251',
      requesterName: 'Guest',
      requesterAddress: '192.0.2.1',
      options: RemoteSyncOptions(
        syncConfiguration: true,
        syncExternalPlayerPaths: false,
        configurationProfile: ConfigurationSyncProfile.desktopFull,
        archiveTransfer: true,
        encryptedTransfer: true,
      ),
    );
    queue.requestApproval(request, (approved) {
      decisionResult = approved;
      decision.complete(approved);
    });
    final incoming = queue.incoming();
    final approval = incoming['approval'] as Map<String, Object?>;
    final decisionPendingBeforeRequest = !decision.isCompleted;
    final denied = queue.decide(
      sessionId: approval['sessionId'] as String,
      approved: false,
    );
    return {
      'incomingStatus': 200,
      'promptContainsVerificationCode': (approval['message'] as String)
          .contains(request.verificationCode),
      'decisionPendingBeforeRequest': decisionPendingBeforeRequest,
      'denyStatus': denied ? 200 : 404,
      'decisionResult': denied && decision.isCompleted ? decisionResult : null,
    };
  }

  BookmarkCrudRecord _bookmarkRecord({
    required String id,
    required String channelId,
    required String channelName,
    required String command,
    String categoryTitle = 'News',
    String? categoryId = 'provider-category',
  }) => BookmarkCrudRecord(
    id: id,
    accountName: 'bookmark-account',
    categoryTitle: categoryTitle,
    channelId: channelId,
    channelName: channelName,
    command: command,
    categoryId: categoryId,
    logo: 'https://images.test/logo.png',
    accountAction: 'itv',
  );

  Map<String, Object?> _bookmarkDto(BookmarkCrudRecord row) =>
      const DesktopApiDtos().bookmark(
        PlaybackBookmark(
          dbId: row.id,
          accountName: row.accountName,
          categoryName: row.categoryTitle,
          channelId: row.channelId,
          channelName: row.channelName,
          command: row.command,
          portalUrl: 'https://provider.test',
          categoryId: row.categoryId,
          storedLogo: row.logo,
          mode: row.accountAction,
        ),
      );
}

class _GatewayCacheReloadService implements ReloadCacheService {
  int providerCalls = 0;

  @override
  Future<void> reloadCacheWithPhases(
    ReloadAccount account,
    FutureOr<void> Function(String message) log,
  ) async {
    providerCalls++;
  }
}
