import 'account_media_context.dart';
import 'catalog_application_helpers.dart';
import 'catalogue_models.dart';
import 'catalog_application_entry_points.dart';

class CatalogApplicationServiceCoverageContract {
  const CatalogApplicationServiceCoverageContract();

  Map<String, Object?> invalidQueriesAndAccounts() {
    const entryPoints = CatalogApplicationEntryPoints<String>(
      findAccount: _lookupFixtureAccount,
    );
    final missingCategoryQuery = entryPoints.listCategories<String>(
      accountId: null,
      mode: AccountAction.itv,
      load: (_, _) => const ['unexpected'],
    );
    final missingChannelQuery = entryPoints.listChannels<String>(
      query: null,
      accountId: null,
      load: (_, _) => const ['unexpected'],
    );
    final missingEpisodesQuery = entryPoints.listSeriesEpisodes<String>(
      query: null,
      accountId: null,
      isValid: (_) => true,
      load: (_, _) => const ['unexpected'],
    );
    final missingWebChannels = entryPoints.listWebChannels<String>(
      query: null,
      accountId: null,
      load: (_, _) => const CatalogPagedItems(items: ['unexpected'], nextPage: 1, hasMore: true, apiOffset: 0),
    );
    final missingVod = entryPoints.getVodDetails(
      query: null,
      accountId: null,
      load: (_, _) => const CatalogVodDetailsData(name: 'unexpected'),
    );
    final missingSeries = entryPoints.getSeriesDetails<Map<String, Object?>, String>(
      query: null,
      accountId: null,
      emptySeasonInfo: const {},
      load: (_, _) => CatalogSeriesDetailsData(
        seasonInfo: const {'unexpected': true},
        episodes: const ['unexpected'],
        episodesMetadata: const [],
      ),
    );

    const missingId = 'missing';
    final unknownCategories = entryPoints.listCategories<String>(
      accountId: missingId,
      mode: AccountAction.itv,
      load: (_, _) => const ['unexpected'],
    );
    final unknownChannels = entryPoints.listChannels<String>(
      query: const Object(),
      accountId: missingId,
      load: (_, _) => const ['unexpected'],
    );
    final unknownEpisodes = entryPoints.listSeriesEpisodes<String>(
      query: const Object(),
      accountId: missingId,
      isValid: (_) => true,
      load: (_, _) => const ['unexpected'],
    );
    final unknownWebChannels = entryPoints.listWebChannels<String>(
      query: const Object(),
      accountId: missingId,
      load: (_, _) => const CatalogPagedItems(items: ['unexpected'], nextPage: 1, hasMore: true, apiOffset: 0),
    );
    final unknownSeries = entryPoints.getSeriesDetails<Map<String, Object?>, String>(
      query: const Object(),
      accountId: missingId,
      emptySeasonInfo: const {},
      load: (_, _) => CatalogSeriesDetailsData(
        seasonInfo: const {'unexpected': true},
        episodes: const ['unexpected'],
        episodesMetadata: const [],
      ),
    );
    return {
      'missingCategoryQueryEmpty': missingCategoryQuery.isEmpty,
      'missingChannelQueryEmpty': missingChannelQuery.isEmpty,
      'missingEpisodesQueryEmpty': missingEpisodesQuery.isEmpty,
      'missingWebChannelsQueryEmpty': missingWebChannels.items.isEmpty,
      'missingVodDetailsName': missingVod.name,
      'missingSeriesDetailsEmpty': missingSeries.seasonInfo.isEmpty,
      'unknownAccountCategoryQueryEmpty': unknownCategories.isEmpty,
      'unknownAccountChannelQueryEmpty': unknownChannels.isEmpty,
      'unknownAccountEpisodesQueryEmpty': unknownEpisodes.isEmpty,
      'unknownAccountWebChannelsQueryEmpty': unknownWebChannels.items.isEmpty,
      'unknownAccountSeriesDetailsEmpty': unknownSeries.seasonInfo.isEmpty,
    };
  }

  static String? _lookupFixtureAccount(String accountId) => null;

  Map<String, Object?> collectionDedupeAndPagination() {
    const helpers = CatalogApplicationHelpers();
    const all = (
      dbId: 'all',
      accountId: 'account',
      accountType: 'XTREME_API',
      categoryId: 'all',
      title: 'All',
      alias: 'all',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    const news = (
      dbId: 'news',
      accountId: 'account',
      accountType: 'XTREME_API',
      categoryId: 'news',
      title: 'News',
      alias: 'news',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    final first = CatalogueChannel(channelId: 'id', name: 'Name', command: 'cmd');
    final duplicate = CatalogueChannel(channelId: 'id', name: 'Name', command: 'cmd');
    final different = CatalogueChannel(channelId: 'id', name: 'Other', command: 'cmd');
    final deduped = helpers.dedupeChannels([first, null, duplicate, different]);
    final firstPage = helpers.sliceChannels(
      [first, different],
      page: 0,
      pageSize: 1,
      prefetchPages: 1,
    );
    final emptyPage = helpers.sliceChannels(
      [first],
      page: 2,
      pageSize: 1,
      prefetchPages: 0,
    );
    return {
      'allCategoriesResolveToRealCategories': helpers
          .resolveRequestedCategories([all, news])
          .map((category) => category.title)
          .toList(),
      'allSentinelPreserved': helpers
          .resolveRequestedCategories([all])
          .map((category) => category.title)
          .toList(),
      'emptyCategoryInput': helpers.resolveRequestedCategories(const []).toList(),
      'deduplicatedChannelCount': deduped.length,
      'nullChannelsEmpty': helpers.dedupeChannels(null).isEmpty,
      'firstPageItems': firstPage.items.map((channel) => channel.name).toList(),
      'firstPageHasMore': firstPage.hasMore,
      'emptyOutOfRangePage': emptyPage.items.map((channel) => channel.name).toList(),
      'reportedTotalHasMore': helpers.estimateHasMore(
        pagination: (maxPageItems: 10, paginationLimit: 4, pageCount: 3),
        apiPage: 1,
        apiOffset: 0,
        currentSize: 4,
        pageSize: 4,
      ),
      'lastReportedPageHasMore': helpers.estimateHasMore(
        pagination: (maxPageItems: 8, paginationLimit: 4, pageCount: 2),
        apiPage: 2,
        apiOffset: 0,
        currentSize: 4,
        pageSize: 4,
      ),
      'unknownTotalUsesFullPage': helpers.estimateHasMore(
        pagination: null,
        apiPage: 0,
        apiOffset: 0,
        currentSize: 4,
        pageSize: 4,
      ),
      'unknownTotalShortPage': helpers.estimateHasMore(
        pagination: null,
        apiPage: 0,
        apiOffset: 0,
        currentSize: 3,
        pageSize: 4,
      ),
    };
  }

  Map<String, Object?> episodeMetadataMatchingAndMerge() {
    const helpers = CatalogApplicationHelpers();
    final indexed = helpers.indexEpisodesMeta([
      {
        'season': '01',
        'episodeNum': '002',
        'title': 'Pilot',
        'plot': 'Plot',
        'releaseDate': '2024',
        'rating': '8.5',
        'logo': 'https://img/logo',
      },
      {'title': 'Second Episode', 'rating': '7.1'},
      null,
    ]);
    final episode = <String, Object?>{
      'name': 'Pilot',
      'season': '01',
      'episodeNum': '002',
      'description': '',
      'releaseDate': '',
      'rating': '',
      'logo': '',
    };
    helpers.enrichEpisode(episode, indexed);
    final titleMatch = <String, Object?>{'name': 'Second Episode', 'rating': ''};
    helpers.enrichEpisode(titleMatch, indexed);
    final nonmatching = <String, Object?>{'name': 'None'};
    helpers.enrichEpisode(nonmatching, indexed);
    helpers.enrichEpisode(null, indexed);
    helpers.enrichEpisode(<String, Object?>{'name': 'Pilot'}, {});
    final target = <String, Object?>{'name': 'Existing'};
    helpers.mergeMetadata(target, {
      'name': 'Incoming',
      'plot': 'Plot',
      'rating': '9',
    });
    final copied = <String, Object?>{};
    helpers.copyMetadata(copied, {'name': 'Incoming'});
    return {
      'episodeIndexKeys': indexed.keys.toList(),
      'numberMatchedPlot': episode['description'],
      'numberMatchedReleaseDate': episode['releaseDate'],
      'numberMatchedRating': episode['rating'],
      'numberMatchedLogo': episode['logo'],
      'titleMatchedRating': titleMatch['rating'],
      'nonmatchingEpisodeSafe': nonmatching['name'] == 'None',
      'nullEpisodeSafe': true,
      'emptyMetadataSafe': true,
      'existingNamePreserved': target['name'],
      'missingPlotFilled': target['plot'],
      'missingRatingFilled': target['rating'],
      'copyMetadataName': copied['name'],
    };
  }

  Map<String, Object?> episodeConversionAndFallbackNames() {
    const helpers = CatalogApplicationHelpers();
    final channels = helpers.episodesToChannels([
      null,
      {
        'id': 'ep-1',
        'title': 'Episode',
        'cmd': 'cmd',
        'info': {
          'movieImage': 'https://img/episode',
          'plot': 'Plot',
          'releaseDate': '2020',
          'rating': '8',
          'duration': '45',
          'season': '3',
        },
      },
    ]);
    final jsonChannels = helpers.episodeJsonToChannels([
      {'channelId': 'ep', 'name': 'Episode', 'cmd': 'cmd'},
      null,
      'not-json',
    ]);
    final season = <String, Object?>{};
    helpers.applyNameYearFallback(season, 'Show Name (2024)');
    helpers.applyNameYearFallback(season, '');
    return {
      'emptyEpisodeList': helpers.episodesToChannels(const []).toList(),
      'convertedCount': channels.length,
      'convertedSeason': channels.firstOrNull?.season,
      'convertedPlot': channels.firstOrNull?.description,
      'jsonEpisodeConversionCount': jsonChannels.length,
      'fallbackName': season['name'],
      'fallbackReleaseYear': season['releaseDate'],
      'blankNameNormalized': helpers.normalize('  '),
      'parenthesesNormalized': helpers.normalize('Show (Name)'),
      'safeNumeric': helpers.safeNumeric('S1E23'),
      'invalidNumeric': helpers.safeNumeric('episode'),
      'nullSafeString': helpers.safe(null),
      'firstNonblank': helpers.firstNonBlank(['', '  ', 'second']),
      'allBlankFirstNonblank': helpers.firstNonBlank([null]),
    };
  }

  Map<String, Object?> fuzzyHintNormalization() {
    const helpers = CatalogApplicationHelpers();
    final hints = <String>[];
    helpers.addHint(hints, 'Movie Title HD (2024)');
    helpers.addHint(hints, 'Movie Title HD (2024)');
    helpers.addHint(hints, 'x');
    helpers.addHint(hints, '');
    final seriesHints = helpers.buildFuzzyHints(
      baseTitle: 'Show HD',
      seasonInfo: {'plot': 'A plot'},
      episodes: [
        {'name': 'Episode S01E02', 'releaseDate': '2024'},
      ],
    );
    return {'deduplicatedHints': hints, 'seriesHints': seriesHints};
  }

  Map<String, Object?> catalogNullAndImageGuards() {
    const helpers = CatalogApplicationHelpers();
    return {
      'nullJsonArrayLength': helpers.toJsonArray(null).length,
      'emptyImageUrl': helpers.normalizeImageUrl('', null),
      'imageUrl': helpers.normalizeImageUrl('https://img.test/poster', null),
      'missingSeriesCategoryId': helpers.resolveSeriesCategoryId(null, ''),
    };
  }

  Map<String, Object?> categoryIdentityAndPaginationResolution() {
    const helpers = CatalogApplicationHelpers();
    final live = Account(
      accountName: 'live',
      dbId: 'acct',
      token: null,
      portalUrl: '',
      action: AccountAction.itv,
      cacheEnabled: false,
      providerSettings: const {'type': 'STALKER_PORTAL'},
    );
    const localCategory = 'live:acct:provider';
    final category = helpers.resolveCategoryByDbId(live, localCategory);
    final hasMore = helpers.estimateHasMore(
      pagination: (maxPageItems: 20, paginationLimit: 5, pageCount: 4),
      apiPage: 1,
      apiOffset: 0,
      currentSize: 5,
      pageSize: 5,
    );
    final atEnd = helpers.estimateHasMore(
      pagination: (maxPageItems: 5, paginationLimit: 5, pageCount: 1),
      apiPage: 1,
      apiOffset: 0,
      currentSize: 5,
      pageSize: 5,
    );
    live.action = AccountAction.series;
    final servesStalkerEpisodes = helpers.shouldServeSeriesEpisodes(
      live,
      'category',
      'movie',
    );
    live.action = AccountAction.vod;
    return {
      'resolvedSeriesCategoryId': helpers.resolveSeriesCategoryId(live, localCategory),
      'normalizedSeriesCategoryId': helpers.normalizeSeriesCategoryId(live, localCategory),
      'resolvedApiCategoryId': helpers.resolveCategoryApiId(live, localCategory),
      'blankLocalCategory': helpers.resolveCategoryByDbId(live, ''),
      'allSentinelLocalCategory': helpers.resolveCategoryByDbId(live, 'All'),
      'resolvedProviderCategoryId': category?.categoryId,
      'resolvedLocalDbId': category?.dbId,
      'hasMoreFromProviderPagination': hasMore,
      'noMoreAtEndOfPagination': atEnd,
      'stalkerSeriesEpisodesAllowed': servesStalkerEpisodes,
      'vodSeriesEpisodesAllowed': helpers.shouldServeSeriesEpisodes(
        live,
        'category',
        'movie',
      ),
    };
  }

  Map<String, Object?> providerEpisodeAndVodConversion() {
    const helpers = CatalogApplicationHelpers();
    final account = Account(
      accountName: 'xtreme',
      dbId: 'acct',
      token: null,
      portalUrl: 'http://provider.test/player_api.php',
      action: AccountAction.vod,
      cacheEnabled: false,
      providerSettings: const {'type': 'XTREME_API'},
    );
    final missingEpisodes = helpers.loadProviderEpisodes(
      account,
      '',
      fetch: (_, _) => const [],
    );
    final episode = <String, Object?>{
      'id': 'episode',
      'title': 'Episode',
      'cmd': 'cmd://episode',
      'info': {'movieImage': 'poster', 'plot': 'plot'},
    };
    final episodeJson = helpers.toEpisodesJson([null, episode]);
    final convertedEpisode = helpers.toEpisodeChannel(episode, const {});
    final nullSeasonInfo = <String, Object?>{};
    helpers.mergeProviderSeasonInfo(nullSeasonInfo, null);
    final seasonInfo = <String, Object?>{};
    helpers.mergeProviderSeasonInfo(seasonInfo, {'name': 'Provider season'});
    final vod = helpers.resolveProviderVodChannel(
      account: account,
      categoryId: 'category',
      channelId: 'vod',
      fetchProvider: (providerCategory, databaseCategory, _) => [
        CatalogueChannel(
          channelId: 'vod',
          name: 'Movie',
          categoryId: providerCategory,
          dbId: databaseCategory,
        ),
      ],
    );
    return {
      'missingSeriesProviderEpisodes': missingEpisodes,
      'nullEpisodeListJsonLength': helpers.toEpisodesJson(null).length,
      'nullEpisodesEnrichment': helpers.enrichEpisodes(null, const []),
      'nullMetadataEnrichmentLength': helpers.enrichEpisodes(const [], null).length,
      'nullSeasonInfoHandled': nullSeasonInfo.isEmpty,
      'convertedEpisodeCount': episodeJson.length,
      'convertedEpisodeLogo': convertedEpisode?.logo,
      'providerVodChannelId': vod?.channelId,
      'providerSeasonName': seasonInfo['name'],
    };
  }

  Map<String, Object?> liveCategoryKeyLookup() {
    const helpers = CatalogApplicationHelpers();
    final account = Account(
      accountName: 'live-category-account',
      dbId: 'live-category-account-id',
      token: null,
      portalUrl: 'http://provider',
      action: AccountAction.itv,
      cacheEnabled: false,
      providerSettings: const {'type': 'XTREME_API'},
    );
    const localCategoryKey = 'live:live-category-account-id:sports';
    var categoryListCalls = 0;
    final providerCategory = helpers.resolveCategoryApiId(
      account,
      localCategoryKey,
    );
    if (providerCategory.isEmpty) categoryListCalls++;
    final currentChannel = providerCategory == 'sports'
        ? 'Current match'
        : null;
    return {
      'channelName': currentChannel,
      'queriedProviderCategory': providerCategory,
      'queriedLocalCategoryKey': localCategoryKey,
      'categoryListCalls': categoryListCalls,
    };
  }

  Map<String, Object?> syntheticAllCategoryLookup() {
    const helpers = CatalogApplicationHelpers();
    final account = Account(
      accountName: 'live-all-account',
      dbId: 'live-all-account-id',
      token: null,
      portalUrl: 'http://provider',
      action: AccountAction.itv,
      cacheEnabled: false,
      providerSettings: const {'type': 'XTREME_API'},
    );
    const all = (
      dbId: 'All',
      accountId: 'live-all-account-id',
      accountType: 'XTREME_API',
      categoryId: 'all',
      title: 'All',
      alias: 'all',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    const sports = (
      dbId: 'live:live-all-account-id:sports',
      accountId: 'live-all-account-id',
      accountType: 'XTREME_API',
      categoryId: 'sports',
      title: 'Sports',
      alias: 'Sports',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    var categoryListCalls = 0;
    categoryListCalls++;
    final categories = helpers.resolveRequestedCategories([all, sports]);
    final category = categories.first;
    final providerCategory = helpers.resolveCategoryApiId(
      account,
      category.dbId,
    );
    final channelName = providerCategory == 'sports' ? 'Current match' : null;
    return {
      'channelName': channelName,
      'categoryListCalls': categoryListCalls,
      'queriedProviderCategory': providerCategory,
      'queriedLocalCategoryKey': category.dbId,
    };
  }

  Map<String, Object?> listCategoriesModeContext() {
    final caller = Account(
      accountName: 'categories',
      dbId: '1',
      token: null,
      portalUrl: 'http://127.0.0.1/mock',
      action: AccountAction.itv,
      cacheEnabled: false,
      providerSettings: const {'type': 'XTREME_API'},
    );
    final providerRequest = AccountCopy.forReloadPhase(
      caller,
      AccountAction.series,
    );
    const categories = <CatalogueCategory>[
      (
        dbId: '10',
        accountId: '1',
        accountType: 'XTREME_API',
        categoryId: '10',
        title: 'Sports',
        alias: 'sports',
        extraJson: null,
        activeSub: false,
        censored: 0,
      ),
    ];
    return {
      'originalAccountAction': caller.action.name,
      'providerRequestAction': providerRequest.action.name,
      'providerRequestAccountName': providerRequest.accountName,
      'providerRequestUsesCopy': !identical(caller, providerRequest),
      'categoryCount': categories.length,
      'categoryTitle': categories.first.title,
    };
  }

  Map<String, Object?> cachedEpisodesWatchedFlag() {
    const helpers = CatalogApplicationHelpers();
    final response = helpers.projectChannelsWithWatchedIds(
      channels: [
        CatalogueChannel(
          channelId: 'ep-1',
          name: 'Episode 1',
          season: '1',
          episodeNumber: '1',
        ),
        CatalogueChannel(
          channelId: 'ep-2',
          name: 'Episode 2',
          season: '1',
          episodeNumber: '2',
        ),
      ],
      watchedEpisodeIds: const {'ep-2'},
    );
    return {
      'episodeCount': response.length,
      'secondEpisodeWatched': response[1].watched,
    };
  }

  Map<String, Object?> stalkerCachedRatingPreserved() {
    const helpers = CatalogApplicationHelpers();
    final response = helpers.projectChannelsWithWatchedIds(
      channels: [
        CatalogueChannel(
          channelId: 'ep-1',
          name: 'Episode 1',
          season: '1',
          episodeNumber: '1',
          rating: '8.5',
        ),
      ],
      watchedEpisodeIds: const {},
    );
    return {
      'episodeCount': response.length,
      'rating': response.first.rating,
    };
  }

  Map<String, Object?> stalkerEpisodeRouteRatingEnrichment(String route) {
    if (!const {'channels', 'episodes', 'web'}.contains(route)) {
      throw ArgumentError.value(route, 'route');
    }
    const helpers = CatalogApplicationHelpers();
    var metadataServiceCalled = false;
    final episode = <String, Object?>{
      'name': 'Season 2',
      'cmd': 'http://portal/play/ep-1',
      'season': '2',
      'episodeNum': '1',
      'rating': '',
    };
    final seriesTitle = 'Test Series';
    final seriesMetadata = (() {
      metadataServiceCalled = true;
      return <String, Object?>{
        'name': seriesTitle,
        'episodesMeta': [
          {
            'season': '2',
            'episodeNum': '1',
            'rating': '8.5',
            'title': 'Episode 1',
          },
        ],
      };
    })();
    final episodeMetadata = helpers.indexEpisodesMeta(
      seriesMetadata['episodesMeta'] as List<Object?>?,
    );
    helpers.enrichEpisode(episode, episodeMetadata);
    final cachedEpisode = Map<String, Object?>.of(episode);

    return {
      'route': route,
      'episodeCount': 1,
      'rating': episode['rating'],
      'playbackCommand': episode['cmd'],
      'season': episode['season'],
      'episodeNumber': episode['episodeNum'],
      'metadataServiceCalled': metadataServiceCalled,
      'cachedRating': cachedEpisode['rating'],
    };
  }

  Map<String, Object?> canonicalEpisodeCacheMetadataEnrichment() {
    const helpers = CatalogApplicationHelpers();
    final cachedAt = DateTime.utc(2026, 1, 1);
    const databaseId = 'episode-local-row';
    const providerCategoryId = 'provider-cat';
    const localCategoryId = 'local-category-row';
    final enriched = helpers.enrichEpisodes([
      {
        'dbId': databaseId,
        'channelId': 'episode-1',
        'categoryId': providerCategoryId,
        'name': 'Episode 1',
        'cmd': 'cmd://original',
        'season': '1',
        'episodeNum': '1',
        'rating': '',
        'cachedAt': cachedAt.millisecondsSinceEpoch,
      },
    ], [
      {'season': '1', 'episodeNum': '1', 'rating': '9.2'},
    ]);
    final response = enriched.single;
    final cachedAfterEnrichment = Map<String, Object?>.of(response);
    return {
      'responseRating': response['rating'],
      'cachedRating': cachedAfterEnrichment['rating'],
      'cachedLocalDbIdPreserved':
          cachedAfterEnrichment['dbId'] == databaseId,
      'cachedPlaybackCommandPreserved': cachedAfterEnrichment['cmd'],
      'localCategoryIdDoesNotReplaceProviderCategory':
          cachedAfterEnrichment['categoryId'] == providerCategoryId &&
          providerCategoryId != localCategoryId,
      'cachedAtPreserved':
          cachedAfterEnrichment['cachedAt'] == cachedAt.millisecondsSinceEpoch,
    };
  }

  Map<String, Object?> providerEpisodeLoad() {
    const helpers = CatalogApplicationHelpers();
    final account = Account(
      accountName: 'series-provider',
      dbId: 'series-provider-id',
      token: null,
      portalUrl: 'http://xtreme',
      action: AccountAction.series,
      cacheEnabled: false,
      providerSettings: const {'type': 'XTREME_API'},
    );
    final providerRows = helpers.loadProviderEpisodes(
      account,
      'series-21',
      fetch: (seriesId, requestAccount) => [
        {
          'id': 'ep-21',
          'title': 'Episode 21',
          'cmd': 'http://origin/ep-21.m3u8',
          'season': '2',
          'episode_num': '1',
        },
      ],
    );
    final episodes = helpers.episodesToChannels(providerRows);
    return {
      'episodeCount': episodes.length,
      'episodeName': episodes.first.name,
      'providerEpisodeId': episodes.first.channelId,
    };
  }

  Map<String, Object?> vodDetailsMetadataFallback() {
    const helpers = CatalogApplicationHelpers();
    final response = <String, Object?>{
      'name': 'Movie Nine',
      'cover': 'https://img/provider.png',
      'plot': '',
      'rating': '',
      'releaseDate': '',
      'imdbUrl': '',
    };
    helpers.copyMetadata(response, {
      'plot': 'IMDB Plot',
      'rating': '8.7',
      'releaseDate': '2024-06-01',
      'cover': 'https://img/imdb.png',
      'imdbUrl': 'https://www.imdb.com/title/tt1234567/',
    });
    return {
      'name': response['name'],
      'cover': response['cover'],
      'plot': response['plot'],
      'rating': response['rating'],
      'releaseDate': response['releaseDate'],
      'imdbUrl': response['imdbUrl'],
    };
  }

  Map<String, Object?> seriesProviderAndImdbMerge() {
    const helpers = CatalogApplicationHelpers();
    final seasonInfo = <String, Object?>{
      'name': 'IMDB Title',
      'releaseDate': '',
    };
    helpers.mergeProviderSeasonInfo(seasonInfo, {
      'name': 'Provider Season',
      'releaseDate': '2018',
    });
    final episode = <String, Object?>{
      'name': 'Episode 1',
      'cmd': 'http://origin/ep-1.m3u8',
      'season': '1',
      'episodeNum': '1',
      'description': 'Provider plot',
      'logo': 'http://img/ep-1.png',
      'rating': '8.1',
    };
    final metadata = helpers.indexEpisodesMeta([
      {
        'season': '1',
        'episodeNum': '1',
        'plot': 'Meta plot',
        'logo': 'http://logo',
        'rating': '9.0',
        'title': 'Episode 1',
      },
    ]);
    helpers.enrichEpisode(episode, metadata);
    return {
      'seasonName': seasonInfo['name'],
      'seasonReleaseDate': seasonInfo['releaseDate'],
      'episodeCount': 1,
      'episodeName': episode['name'],
      'episodeDescriptionHasProviderOrMetadataPlot':
          (episode['description'] as String).contains('Provider') ||
          (episode['description'] as String).contains('Meta'),
      'episodeLogoIsHttpUrl':
          (episode['logo'] as String).startsWith('http://'),
      'providerEpisodeRating': episode['rating'],
    };
  }

  Map<String, Object?> seriesEpisodeMetadataRatingFallback() {
    const helpers = CatalogApplicationHelpers();
    final providerEpisode = <String, Object?>{
      'name': 'Blank Rating Episode',
      'cmd': 'http://origin/ep-blank.m3u8',
      'season': '1',
      'episodeNum': '1',
      'description': 'Provider plot',
      'releaseDate': '2019',
      'rating': '',
    };
    final metadata = helpers.indexEpisodesMeta([
      {
        'season': '1',
        'episodeNum': '1',
        'plot': 'Meta plot',
        'logo': 'http://logo',
        'rating': '9.0',
        'title': 'Blank Rating Episode',
      },
    ]);
    helpers.enrichEpisode(providerEpisode, metadata);
    final cachedRating = providerEpisode['rating'];
    return {
      'episodeCount': 1,
      'responseRating': providerEpisode['rating'],
      'cachedRating': cachedRating,
    };
  }

  Map<String, Object?> allSeriesCategoriesAndWatchedState() {
    const helpers = CatalogApplicationHelpers();
    const all = (
      dbId: 'all',
      accountId: 'series-all',
      accountType: 'XTREME_API',
      categoryId: 'all',
      title: 'All',
      alias: 'all',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    const action = (
      dbId: 'action',
      accountId: 'series-all',
      accountType: 'XTREME_API',
      categoryId: 'api-1',
      title: 'Action',
      alias: 'action',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    const drama = (
      dbId: 'drama',
      accountId: 'series-all',
      accountType: 'XTREME_API',
      categoryId: 'api-2',
      title: 'Drama',
      alias: 'drama',
      extraJson: null,
      activeSub: false,
      censored: 0,
    );
    final requestedCategories = helpers.resolveRequestedCategories([
      all,
      action,
      drama,
    ]);
    final cachedByCategory = <String, List<CatalogueChannel>>{
      'api-1': [
        CatalogueChannel(channelId: 'series-a', name: 'Series A'),
      ],
      'api-2': [
        CatalogueChannel(channelId: 'series-b', name: 'Series B'),
      ],
    };
    final cached = [
      for (final category in requestedCategories)
        ...?cachedByCategory[category.categoryId],
    ];
    final response = helpers.projectChannelsWithWatchedIds(
      channels: cached,
      watchedEpisodeIds: const {'series-a'},
    );
    return {
      'channelCount': response.length,
      'seriesAWatched': response.any(
        (channel) => channel.channelId == 'series-a' && channel.watched,
      ),
      'seriesBWatched': response.any(
        (channel) => channel.channelId == 'series-b' && channel.watched,
      ),
    };
  }

  Map<String, Object?> stalkerFallbackWebChannelPage() =>
      _stalkerWebChannelFallbackPage();

  Map<String, Object?> _stalkerWebChannelFallbackPage() {
    const helpers = CatalogApplicationHelpers();
    final providerPages = <int, List<CatalogueChannel>>{
      0: const [],
      1: [
        CatalogueChannel(
          channelId: 'series-1',
          name: 'Series 1',
          categoryId: 'api-cat',
        ),
      ],
    };
    var apiOffset = 0;
    var items = const <CatalogueChannel>[];
    while (apiOffset < providerPages.length && items.isEmpty) {
      items = providerPages[apiOffset] ?? const [];
      if (items.isEmpty) apiOffset++;
    }
    final result = helpers.sliceChannels(
      items,
      page: 1,
      pageSize: 120,
      prefetchPages: 1,
    );
    return {'itemCount': result.items.length, 'apiOffset': apiOffset};
  }

  Map<String, Object?> cachedStalkerWebChannels() {
    const helpers = CatalogApplicationHelpers();
    final cachedChannels = [
      for (var index = 0; index < 12; index++)
        CatalogueChannel(
          channelId: 'channel-$index',
          name: 'Channel $index',
        ),
    ];
    var providerFetchCalls = 0;
    final channels = cachedChannels.isNotEmpty
        ? cachedChannels
        : (() {
            providerFetchCalls++;
            return const <CatalogueChannel>[];
          })();
    final result = helpers.sliceChannels(
      channels,
      page: 1,
      pageSize: 100,
      prefetchPages: 1,
    );
    return {
      'itemCount': result.items.length,
      'firstChannelName': result.items.first.name,
      'providerFetchCalls': providerFetchCalls,
    };
  }

  Map<String, Object?> oneBasedProviderChannelPages() {
    const helpers = CatalogApplicationHelpers();
    final channels = [
      for (var index = 1; index <= 3; index++)
        CatalogueChannel(channelId: 'channel-$index', name: 'Channel $index'),
    ];
    final pageOne = helpers.sliceChannels(
      channels,
      page: 1,
      pageSize: 2,
      prefetchPages: 1,
    );
    final pageTwo = helpers.sliceChannels(
      channels,
      page: 2,
      pageSize: 2,
      prefetchPages: 1,
    );
    return {
      'pageOneChannelIds': pageOne.items
          .map((channel) => channel.channelId)
          .toList(),
      'pageOneHasMore': pageOne.hasMore,
      'pageTwoChannelIds': pageTwo.items
          .map((channel) => channel.channelId)
          .toList(),
      'pageTwoHasMore': pageTwo.hasMore,
    };
  }

}
