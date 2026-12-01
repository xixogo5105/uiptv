import 'dart:convert';

import 'account_scoped_channel_lookup.dart';
import 'account_media_context.dart';
import 'account_category_cache.dart';
import 'account_scoped_category_lookup.dart';
import 'channel_batch_pager.dart';
import 'catalogue_models.dart';
import 'channel_catalogue_parser.dart';
import 'channel_service_private_helpers.dart';
import 'm3u_playlist_parser.dart';

class ChannelServiceBatchLookupContract {
  const ChannelServiceBatchLookupContract();

  Map<String, Object?> cachedVodPages() {
    final source = List.generate(101, (index) => 'movie-$index');
    final emittedBatchSizes = <int>[];
    final progress = <ChannelPageProgress>[];
    final result = const ChannelBatchPager<String>().read(
      pageSize: 100,
      totalItems: source.length,
      fetchPage: (offset, limit) => source.skip(offset).take(limit).toList(),
      onBatch: (batch) => emittedBatchSizes.add(batch.length),
      onProgress: progress.add,
    );
    return {
      'resultCount': result.length,
      'emittedBatchSizes': emittedBatchSizes,
      'progressFetchedItems': progress
          .map((value) => value.fetchedItems)
          .toList(),
      'lastTotalItems': progress.last.totalItems,
    };
  }
  Map<String, Object?> requestedChannelIds() {
    final result = const AccountScopedChannelLookup().findByChannelIds(
      rows: _batchRows(),
      channelIds: const ['one', 'three', 'missing'],
      accountId: 'account-a',
    );
    return {'count': result.length, 'ids': result.map((row) => row.channelId).toList()};
  }

  Map<String, Object?> deduplicatedChannelIds() {
    final result = const AccountScopedChannelLookup().findByChannelIds(
      rows: _batchRows(),
      channelIds: const ['dup', 'dup', 'other', 'dup'],
      accountId: 'account-a',
    );
    return {
      'count': result.length,
      'dupCount': result.where((channel) => channel.channelId == 'dup').length,
      'otherCount': result.where((channel) => channel.channelId == 'other').length,
    };
  }

  Map<String, Object?> emptyChannelIdInputs() {
    const lookup = AccountScopedChannelLookup();
    final rows = _batchRows();
    final nullResult = lookup.findByChannelIds(
      rows: rows,
      channelIds: null,
      accountId: 'account-a',
    );
    final emptyResult = lookup.findByChannelIds(
      rows: rows,
      channelIds: const [],
      accountId: 'account-a',
    );
    final blankResult = lookup.findByChannelIds(
      rows: rows,
      channelIds: const [' ', '', null],
      accountId: 'account-a',
    );
    final blankAccount = lookup.findByChannelIds(
      rows: rows,
      channelIds: const ['one'],
      accountId: '',
    );
    final nullAccount = lookup.findByChannelIds(
      rows: rows,
      channelIds: const ['one'],
      accountId: null,
    );
    return {
      'nullResultNotNull': nullResult != null,
      'nullIdsEmpty': nullResult.isEmpty,
      'emptyIdsEmpty': emptyResult.isEmpty,
      'blankIdsEmpty': blankResult.isEmpty,
      'blankAccountEmpty': blankAccount.isEmpty,
      'nullAccountEmpty': nullAccount.isEmpty,
    };
  }

  Map<String, Object?> cachedLiveIdOrNameFallback() {
    const lookup = AccountScopedChannelLookup();
    final rows = [
      _row('account-a', 'live-1', 'News One'),
      _row('account-a', 'live-2', 'Sports One'),
      _row('account-b', 'live-1', 'Other Account Channel'),
    ];
    final byId = lookup.findLiveByIdOrName(
      rows: rows,
      accountId: 'account-a',
      channelId: 'live-1',
      channelName: '',
    );
    final byName = lookup.findLiveByIdOrName(
      rows: rows,
      accountId: 'account-a',
      channelId: '',
      channelName: ' sports one ',
    );
    final emptyLookup = lookup.findLiveByIdOrName(
      rows: rows,
      accountId: 'account-a',
      channelId: '',
      channelName: '',
    );
    final nullAccount = lookup.findLiveByIdOrName(
      rows: rows,
      accountId: null,
      channelId: 'live-1',
      channelName: 'News One',
    );
    return {
      'byId': byId?.channelId,
      'byNormalizedName': byName?.channelId,
      'emptyLookupMissing': emptyLookup == null,
      'nullAccountMissing': nullAccount == null,
    };
  }
  Map<String, Object?> cachedVodAndSeriesCategoryResolution() {
    const lookup = AccountScopedCategoryLookup();
    final rows = const [
      AccountCategoryRow(
        accountId: 'account-a',
        action: 'vod',
        databaseId: 'vod-db-id',
        providerId: 'vod-1',
        title: 'Movies',
      ),
      AccountCategoryRow(
        accountId: 'account-a',
        action: 'series',
        databaseId: 'series-db-id',
        providerId: 'series-1',
        title: 'Shows',
      ),
      AccountCategoryRow(
        accountId: 'account-b',
        action: 'vod',
        databaseId: 'foreign-db-id',
        providerId: 'foreign-vod',
        title: 'Movies',
      ),
    ];
    final vodByDatabaseId = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'vod',
      categoryKey: 'vod-db-id',
    );
    final vodByTitle = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'vod',
      categoryKey: 'Movies',
    );
    final vodByProviderId = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'vod',
      categoryKey: 'vod-1',
    );
    final unknownCategory = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'vod',
      categoryKey: 'unknown',
    );
    final seriesByTitle = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'series',
      categoryKey: 'Shows',
    );
    final seriesByProviderId = lookup.resolve(
      rows: rows,
      accountId: 'account-a',
      action: 'series',
      categoryKey: 'series-1',
    );
    return {
      'vodByDatabaseId': vodByDatabaseId?.providerId,
      'vodByTitle': vodByTitle?.providerId,
      'vodByProviderId': vodByProviderId?.providerId,
      'unknownCategoryMissing': unknownCategory == null,
      'seriesByTitle': seriesByTitle?.providerId,
      'seriesByProviderId': seriesByProviderId?.providerId,
    };
  }
  Map<String, Object?> privateLogoDedupeThrottleAndCategoryRules() {
    const helpers = ChannelServicePrivateHelpers();
    final account = Account(
      accountName: 'channel-private-helpers',
      dbId: 'channel-private-helpers',
      token: null,
      portalUrl: 'http://provider.test/player_api.php',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: const {},
    );
    final categories = [
      const AccountCategoryRow(
        accountId: 'channel-private-helpers',
        action: 'itv',
        databaseId: 'category-db-id',
        providerId: 'provider-20',
        title: 'Kids',
      ),
    ];
    final basePortal = Account(
      accountName: account.accountName,
      dbId: account.dbId,
      token: null,
      portalUrl: account.portalUrl,
      action: account.action,
      cacheEnabled: true,
      providerSettings: {
        'serverPortalUrl': 'http://portal.test/stalker_portal/server/load.php',
      },
    );
    final deduped = helpers.dedupeChannels([
      CatalogueChannel(
        channelId: 'dup',
        name: 'Same',
        command: 'http://stream/1',
      ),
      CatalogueChannel(
        channelId: 'dup',
        name: 'Same',
        command: 'http://stream/1',
      ),
      CatalogueChannel(
        channelId: 'other',
        name: 'Other',
        command: 'http://stream/2',
      ),
    ]);
    final throttle = helpers.createThrottle(
      baseDelayMilliseconds: 0,
      maxDelayMilliseconds: 10,
      jitterMilliseconds: 0,
    );
    return {
      'categoryByDatabaseId': helpers.resolveCategoryDbId(
        rows: categories,
        account: account,
        categoryKey: 'category-db-id',
      ),
      'categoryByTitle': helpers.resolveCategoryDbId(
        rows: categories,
        account: account,
        categoryKey: 'Kids',
      ),
      'categoryByProviderId': helpers.resolveCategoryDbId(
        rows: categories,
        account: account,
        categoryKey: 'provider-20',
      ),
      'blankCategory': helpers.resolveCategoryDbId(
        rows: categories,
        account: account,
        categoryKey: '',
      ),
      'streamIcon': helpers.extractLogoFromExtraJson(
        '{"stream_icon":"http://logo.test/img.png"}',
      ),
      'cover': helpers.extractLogoFromExtraJson(
        '{"cover":"http://logo.test/cover.png"}',
      ),
      'movieImage': helpers.extractLogoFromExtraJson(
        '{"movie_image":"http://logo.test/movie.png"}',
      ),
      'invalidExtraJson': helpers.extractLogoFromExtraJson('{bad'),
      'absoluteLogo': helpers.normalizeLogoUrl(
        account,
        'http://cdn.test/logo.png',
      ),
      'blankLogo': helpers.normalizeLogoUrl(account, ' '),
      'relativeLogo': helpers.normalizeLogoUrl(basePortal, '/logo.png'),
      'protocolRelativeLogo': helpers.normalizeLogoUrl(
        basePortal,
        '//cdn.test/logo.png',
      ),
      'invalidPortalLogo': helpers.normalizeLogoUrl(
        Account(
          accountName: account.accountName,
          dbId: account.dbId,
          token: null,
          portalUrl: account.portalUrl,
          action: account.action,
          cacheEnabled: true,
          providerSettings: const {'serverPortalUrl': 'not a uri'},
        ),
        '/logo.png',
      ),
      'singleQuotedLogo': helpers.trimWrappedLogo(" 'logo.png' "),
      'doubleQuotedLogo': helpers.trimWrappedLogo(' "logo.png" '),
      'dedupedCount': deduped.length,
      'nullDedupeEmpty': helpers.dedupeChannels(null).isEmpty,
      'successThrottleDelay': throttle.onSuccess(),
      'failureThrottleDelay': throttle.onFailure(),
    };
  }
  Map<String, Object?> paginationAndProviderJsonVariants() {
    const parser = StalkerCatalogueParser();
    final pagination = parser.parsePagination(
      jsonEncode({
        'pagination': {'total_items': 42, 'max_page_items': 10},
      }),
    );
    final jsPagination = parser.parsePagination(
      jsonEncode({
        'js': {'total_items': 12, 'max_page_items': 6},
      }),
    );
    final livePayload = {
      'js': {
        'data': [
          {
            'id': 1,
            'name': 'Live One',
            'number': '101',
            'cmd': 'ffmpeg http://live/one',
            'logo': '/logo.png',
            'censored': 0,
            'status': 1,
            'hd': 1,
            'tv_genre_id': 'news',
          },
          {
            'id': 1,
            'name': 'Live One',
            'number': '101',
            'cmd': 'ffmpeg http://live/one',
            'logo': '/logo.png',
            'censored': 0,
            'status': 1,
            'hd': 1,
            'tv_genre_id': 'news',
          },
        ],
      },
    };
    Account accountFor(AccountAction action) => Account(
      accountName: 'parse-${action.name}',
      dbId: 'parse-${action.name}',
      token: null,
      portalUrl: 'http://provider.test/player_api.php',
      action: action,
      cacheEnabled: true,
      providerSettings: {
        'type': 'STALKER_PORTAL',
        'serverPortalUrl': 'http://portal.test/stalker_portal/server/load.php',
      },
    );
    final account = accountFor(AccountAction.vod);
    final vodChannels = parser.parseVodChannels(
      account,
      jsonEncode({
        'data': [
          {
            'id': 7,
            'o_name': 'Movie Name',
            'cmd': 'movie-cmd',
            'tv_genre_id': 'movies',
            'screenshot_uri': '',
            'stream_icon': '',
            'cover': '/covers/movie.jpg',
            'censored': 0,
            'status': 1,
            'hd': 0,
          },
        ],
      }),
    );
    final seriesAccount = accountFor(AccountAction.series);
    final seriesChannels = parser.parseVodChannels(
      seriesAccount,
      jsonEncode({
        'js': {
          'data': [
            {
              'id': 8,
              'name': 'Series Name',
              'cmd': 'series-cmd',
              'tv_genre_id': 'series',
              'movie_image': 'http://img/series.jpg',
              'series': [3, 1],
              'censored': 0,
              'status': 1,
              'hd': 1,
            },
          ],
        },
      }),
    );
    final liveChannels = parser.parseItvChannels(jsonEncode(livePayload));
    return {
      'paginationTotal': pagination?.maxPageItems,
      'paginationPages': pagination?.pageCount,
      'jsPaginationTotal': jsPagination?.maxPageItems,
      'jsPaginationPages': jsPagination?.pageCount,
      'emptyPaginationNull': parser.parsePagination('{}') == null,
      'invalidPaginationNull': parser.parsePagination('{bad') == null,
      'liveCount': liveChannels.length,
      'liveCategoryId': liveChannels.firstOrNull?.categoryId,
      'invalidLiveEmpty': parser.parseItvChannels('{bad').isEmpty,
      'vodCount': vodChannels.length,
      'vodName': vodChannels.firstOrNull?.name,
      'vodLogo': vodChannels.firstOrNull?.logo,
      'seriesCount': seriesChannels.length,
      'firstSeriesEpisodeName': seriesChannels.firstOrNull?.name,
      'invalidSeriesEmpty': parser.parseVodChannels(seriesAccount, '{bad').isEmpty,
    };
  }
  Map<String, Object?> channelParamsAndProgress() {
    const parser = StalkerCatalogueParser();
    final params = parser.channelOrSeriesParams(
      'cat',
      3,
      AccountAction.series,
      movieId: '',
      seasonId: 'season-1',
    );
    const progress = (
      fetchedItems: 1,
      totalItems: 2,
      pageNumber: 3,
      pageCount: 4,
    );
    return {
      'seriesType': params['type'],
      'movieId': params['movie_id'],
      'seasonId': params['season_id'],
      'seriesPage': params['p'],
      'fetchedItems': progress.fetchedItems,
      'totalItems': progress.totalItems,
      'pageNumber': progress.pageNumber,
      'pageCount': progress.pageCount,
    };
  }
  Map<String, Object?> privatePaginationFilterAndPortalRules() {
    const helpers = ChannelServicePrivateHelpers();
    const parser = StalkerCatalogueParser();
    final vodParams = parser.channelOrSeriesParams('cat', 2, AccountAction.vod);
    final itvParams = parser.channelOrSeriesParams('cat', 2, AccountAction.itv);
    final disabledLockChannels = [
      CatalogueChannel(channelId: 'id', name: 'Name'),
    ];
    final preservedChannels = helpers.maybeFilterChannels(
      channels: disabledLockChannels,
      applyFilter: true,
      parentalLock: false,
      filter: (_) => const [],
    );
    ChannelPageProgress? progress;
    helpers.emitProgress(
      onProgress: (value) => progress = value,
      fetchedItems: -2,
      totalItems: -3,
      pageNumber: 0,
      pageCount: -4,
    );
    final clampedProgress = progress!;
    var nullProgressCallbackAccepted = false;
    try {
      helpers.emitProgress(
        onProgress: null,
        fetchedItems: 1,
        totalItems: 1,
        pageNumber: 1,
        pageCount: 1,
      );
      nullProgressCallbackAccepted = true;
    } catch (_) {}
    return {
      'vodPage': vodParams['p'],
      'itvGenre': itvParams['genre'],
      'preferredMovieImage': helpers.preferredVodLogo({'movie_image': 'movie'}),
      'preferredCover': helpers.preferredVodLogo({
        'cover': 'cover',
        'movie_image': 'movie',
      }),
      'nullPreferredLogo': helpers.preferredVodLogo(null),
      'parentalFilterPreservesChannels': identical(
        disabledLockChannels,
        preservedChannels,
      ),
      'nullCancellationMeansNotCancelled': !helpers.isPageFetchCancelled(null),
      'trueCancellationMeansCancelled': helpers.isPageFetchCancelled(
        () => true,
      ),
      'falseLogoCancellation': helpers.isLogoResolutionCancelled(() => false),
      'trueLogoCancellation': helpers.isLogoResolutionCancelled(() => true),
      'emptyPage': helpers.isEmptyChannelPage(const []),
      'populatedPage': helpers.isEmptyChannelPage(disabledLockChannels),
      'emptyPageLimit': helpers.resolveMaxAdditionalPages(pageCount: null),
      'populatedPageLimit': helpers.resolveMaxAdditionalPages(pageCount: 5),
      'clampedProgress': [
        clampedProgress.fetchedItems,
        clampedProgress.totalItems,
        clampedProgress.pageNumber,
        clampedProgress.pageCount,
      ],
      'nullProgressCallbackAccepted': nullProgressCallbackAccepted,
      'nullAccountOrigin': helpers.portalOrigin(null),
      'portalOrigin': helpers.portalOrigin('http://portal.test:8080/stalker'),
      'invalidPortalOrigin': helpers.portalOrigin('not a uri'),
    };
  }

  List<AccountChannelRow> _batchRows() => [
    _row('account-a', 'one', 'One'),
    _row('account-a', 'two', 'Two'),
    _row('account-a', 'three', 'Three'),
    _row('account-a', 'dup', 'Dup'),
    _row('account-a', 'other', 'Other'),
    _row('account-b', 'one', 'Foreign One'),
  ];

  AccountChannelRow _row(String accountId, String channelId, String name) =>
      AccountChannelRow(
        accountId: accountId,
        channel: CatalogueChannel(channelId: channelId, name: name),
      );
}

class CategoryServiceCoverageContract {
  const CategoryServiceCoverageContract();

  Map<String, Object?> cachedBackingStores() {
    final cache = AccountCategoryCache();
    final now = DateTime.utc(2026, 11, 30);
    for (final row in const [
      AccountCategoryRow(
        accountId: 'account-a',
        action: 'itv',
        databaseId: 'live-db',
        providerId: 'live-1',
        title: 'News',
      ),
      AccountCategoryRow(
        accountId: 'account-a',
        action: 'vod',
        databaseId: 'vod-db',
        providerId: 'vod-1',
        title: 'Movies',
      ),
      AccountCategoryRow(
        accountId: 'account-a',
        action: 'series',
        databaseId: 'series-db',
        providerId: 'series-1',
        title: 'Shows',
      ),
    ]) {
      cache.saveAll(
        accountId: row.accountId,
        action: row.action,
        rows: [row],
        savedAt: now,
      );
    }
    return {
      'nullAccountEmpty':
          cache.getCached(accountId: null, action: 'itv').isEmpty,
      'liveCount': cache.getCached(accountId: 'account-a', action: 'itv').length,
      'vodCount': cache.getCached(accountId: 'account-a', action: 'vod').length,
      'seriesCount':
          cache.getCached(accountId: 'account-a', action: 'series').length,
    };
  }

  Map<String, Object?> freshVodSeriesCache() {
    final cache = AccountCategoryCache();
    const category = AccountCategoryRow(
      accountId: 'fresh-vod-cache',
      action: 'vod',
      databaseId: 'vod-db',
      providerId: 'vod-1',
      title: 'Movies',
    );
    final now = DateTime.utc(2026, 11, 30);
    cache.saveAll(
      accountId: category.accountId,
      action: category.action,
      rows: const [category],
      savedAt: now.subtract(const Duration(hours: 1)),
    );
    final rows = cache.getFreshOrFetch(
      accountId: category.accountId,
      action: category.action,
      now: now,
      ttl: const Duration(days: 30),
      fetch: () => const [],
    );
    return {'count': rows.length, 'title': rows.firstOrNull?.title};
  }

  Map<String, Object?> fetchAndStoreMissingCategories() {
    final cache = AccountCategoryCache();
    const remote = AccountCategoryRow(
      accountId: 'provider-vod-cache',
      action: 'vod',
      databaseId: 'vod-db',
      providerId: 'vod-2',
      title: 'Cinema',
    );
    final rows = cache.getFreshOrFetch(
      accountId: remote.accountId,
      action: remote.action,
      now: DateTime.utc(2026, 11, 30),
      ttl: const Duration(days: 30),
      fetch: () => const [remote],
    );
    return {
      'count': rows.length,
      'title': rows.firstOrNull?.title,
      'storedCount':
          cache.getCached(accountId: remote.accountId, action: remote.action)
              .length,
    };
  }

  Map<String, Object?> nonLiveCacheAndJson() {
    final cache = AccountCategoryCache();
    const category = AccountCategoryRow(
      accountId: 'series-category-cache',
      action: 'series',
      databaseId: 'series-db',
      providerId: 'series-1',
      title: 'Shows',
    );
    cache.saveAll(
      accountId: category.accountId,
      action: category.action,
      rows: const [category],
      savedAt: DateTime.utc(2026, 11, 30),
    );
    final rows = cache.getCached(
      accountId: category.accountId,
      action: category.action,
    );
    final json = cache.readToJson(
      accountId: category.accountId,
      action: category.action,
    );
    return {'count': rows.length, 'jsonContainsTitle': json.contains('Shows')};
  }

  Map<String, Object?> localM3uReload(String playlist) {
    const parser = M3uPlaylistParser();
    final entries = parser.parseCategoryContent(playlist);
    final cache = AccountCategoryCache();
    final categories = entries
        .map(
          (entry) => AccountCategoryRow(
            accountId: 'm3u-local',
            action: 'itv',
            databaseId: 'live:${entry.groupTitle}',
            providerId: entry.groupTitle,
            title: entry.groupTitle,
          ),
        )
        .toList(growable: false);
    cache.saveAll(
      accountId: 'm3u-local',
      action: 'itv',
      rows: categories,
      savedAt: DateTime.utc(2026, 11, 30),
    );
    return {
      'atLeastTwoCategories': categories.length >= 2,
      'categoryCacheNotEmpty':
          cache.getCached(accountId: 'm3u-local', action: 'itv').isNotEmpty,
    };
  }
}
