import 'dart:convert';
import 'dart:io';

import 'account_category_cache.dart';
import 'account_media_context.dart';
import 'account_scoped_category_lookup.dart';
import 'account_scoped_channel_lookup.dart';
import 'bookmark_crud_contract.dart';
import 'bookmark_resolver.dart';
import 'cache_clear_contract.dart';
import 'catalog_application_helpers.dart';
import 'catalogue_models.dart';
import 'channel_batch_pager.dart';
import 'configuration_settings.dart';
import 'desktop_api_account_store.dart';
import '../player/desktop_player_launcher.dart';
import 'm3u_account_parser.dart';
import 'm3u_cache_reload_engine.dart';
import 'm3u_playlist_parser.dart';
import 'player_json_http.dart';
import 'series_watch_state_service_contract.dart';
import 'sqlite_database.dart';
import 'sqlite_database_sync_service.dart';
import 'stalker_account_parser.dart';
import 'stalker_cache_reload_engine.dart';
import 'stalker_catalogue_reader.dart';
import 'stalker_category_paging.dart';
import 'stalker_playback_resolution.dart';
import 'xtreme_account_parser.dart';
import 'xtreme_cache_reload_control_flow.dart';
import 'xtreme_cache_reload_engine.dart';
import 'xtreme_catalogue.dart';
import 'xtreme_credentials.dart';

/// Composes the backend-only operations from the Java account/cache/playback
/// integration test using the Dart parsers, reload engines, services, and DB.
class EndToEndCoreBackendFlow {
  const EndToEndCoreBackendFlow();

  Future<Map<String, Object?>> run() async {
    const stalkerPortal = 'http://127.0.0.1:18080/portal.php';
    const xtremeBase = 'http://127.0.0.1:18080/xtreme/';

    final settings = ConfigurationSettings();
    final values = settings.read()
      ..['serverPort'] = '10001'
      ..['themeMode'] = 'dark'
      ..['enableThumbnails'] = true
      ..['embeddedPlayerEnabled'] = true
      ..['wideView'] = true
      ..['cacheExpiryDays'] = '14'
      ..['languageLocale'] = 'ar-SA'
      ..['tmdbReadAccessToken'] = 'tmdb-token-e2e'
      ..['uiZoomPercent'] = '133'
      ..['autoRunServerOnStartup'] = true;
    settings.save(values);
    final persisted = settings.read();
    final configuration = {
      'serverPort': persisted['serverPort'],
      'themeMode': persisted['themeMode'],
      'thumbnailsEnabled': persisted['enableThumbnails'],
      'embeddedPlayerEnabled': persisted['embeddedPlayerEnabled'],
      'wideViewEnabled': persisted['wideView'],
      'cacheExpiryDays': settings.getCacheExpiryDays(),
      'cacheExpiryDaysPersisted': persisted['cacheExpiryDays'],
      'languageLocale': persisted['languageLocale'],
      'tmdbToken': persisted['tmdbReadAccessToken'],
      'zoomPercent': persisted['uiZoomPercent'],
      'autoRunServer': persisted['autoRunServerOnStartup'],
      'cacheExpiryMs': settings.getCacheExpiryMilliseconds(),
      'zoomPercentNumber': int.tryParse('${persisted['uiZoomPercent']}'),
    };

    final accounts = <Account>[
      _account('stalker-seed-1', 'STALKER_PORTAL', stalkerPortal, {
        'macAddress': '00:11:22:33:44:51',
      }),
      _account('xtreme-seed-1', 'XTREME_API', xtremeBase, {
        'username': 'xtuser1',
        'password': 'xtpass1',
      }),
      _account('m3u-seed-1', 'M3U8_LOCAL', '', {
        'm3u8Path': '/tmp/m3u-drm-local.m3u',
      }),
    ];
    final seedCounts = _accountTypeCounts(accounts);
    const StalkerAccountParser().parseAndSave(
      '''
$stalkerPortal
mac: 00:11:22:33:44:52
serial: AABBCCDDEE12
device id 1: AABBCCDDEEFF001122334455667788AA
device id 2: AABBCCDDEEFF001122334455667788AA
signature: AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899

$stalkerPortal
mac: 00:11:22:33:44:53
serial: AABBCCDDEE13
device id 1: AABBCCDDEEFF001122334455667788AB
device id 2: AABBCCDDEEFF001122334455667788AB
signature: AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899
''',
      groupAccounts: false,
      findAccount: (name) => _findAccount(accounts, name),
      saveAccount: (account) => _saveAccount(accounts, account),
    );
    final xtremeImported =
        const XtremeAccountParser(
          findAccount: _findNoXtremeAccount,
          saveAccount: _ignoreXtremeAccount,
        ).parseAndSave(
          '''
$xtremeBase/a
User : xtuser2
Pass : xtpass2

$xtremeBase/b
User : xtuser3
Pass : xtpass3
''',
          groupAccounts: false,
          replaceExisting: false,
        );
    accounts.addAll(xtremeImported);
    final m3uImported = const M3uAccountParser().parse('''
http://127.0.0.1:18080/m3u/account-2.m3u
http://127.0.0.1:18080/m3u/account-3.m3u
''', convertM3uToXtreme: false);
    accounts.addAll([
      for (var index = 0; index < m3uImported.length; index++)
        _account(
          'm3u-import-${index + 2}',
          m3uImported[index].type,
          m3uImported[index].url,
          {'m3u8Path': m3uImported[index].m3u8Path},
        ),
    ]);
    // The Java import flow persists each imported account before using its
    // local database ID for cache and clear operations.
    for (var index = 0; index < accounts.length; index++) {
      accounts[index].dbId ??= 'imported-account-${index + 1}';
    }
    final importedCounts = _accountTypeCounts(accounts);

    final stalkerAccounts = _ofType(accounts, 'STALKER_PORTAL');
    final xtremeAccounts = _ofType(accounts, 'XTREME_API');
    final m3uAccounts = _ofType(accounts, 'M3U8_LOCAL', 'M3U8_URL');
    for (final account in accounts) {
      account.providerSettings['timezone'] = 'America/New_York';
      account.providerSettings['httpMethod'] = 'GET';
      if (account.providerSettings['type'] == 'STALKER_PORTAL') {
        account.portalUrl = stalkerPortal;
        account.providerSettings['serverPortalUrl'] = stalkerPortal;
      }
      if (account.providerSettings['type'] == 'XTREME_API') {
        account.portalUrl = xtremeBase;
        account.providerSettings['url'] = xtremeBase;
        account.providerSettings['m3u8Path'] = xtremeBase;
      }
    }
    final firstXtreme = xtremeAccounts.first;
    final credentials = const XtremeCredentials();
    final oldCredentials = credentials.parse(
      jsonEncode([
        {
          'username': firstXtreme.providerSettings['username'],
          'password': firstXtreme.providerSettings['password'],
          'default': true,
        },
      ]),
    );
    firstXtreme.providerSettings['xtremeCredentialsJson'] = credentials.toJson(
      oldCredentials,
    );
    final alt = (
      username: 'xt-alt-user',
      password: 'xt-alt-pass',
      isDefault: false,
    );
    firstXtreme.providerSettings['xtremeCredentialsJson'] = credentials.toJson(
      credentials.normalize([
        ...oldCredentials,
        alt,
      ], defaultUsername: alt.username),
    );
    firstXtreme.providerSettings['username'] = alt.username;
    firstXtreme.providerSettings['password'] = alt.password;
    final reloadedDefault = credentials.resolveDefault(
      credentials.parse(
        firstXtreme.providerSettings['xtremeCredentialsJson'] as String,
      ),
    );
    final updatedAccountFields = {
      'stalkerTimezone': stalkerAccounts.first.providerSettings['timezone'],
      'xtremeUrlMatchesProviderBase': firstXtreme.providerSettings['m3u8Path']
          .toString()
          .startsWith(xtremeBase),
      'm3uPathPresent':
          (m3uAccounts.first.providerSettings['m3u8Path']?.toString() ?? '')
              .isNotEmpty,
      'xtremeAlternateCredentialIsDefault':
          reloadedDefault?.username == 'xt-alt-user' &&
          reloadedDefault?.password == 'xt-alt-pass',
    };

    final stalkerSnapshots = <StalkerCacheReloadSnapshot>[];
    for (final account in stalkerAccounts) {
      final fallbackAccount =
          account.providerSettings['macAddress'] == '00:11:22:33:44:53';
      final existing = StalkerCacheSnapshot(
        categoryTitles: fallbackAccount ? const ['News', 'Sports'] : const [],
        channels: fallbackAccount
            ? const [
                StalkerChannel(
                  id: '100',
                  name: 'Cached News',
                  categoryId: '10',
                ),
                StalkerChannel(
                  id: '200',
                  name: 'Cached Sports',
                  categoryId: '20',
                ),
              ]
            : const [],
      );
      final snapshot = await const StalkerCacheReloadEngine().reload(
        fetchGenres: () async => const [
          {'id': '10', 'title': 'News'},
          {'id': '20', 'title': 'Sports'},
        ],
        fetchBulk: (_) => StalkerBulkHttpResult(
          statusCode: 200,
          body: fallbackAccount
              ? '{"js":{"data":[]}}'
              : jsonEncode({
                  'js': {
                    'data': [
                      {'id': '100', 'name': 'News One', 'tv_genre_id': '10'},
                      {'id': '200', 'name': 'Sports One', 'tv_genre_id': '20'},
                    ],
                    'total_items': 2,
                  },
                }),
        ),
        fetchCategoryPage: ({required categoryId, required page}) async =>
            const {'total_items': 0, 'max_page_items': 50, 'data': <Object?>[]},
        fetchOtherModeCategories: (action) => [
          {'id': '$action-1', 'title': '$action 1'},
          {'id': '$action-2', 'title': '$action 2'},
        ],
        existing: existing,
      );
      stalkerSnapshots.add(snapshot);
    }
    final stalkerFallback = stalkerSnapshots.last;
    final stalkerReader = const StalkerCatalogueReader();
    final vodRows = stalkerReader.read(
      '{"js":{"data":[{"id":"v1","name":"Movie 1","tv_genre_id":"v1"},{"id":"v2","name":"Movie 2","tv_genre_id":"v2"}]}}',
    );
    final seriesRows = stalkerReader.read(
      '{"js":{"data":[{"id":"s1","name":"Series Episode 1","tv_genre_id":"s1"},{"id":"s2","name":"Series Episode 5","tv_genre_id":"s2"}]}}',
    );
    final stalkerSeriesEpisodes = const CatalogApplicationHelpers()
        .episodesToChannels([
          {'id': 'ep-1', 'title': 'Season 1 - Episode 1'},
          {'id': 'ep-5', 'title': 'Season 1 - Episode 5'},
        ]);

    final xtremeSnapshots = <XtremeReloadSnapshot>[];
    for (final _ in xtremeAccounts) {
      final snapshot = const XtremeCacheReloadEngine().reload(
        account: XtremeReloadAccount(action: XtremeReloadAction.itv),
        credentials: const [
          XtremeReloadCredential(username: 'user', password: 'pass'),
        ],
        fetchCategories: (account, _) => [
          for (var index = 1; index <= 2; index++)
            XtremeReloadCategoryData(
              id: '${account.action.name}-$index',
              title: '${account.action.name} $index',
            ),
        ],
        fetchGlobalChannels: (_, _) => const [
          XtremeReloadChannelData(
            id: 'xt-live-1',
            categoryId: 'itv-1',
            name: 'Xtreme Live 1',
            command: 'http://provider.test/xtreme/live/1',
          ),
          XtremeReloadChannelData(
            id: 'xt-live-2',
            categoryId: 'itv-2',
            name: 'Xtreme Live 2',
            command: 'http://provider.test/xtreme/live/2',
          ),
        ],
        fetchCategoryChannels: (_, _, _) => const [],
        save: xtremeSnapshots.add,
      );
      xtremeSnapshots.add(snapshot);
    }
    final xtremeSnapshot = xtremeSnapshots.first;
    final xtremeEpisodeAccount = firstXtreme..action = AccountAction.series;
    final xtremeEpisodeTitles = const XtremeCatalogue().episodeTitles(
      jsonEncode({
        'episodes': {
          '1': [
            for (var index = 1; index <= 5; index++)
              {'title': 'Episode $index'},
          ],
        },
      }),
      xtremeEpisodeAccount,
    );
    xtremeEpisodeAccount.action = AccountAction.itv;

    const m3uContent = '''
#EXTM3U
#EXTINF:-1 tvg-id="live-1" tvg-logo="live1.png" group-title="Live",Live One
http://example.com/live/one.ts
#EXTINF:-1 tvg-id="live-2" tvg-logo="live2.png" group-title="Live",Live Two
http://example.com/live/two.ts
#EXTINF:-1 tvg-id="drm-1" tvg-logo="drm.png" group-title="Live",DRM Live
#KODIPROP:inputstreamaddon=inputstream.adaptive
#KODIPROP:inputstream.adaptive.manifest_type=mpd
#KODIPROP:inputstream.adaptive.license_type=com.clearkey.alpha
#KODIPROP:inputstream.adaptive.license_key=00112233445566778899aabbccddeeff:11223344556677889900aabbccddeeff
http://example.com/drm/live.mpd
''';
    const playlistParser = M3uPlaylistParser();
    final parsedM3u = playlistParser.parseContent(m3uContent);
    final m3uLive = const M3uCacheReloadEngine().reload(
      categoryTitles: const ['All', 'Live'],
      loadChannelsByCategory: (categories) => {
        for (final category in categories)
          category: [
            for (final entry in parsedM3u)
              M3uCacheReloadChannel(
                id: entry.id ?? entry.title ?? '',
                name: entry.title ?? '',
              ),
          ],
      },
    );
    const uncatContent = '''
#EXTM3U
#EXTINF:-1,Uncat One
http://example.com/uncat/1.ts
#EXTINF:-1,Uncat Two
http://example.com/uncat/2.ts
#EXTINF:-1,Uncat Three
http://example.com/uncat/3.ts
''';
    final uncatParsed = playlistParser.parseContent(uncatContent);
    final uncatCategories = playlistParser
        .parseCategoryContent(uncatContent)
        .map((entry) => entry.groupTitle)
        .toList();
    final uncatCache = const M3uCacheReloadEngine().reload(
      categoryTitles: uncatCategories,
      loadChannelsByCategory: (_) => {
        'All': [
          for (final entry in uncatParsed)
            M3uCacheReloadChannel(
              id: entry.id ?? entry.title ?? '',
              name: entry.title ?? '',
            ),
        ],
      },
    );

    final categoryCache = AccountCategoryCache();
    final now = DateTime.utc(2026, 11, 30);
    var categoryFetches = 0;
    final fetchedCategories = categoryCache.getFreshOrFetch(
      accountId: 'cache-account',
      action: 'vod',
      now: now,
      ttl: const Duration(days: 14),
      fetch: () {
        categoryFetches++;
        return const [
          AccountCategoryRow(
            accountId: 'cache-account',
            action: 'vod',
            databaseId: 'cat-db-1',
            providerId: 'cat-1',
            title: 'Movies',
          ),
        ];
      },
    );
    final cachedCategories = categoryCache.getFreshOrFetch(
      accountId: 'cache-account',
      action: 'vod',
      now: now.add(const Duration(minutes: 1)),
      ttl: const Duration(days: 14),
      fetch: () {
        categoryFetches++;
        return const [];
      },
    );
    final scopedChannelLookup = const AccountScopedChannelLookup();
    final cachedChannelRows = [
      AccountChannelRow(
        accountId: 'cache-account',
        channel: CatalogueChannel(channelId: 'vod-1', name: 'Movie One'),
      ),
      AccountChannelRow(
        accountId: 'other-account',
        channel: CatalogueChannel(channelId: 'vod-1', name: 'Wrong Account'),
      ),
    ];
    final cacheHitPathsCovered =
        categoryFetches == 1 &&
        fetchedCategories.length == cachedCategories.length &&
        scopedChannelLookup
                .findAllForAccount(
                  rows: cachedChannelRows,
                  accountId: 'cache-account',
                )
                .single
                .name ==
            'Movie One';

    var pageFetches = 0;
    final stalkerPaged = await const StalkerCategoryPageLoader().reload(
      fetchGenres: () async => const [
        {'id': '10', 'title': 'News'},
      ],
      fetchPage: ({required categoryId, required page}) async {
        pageFetches++;
        if (page == 0) {
          return const {
            'total_items': 2,
            'max_page_items': 1,
            'data': <Object?>[],
          };
        }
        return const {
          'total_items': 2,
          'max_page_items': 1,
          'data': [
            {'id': 'page-1', 'name': 'Fallback One', 'tv_genre_id': '10'},
          ],
        };
      },
      existing: const StalkerCacheSnapshot(categoryTitles: [], channels: []),
    );
    var cancellationRequested = false;
    var cancellationCallbacks = 0;
    final cancellationRows = const ChannelBatchPager<String>().read(
      pageSize: 1,
      totalItems: 3,
      fetchPage: (offset, _) => ['page-$offset'],
      onBatch: (_) {
        cancellationCallbacks++;
        cancellationRequested = true;
      },
      onProgress: (_) {},
      isCancelled: () => cancellationRequested,
    );

    final drmChannel = parsedM3u.firstWhere(
      (entry) => entry.title == 'DRM Live',
    );
    final launchUri = DesktopPlayerLauncher.channelBrowserUri(
      serverPort: 9090,
      accountId: 'm3u-seed-1',
      categoryId: 'cat',
      channelDbId: '',
      channelReference: 'DRM Live',
      channelName: 'DRM Live',
      channelLogo: drmChannel.logo ?? '',
      mode: 'itv',
    );
    final playerHttp = const DesktopPlayerJsonHttpHandlers();
    final drmPlayback = playerHttp.buildJsonResponse(
      DesktopPlayerResponse(
        url: drmChannel.sourceUrl ?? '',
        drmType: drmChannel.drmType,
        drmLicenseUrl: drmChannel.drmLicenseUrl,
        clearKeysJson: jsonEncode(drmChannel.clearKeys ?? const {}),
        inputstreamAddon: drmChannel.inputStreamAddon,
        manifestType: drmChannel.manifestType,
      ),
      null,
    );
    final drmPlaybackJson = jsonDecode(drmPlayback) as Map<String, dynamic>;

    final stalkerUrl = const StalkerPlaybackUrlUtils().mergeMissingQueryParams(
      'ffmpeg http://provider.test/play/live.php?stream=&play_token=',
      'ffmpeg http://provider.test/play/live.php?stream=1001&play_token=token-e2e',
    );
    final stalkerQuery = Uri.parse(
      const StalkerPlaybackUrlUtils().extractCmdUrl(stalkerUrl),
    ).queryParameters;
    final xtremeForPlayback = firstXtreme;
    xtremeForPlayback.action = AccountAction.itv;
    xtremeForPlayback.providerSettings['m3u8Path'] = xtremeBase;
    final xtremeUrl = const XtremeCatalogue().streamUrl(
      xtremeForPlayback,
      '1001',
      'ts',
    );

    final bookmarks = BookmarkCrudServiceContract();
    bookmarks.addCategory(
      const BookmarkCrudCategory(id: 'cat-e2e', name: 'E2E Favorites'),
    );
    final liveBookmark = BookmarkCrudRecord(
      id: '',
      accountName: stalkerAccounts.first.accountName,
      categoryTitle: 'Sports',
      channelId: '1001',
      channelName: 'Stalker Live One',
      command: stalkerUrl,
      categoryId: 'cat-e2e',
      logo: 'stalker-logo.png',
      accountAction: 'itv',
      categoryJson: '{"categoryId":"cat-e2e","categoryTitle":"Sports"}',
      channelJson: jsonEncode({
        'channelId': '1001',
        'name': 'Stalker Live One',
        'cmd': stalkerUrl,
        'logo': 'stalker-logo.png',
      }),
    );
    bookmarks.save(liveBookmark);
    final savedLiveBookmark = bookmarks.getByComposite(liveBookmark)!;
    final seriesAccount = _account(
      'xtreme-series-bookmark',
      'XTREME_API',
      xtremeBase,
      {'username': 'user', 'password': 'pass', 'm3u8Path': xtremeBase},
      action: AccountAction.series,
    );
    final episode = const CatalogueModelReader().episodeFromProvider(
      seriesAccount,
      {
        'id': 'episode-5',
        'title': 'Episode 5',
        'episode_num': '5',
        'container_extension': 'mp4',
      },
    );
    final episodeBookmark = BookmarkCrudRecord(
      id: '',
      accountName: seriesAccount.accountName,
      categoryTitle: 'Series',
      channelId: episode.id,
      channelName: episode.title,
      command: episode.command,
      categoryId: 'series-cat',
      accountAction: 'series',
    );
    bookmarks.save(episodeBookmark);
    final episodePlaybackWorks =
        bookmarks
            .getByComposite(episodeBookmark)
            ?.command
            .contains('/series/') ==
        true;
    final bookmarkJson = bookmarks.readToJson();
    final logoResolution = const BookmarkResolver().resolveBookmark(
      BookmarkResolutionInput(
        accountName: savedLiveBookmark.accountName,
        categoryName: savedLiveBookmark.categoryTitle,
        channelId: savedLiveBookmark.channelId,
        channelName: savedLiveBookmark.channelName,
        command: savedLiveBookmark.command,
        portalUrl: stalkerPortal,
        categoryId: savedLiveBookmark.categoryId ?? '',
        categoryJson: savedLiveBookmark.categoryJson,
        channelJson: savedLiveBookmark.channelJson,
        accountAction: AccountAction.itv,
      ),
      accounts: {stalkerAccounts.first.accountName: stalkerAccounts.first},
      loadCachedChannel: (_, _) => CatalogueChannel(
        channelId: '1001',
        name: 'Stalker Live One',
        logo: 'stalker-logo.png',
      ),
    );
    final secondBookmark = BookmarkCrudRecord(
      id: '',
      accountName: xtremeAccounts.first.accountName,
      categoryTitle: 'X Live',
      channelId: 'xt-1',
      channelName: 'Xtreme Live',
      command: xtremeUrl,
      categoryId: 'cat-e2e',
      accountAction: 'itv',
    );
    bookmarks.save(secondBookmark);
    final savedSecondBookmark = bookmarks.getByComposite(secondBookmark)!;
    final beforeOrder = bookmarks.getByCategory('cat-e2e');
    bookmarks.saveOrder([savedSecondBookmark.id, savedLiveBookmark.id]);
    final afterOrder = bookmarks.getByCategory('cat-e2e');
    final paginationWorks =
        beforeOrder.length == 2 &&
        afterOrder.length == 2 &&
        afterOrder.first.id == savedSecondBookmark.id &&
        bookmarks.page(0, 1).single.id != bookmarks.page(1, 1).single.id;
    bookmarks.toggle(savedSecondBookmark);
    final bookmarkToggleWorks =
        bookmarks.getById(savedSecondBookmark.id) == null;
    final watchProgress = const SeriesWatchStateServiceCoverageContract()
        .playbackProgressesForwardOnly();

    final sync = _runDatabaseSyncFlow();
    final cleanup = _runCleanupFlow(accounts);

    return {
      'configuration': configuration,
      'accountTypeCountsAfterSeed': seedCounts,
      'accountTypeCountsAfterBulkImport': importedCounts,
      'updatedAccountFields': updatedAccountFields,
      'cacheCoverage': {
        'liveCachePresentForEachAccountType':
            stalkerSnapshots.every(
              (snapshot) => snapshot.channels.length >= 2,
            ) &&
            xtremeSnapshots.every((snapshot) => snapshot.channelCount >= 2) &&
            m3uLive.savedChannelCount >= 3,
        'stalkerFallbackKeepsExistingRows':
            !stalkerFallback.cacheReplaced &&
            stalkerFallback.channels.length == 2,
        'stalkerVodAcrossCategories':
            vodRows.map((channel) => channel.categoryId).toSet().length >= 2,
        'stalkerSeriesAcrossCategories':
            seriesRows.map((channel) => channel.categoryId).toSet().length >= 2,
        'stalkerEpisodeExpansionContainsEpisode5': stalkerSeriesEpisodes.any(
          (channel) => channel.name.contains('Episode 5'),
        ),
        'xtremeVodAcrossCategories':
            (xtremeSnapshot
                    .categoriesByAction[XtremeReloadAction.vod]
                    ?.length ??
                0) >=
            2,
        'xtremeSeriesAcrossCategories':
            (xtremeSnapshot
                    .categoriesByAction[XtremeReloadAction.series]
                    ?.length ??
                0) >=
            2,
        'xtremeEpisodeCount': xtremeEpisodeTitles.length,
        'm3uDrmRowsPresent': parsedM3u.any(
          (entry) =>
              entry.drmType == 'org.w3.clearkey' &&
              entry.clearKeys?.isNotEmpty == true,
        ),
        'uncategorizedAllCategoryIncludesAllThreeChannels':
            uncatCache.savedCategoryTitles.single == 'All' &&
            uncatCache.savedChannelNamesByCategory['All']?.length == 3,
        'cacheHitPathsCovered': cacheHitPathsCovered,
        'stalkerPageIndexFallbackCovered':
            pageFetches >= 2 && stalkerPaged.channels.isNotEmpty,
        'cancellationStopsChannelFetch':
            cancellationRows.length == 1 && cancellationCallbacks == 1,
      },
      'playbackAndBookmarkCoverage': {
        'drmType': drmChannel.drmType,
        'drmKeysPresent': drmChannel.clearKeys?.isNotEmpty == true,
        'drmPlaybackUrlNonblank': (drmPlaybackJson['url'] as String? ?? '')
            .trim()
            .isNotEmpty,
        'drmLaunchUrlContainsLaunchPayload': launchUri.queryParameters
            .containsKey('launch'),
        'stalkerPlaybackHasStreamId': (stalkerQuery['stream'] ?? '').isNotEmpty,
        'stalkerPlaybackHasToken':
            (stalkerQuery['play_token'] ?? '').isNotEmpty,
        'xtremePlaybackUsesXtremeUrl': xtremeUrl.contains('/xtreme/'),
        'bookmarkExistsAfterSave': bookmarks.isBookmarked(liveBookmark),
        'bookmarkJsonContainsChannelName': bookmarkJson.contains(
          'Stalker Live One',
        ),
        'bookmarkLogoEnrichmentPresent': (logoResolution.logo ?? '').isNotEmpty,
        'bookmarkPlaybackHasToken':
            Uri.parse(
              const StalkerPlaybackUrlUtils().extractCmdUrl(
                savedLiveBookmark.command,
              ),
            ).queryParameters['play_token']?.isNotEmpty ==
            true,
        'seriesEpisodeBookmarkPlaybackWorks': episodePlaybackWorks,
        'seriesWatchPointerProgressionWorks':
            watchProgress['afterEpisode2Id'] == 'ep-2' &&
            watchProgress['afterOlderEpisodeStillId'] == 'ep-2' &&
            watchProgress['afterEpisode3Id'] == 'ep-3',
        'bookmarkPaginationOrderWorks': paginationWorks,
        'bookmarkToggleRemovesRecord': bookmarkToggleWorks,
        'bookmarkPaginationOrderAndToggleWork':
            paginationWorks && bookmarkToggleWorks,
      },
      'databaseSync': sync,
      'cleanup': cleanup,
      'uiLocalizationFormattingChecksExcluded': true,
    };
  }

  static Account _account(
    String name,
    String type,
    String url,
    Map<String, Object?> settings, {
    AccountAction action = AccountAction.itv,
  }) => Account(
    accountName: name,
    dbId: name,
    token: null,
    portalUrl: url,
    action: action,
    cacheEnabled: true,
    providerSettings: {'type': type, ...settings},
  );

  static Account? _findAccount(List<Account> accounts, String name) =>
      accounts.where((account) => account.accountName == name).firstOrNull;

  static void _saveAccount(List<Account> accounts, Account account) {
    final index = accounts.indexWhere(
      (row) => row.accountName == account.accountName,
    );
    if (index < 0) {
      accounts.add(account);
    } else {
      accounts[index] = account;
    }
  }

  static Account? _findNoXtremeAccount(String _) => null;
  static void _ignoreXtremeAccount(Account _) {}

  static List<Account> _ofType(
    List<Account> accounts,
    String type, [
    String? second,
  ]) => accounts.where((account) {
    final value = account.providerSettings['type'];
    return value == type || value == second;
  }).toList();

  static List<int> _accountTypeCounts(List<Account> accounts) => [
    _ofType(accounts, 'STALKER_PORTAL').length,
    _ofType(accounts, 'XTREME_API').length,
    _ofType(accounts, 'M3U8_LOCAL', 'M3U8_URL').length,
  ];

  static Map<String, Object?> _runDatabaseSyncFlow() {
    final root = Directory.systemTemp.createTempSync('uiptv-e2e-sync-');
    final source = '${root.path}/source.db';
    final target = '${root.path}/target.db';
    final reverse = '${root.path}/reverse.db';
    try {
      _createSyncDatabase(
        source,
        accountId: '100',
        accountName: 'Source',
        theme: 'DARK',
        playerPath: '/source/player-1',
      );
      _createSyncDatabase(
        target,
        accountId: '999',
        accountName: 'Stale',
        theme: 'LIGHT',
        playerPath: '/target/player-1',
      );
      _createSyncDatabase(
        reverse,
        accountId: 'reverse-stale',
        accountName: 'Reverse Stale',
        theme: 'REVERSE',
        playerPath: '/reverse/player-1',
      );
      const service = SqliteDatabaseSyncService();
      service.syncDatabases(
        sourcePath: source,
        targetPath: target,
        syncConfiguration: true,
        syncExternalPlayerPaths: false,
      );
      final sourceAccountCloned = _rowExists(target, 'Account', '100');
      final staleRemoved = !_rowExists(target, 'Account', '999');
      final pathsPreserved =
          _readValue(target, 'Configuration', 'playerPath1') ==
          '/target/player-1';
      final settingsCopied =
          _readValue(target, 'Configuration', 'themeMode') == 'DARK';
      final rowsCloned =
          _tableCounts(target).toString() == _tableCounts(source).toString();
      final accountInfoCloned =
          _rowExists(target, 'AccountInfo', 'info-100') &&
          _readValue(target, 'AccountInfo', 'accountStatus') == 'ACTIVE';
      final catalogAndWatchCloned = [
        'Category',
        'Channel',
        'VodCategory',
        'VodChannel',
        'VodWatchState',
        'SeriesCategory',
        'SeriesChannel',
        'SeriesEpisode',
        'SeriesWatchState',
        'SeriesWatchingNowSnapshot',
      ].every((table) => _rowExists(target, table, 'row-100'));
      final publicationCopied = _rowExists(
        target,
        'PublishedM3uSelection',
        'selection-100',
      );
      service.syncDatabases(
        sourcePath: source,
        targetPath: target,
        syncConfiguration: true,
        syncExternalPlayerPaths: true,
      );
      final externalPathsCopied =
          _readValue(target, 'Configuration', 'playerPath1') ==
          '/source/player-1';
      service.syncDatabases(
        sourcePath: target,
        targetPath: reverse,
        syncConfiguration: false,
        syncExternalPlayerPaths: false,
      );
      return {
        'sourceAccountCloned': sourceAccountCloned,
        'targetOnlyAndStaleAccountRemoved': sourceAccountCloned && staleRemoved,
        'tableRowCountsMatchSource': rowsCloned,
        'accountInfoCloned': accountInfoCloned,
        'allCatalogAndWatchRowsCloned': catalogAndWatchCloned,
        'defaultSyncPreservesTargetPlayerPaths': pathsPreserved,
        'defaultSyncCopiesSettingsAndPublicationSelection':
            settingsCopied && publicationCopied,
        'externalPathOptionCopiesSourcePlayerPaths': externalPathsCopied,
        'reverseSyncCopiesSourceData': _rowExists(reverse, 'Account', '100'),
        'reverseSyncPreservesTargetConfiguration':
            _readValue(reverse, 'Configuration', 'themeMode') == 'REVERSE',
      };
    } finally {
      root.deleteSync(recursive: true);
    }
  }

  static void _createSyncDatabase(
    String path, {
    required String accountId,
    required String accountName,
    required String theme,
    required String playerPath,
  }) {
    final database = SqliteDatabase.open(path);
    try {
      database.executeScript('''
        CREATE TABLE Account (id TEXT PRIMARY KEY, accountName TEXT);
        CREATE TABLE Configuration (id INTEGER PRIMARY KEY, themeMode TEXT, playerPath1 TEXT, languageLocale TEXT, autoRunServerOnStartup TEXT, resolveChainAndDeepRedirects TEXT);
        CREATE TABLE AccountInfo (id TEXT PRIMARY KEY, accountId TEXT, accountStatus TEXT);
        CREATE TABLE Category (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE Channel (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE VodCategory (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE VodChannel (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE VodWatchState (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE SeriesCategory (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE SeriesChannel (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE SeriesEpisode (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE SeriesWatchState (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE SeriesWatchingNowSnapshot (id TEXT PRIMARY KEY, accountId TEXT);
        CREATE TABLE PublishedM3uSelection (id TEXT PRIMARY KEY, accountId TEXT);
      ''');
      database.execute('INSERT INTO Account(id, accountName) VALUES (?, ?)', [
        accountId,
        accountName,
      ]);
      database.execute(
        'INSERT INTO Configuration(id, themeMode, playerPath1, languageLocale, autoRunServerOnStartup, resolveChainAndDeepRedirects) VALUES (1, ?, ?, ?, ?, ?)',
        [theme, playerPath, 'en-GB', '1', '1'],
      );
      database.execute(
        'INSERT INTO AccountInfo(id, accountId, accountStatus) VALUES (?, ?, ?)',
        ['info-$accountId', accountId, 'ACTIVE'],
      );
      for (final table in const [
        'Category',
        'Channel',
        'VodCategory',
        'VodChannel',
        'VodWatchState',
        'SeriesCategory',
        'SeriesChannel',
        'SeriesEpisode',
        'SeriesWatchState',
        'SeriesWatchingNowSnapshot',
        'PublishedM3uSelection',
      ]) {
        final id = table == 'PublishedM3uSelection'
            ? 'selection-$accountId'
            : 'row-$accountId';
        database.execute('INSERT INTO "$table"(id, accountId) VALUES (?, ?)', [
          id,
          accountId,
        ]);
      }
    } finally {
      database.close();
    }
  }

  static bool _rowExists(String path, String table, String id) {
    final database = SqliteDatabase.open(path);
    try {
      return database.query('SELECT 1 FROM "$table" WHERE id = ?', [
        id,
      ]).isNotEmpty;
    } finally {
      database.close();
    }
  }

  static Object? _readValue(String path, String table, String column) {
    final database = SqliteDatabase.open(path);
    try {
      return database
          .query('SELECT "$column" FROM "$table" LIMIT 1')
          .single[column];
    } finally {
      database.close();
    }
  }

  static Map<String, int> _tableCounts(String path) {
    final database = SqliteDatabase.open(path);
    try {
      final names = [
        'Account',
        'AccountInfo',
        'Category',
        'Channel',
        'VodCategory',
        'VodChannel',
        'VodWatchState',
        'SeriesCategory',
        'SeriesChannel',
        'SeriesEpisode',
        'SeriesWatchState',
        'SeriesWatchingNowSnapshot',
        'PublishedM3uSelection',
      ];
      return {
        for (final table in names)
          table:
              (database
                          .query('SELECT COUNT(*) AS count FROM "$table"')
                          .single['count']!
                      as num)
                  .toInt(),
      };
    } finally {
      database.close();
    }
  }

  static Map<String, Object?> _runCleanupFlow(List<Account> accounts) {
    final accountStore = DesktopApiAccountStore();
    for (final account in accounts) {
      final settings = account.providerSettings;
      account.dbId = accountStore.create({
        'accountName': account.accountName,
        'type': settings['type'],
        'username': settings['username'] ?? '',
        'password': settings['password'] ?? '',
        'url': account.portalUrl,
        'macAddress': settings['macAddress'] ?? '',
        'macAddressList': settings['macAddressList'] ?? '',
        'serialNumber': settings['serialNumber'] ?? '',
        'deviceId1': settings['deviceId1'] ?? '',
        'deviceId2': settings['deviceId2'] ?? '',
        'signature': settings['signature'] ?? '',
        'm3u8Path': settings['m3u8Path'] ?? '',
        'httpMethod': settings['httpMethod'] ?? '',
        'timezone': settings['timezone'] ?? '',
      });
    }
    final rows = <String, Map<String, int>>{
      for (final account in accounts)
        account.dbId!: {for (final table in cacheTableNames) table: 1},
    };
    final urls = <String, String?>{
      for (final account in accounts) account.dbId!: account.portalUrl,
    };
    final database = CacheClearDatabaseFixture(
      rowsByAccount: rows,
      portalUrls: urls,
    );
    final clear = CacheClearContract();
    final selected = [
      _ofType(accounts, 'STALKER_PORTAL').first,
      _ofType(accounts, 'XTREME_API').first,
      _ofType(accounts, 'M3U8_LOCAL', 'M3U8_URL').first,
    ];
    for (final account in selected) {
      clear.clearAccount(database, account.dbId!);
      if (accountStore.delete(account.dbId!)) accounts.remove(account);
    }
    final oneAccountPerTypeDeleted = selected.every(
      (account) =>
          accountStore.details(account.dbId!) == null &&
          !accounts.contains(account),
    );
    final oneAccountPerTypeCacheCleared = selected.every(
      (account) => cacheTableNames.every(
        (table) => clear.rowsForAccount(database, table, account.dbId!) == 0,
      ),
    );
    final remaining = _accountTypeCounts(accounts);
    clear.clearAll(database);
    final allCachesEmptyAfterGlobalClear = cacheTableNames.every(
      (table) => clear.tableRows(database, table) == 0,
    );
    var allRemainingAccountsDeleted = true;
    for (final account in List<Account>.of(accounts)) {
      final deleted = accountStore.delete(account.dbId!);
      allRemainingAccountsDeleted = allRemainingAccountsDeleted && deleted;
      if (deleted) accounts.remove(account);
    }
    final allCachesRemainEmpty = cacheTableNames.every(
      (table) => clear.tableRows(database, table) == 0,
    );
    return {
      'oneAccountPerTypeCacheTablesCleared': oneAccountPerTypeCacheCleared,
      'oneAccountPerTypeDeleted': oneAccountPerTypeDeleted,
      'remainingAccountCounts': remaining,
      'allCachesEmptyAfterGlobalClear': allCachesEmptyAfterGlobalClear,
      'allAccountsDeleted':
          allRemainingAccountsDeleted &&
          accounts.isEmpty &&
          accountStore.summaries().isEmpty,
      'allCachesRemainEmpty': allCachesRemainEmpty,
    };
  }
}
