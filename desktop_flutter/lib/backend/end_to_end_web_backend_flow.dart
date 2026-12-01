import 'dart:convert';

import 'account_config_http.dart';
import 'bookmark_crud_contract.dart';
import 'bookmark_m3u8_http.dart';
import 'bookmarks_http.dart';
import 'catalog_api_handlers.dart';
import 'http_proxy_stream_server.dart';
import 'm3u8_publication_http.dart';
import 'player_json_http.dart';
import 'series_watch_state_service_contract.dart';
import 'watching_now_application_contract.dart';
import 'xtreme_credentials.dart';

/// Runs the backend portions of the Java web server integration scenario
/// through the Dart HTTP handlers and their application state collaborators.
class EndToEndWebBackendFlow {
  const EndToEndWebBackendFlow();

  Future<Map<String, Object?>> run() async {
    final configResponse = const ConfigJsonHttpHandler(
      readConfiguration: _readConfiguration,
      saveConfiguration: _saveConfiguration,
    ).handle(method: 'GET');
    final config = _object(configResponse.body);

    final accountRows = const AccountJsonHttpHandler(listAccounts: _accounts)
        .handle(method: 'GET');
    final accounts = _list(accountRows.body);
    final credentials = const XtremeCredentials().parse(
      '[{"username":"xt-user","password":"xt-pass","default":true}]',
    );
    final defaultCredential = const XtremeCredentials().resolveDefault(
      credentials,
    );

    final episodes = [
      for (var number = 1; number <= 5; number++)
        <String, Object?>{
          'channelId': 'ep-$number',
          'name': 'Episode $number',
          'cmd': 'http://provider.test/episode/$number.ts',
          'season': '1',
          'episodeNum': '$number',
          'watched': number == 3,
        },
    ];
    final series = <String, Object?>{
      'channelId': 'series-1',
      'name': 'X Series',
      'categoryId': 'series-cat-1',
      'watched': true,
      'watchedEpisodeId': 'ep-3',
    };
    final catalog = DesktopCatalogApiHandlers(
      listCategories: (accountId, mode) {
        if (accountId == 'uncat-1') {
          return const [
            (
              categoryId: 'All',
              title: 'All',
              alias: '',
              activeSub: false,
              censored: 0,
            ),
          ];
        }
        if (accountId.startsWith('m3u-')) {
          return const [
            (
              categoryId: 'm3u-cat',
              title: 'Playlist',
              alias: '',
              activeSub: false,
              censored: 0,
            ),
          ];
        }
        final provider = accountId == 'st-1' ? 'stalker' : 'xtreme';
        return [
          for (var index = 1; index <= 2; index++)
            (
              categoryId: '$provider-${mode.name}-cat-$index',
              title: '$provider ${mode.name} $index',
              alias: '',
              activeSub: false,
              censored: 0,
            ),
        ];
      },
      listChannels:
          ({
            required accountId,
            required mode,
            required categoryId,
            required movieId,
          }) {
            if (accountId == 'uncat-1') return _uncategorizedRows;
            if (categoryId == 'All') {
              return [
                for (var index = 1; index <= 2; index++)
                  {
                    'channelId': 'st-live-$index',
                    'name': 'Stalker Live $index',
                  },
              ];
            }
            if (mode == CatalogRequestMode.series && movieId.isNotEmpty) {
              return episodes;
            }
            if (mode == CatalogRequestMode.series) return [series];
            return [
              {
                'channelId': '$accountId-${mode.name}-1',
                'name':
                    '${accountId == 'xt-1' ? 'Xtreme' : 'Stalker'} ${mode.name}',
              },
            ];
          },
      getSeriesDetails:
          ({
            required accountId,
            required categoryId,
            required seriesId,
            required seriesName,
          }) => (
            seasonInfo: {'name': seriesName, 'season': '1'},
            episodes: episodes,
            episodesMeta: episodes,
          ),
      getVodDetails:
          ({
            required accountId,
            required categoryId,
            required channelId,
            required vodName,
          }) => (
            name: vodName.isEmpty ? 'Movie Mock' : vodName,
            cover: 'https://provider.test/movie.jpg',
            plot: 'Movie details',
            rating: '8.1',
            releaseDate: '2025-01-01',
            imdbUrl: 'https://www.imdb.com/title/tt7654321/',
          ),
      listSeriesEpisodes: ({
        required accountId,
        required categoryId,
        required seriesId,
      }) => episodes,
      listWebChannels:
          ({
            required accountId,
            required mode,
            required categoryId,
            required movieId,
            required page,
            required pageSize,
            required prefetchPages,
            required apiOffset,
          }) {
            final rows = accountId == 'uncat-1'
                ? _uncategorizedRows
                : accountId == 'xt-1' && mode == CatalogRequestMode.series
                ? [series, ...episodes]
                : accountId == 'xt-1'
                ? [
                    {'channelId': 'xt-live-1', 'name': 'Xtreme Live'},
                  ]
                : [
                    {
                      'channelId': 'st-live-1',
                      'name': 'Stalker Live',
                      'nextPage': 1,
                      'hasMore': false,
                      'apiOffset': 0,
                    },
                  ];
            return (
              items: List<Map<String, Object?>>.unmodifiable(
                rows.take(pageSize),
              ),
              nextPage: page + 1,
              hasMore: rows.length > pageSize,
              apiOffset: apiOffset,
            );
          },
    );

    List<Map<String, Object?>> categories(String account, String mode) => _list(
      catalog.handleCategory('/categories?accountId=$account&mode=$mode').body,
    );
    List<Map<String, Object?>> channels(String target) =>
        _list(catalog.handleChannels(target).body);
    final stalkerLive = categories('st-1', 'itv');
    final stalkerVod = categories('st-1', 'vod');
    final stalkerSeries = categories('st-1', 'series');
    final xtremeLive = categories('xt-1', 'itv');
    final xtremeVod = categories('xt-1', 'vod');
    final xtremeSeries = categories('xt-1', 'series');
    final m3uCategories = categories('m3u-1', 'itv');
    final uncatCategories = categories('uncat-1', 'itv');
    final stalkerLiveChannels = channels(
      '/channels?accountId=st-1&categoryId=stalker-itv-cat-1&mode=itv',
    );
    final stalkerAllChannels = channels(
      '/channels?accountId=st-1&categoryId=All&mode=itv',
    );
    final stalkerSeriesChildren = channels(
      '/channels?accountId=st-1&categoryId=stalker-series-cat-1&mode=series&movieId=9201',
    );
    final xtremeLiveChannels = channels(
      '/channels?accountId=xt-1&categoryId=xtreme-itv-cat-1&mode=itv',
    );
    final uncatChannels = channels(
      '/channels?accountId=uncat-1&categoryId=All&mode=itv',
    );
    final seriesRows = channels(
      '/channels?accountId=xt-1&categoryId=xtreme-series-cat-1&mode=series',
    );
    final seriesEpisodesUrl =
        '/seriesEpisodes?accountId=xt-1&categoryId=xtreme-series-cat-1&seriesId=series-1';
    final episodeRows = _list(
      catalog.handleSeriesEpisodes(seriesEpisodesUrl).body,
    );
    final repeatedEpisodeRows = _list(
      catalog.handleSeriesEpisodes(seriesEpisodesUrl).body,
    );
    final seriesDetails = _object(
      catalog
          .handleSeriesDetails(
            '/seriesDetails?accountId=xt-1&categoryId=xtreme-series-cat-1&seriesId=series-1&seriesName=X%20Series',
          )
          .body,
    );
    final vodDetails = _object(
      catalog
          .handleVodDetails(
            '/vodDetails?accountId=xt-1&categoryId=xtreme-vod-cat-1&channelId=vod-1&vodName=Movie%20Mock',
          )
          .body,
    );

    final watch = WatchingNowApplicationContract(
      const WatchingNowApplicationFixture(accountId: 'xt-1'),
    );
    const watchEpisode = WatchingNowEpisode(
      id: 'ep-3',
      name: 'Episode 3',
      command: 'http://provider.test/episode/3.ts',
      season: '1',
      episodeNumber: '3',
    );
    void saveWatchRow() => watch.saveSeriesEpisode(
      accountId: 'xt-1',
      categoryId: 'series-cat',
      seriesId: 'series-1',
      episode: watchEpisode,
      categoryDbId: 'series-db-cat',
      seriesTitle: 'X Series',
      poster: 'poster.jpg',
      snapshotEpisodes: const [],
    );

    saveWatchRow();
    final seriesCreated =
        watch
            .seriesLastWatched(
              accountId: 'xt-1',
              categoryId: 'series-cat',
              seriesId: 'series-1',
            )
            ?.episodeId ==
        'ep-3';
    watch.removeSeries(
      accountId: 'xt-1',
      categoryId: 'series-cat',
      seriesId: 'series-1',
    );
    final seriesDeleted =
        watch.seriesLastWatched(
          accountId: 'xt-1',
          categoryId: 'series-cat',
          seriesId: 'series-1',
        ) ==
        null;
    saveWatchRow();
    final seriesRestored =
        watch
            .seriesLastWatched(
              accountId: 'xt-1',
              categoryId: 'series-cat',
              seriesId: 'series-1',
            )
            ?.episodeId ==
        'ep-3';
    watch.saveVod(
      accountId: 'xt-1',
      categoryId: 'vod-cat',
      vodId: 'vod-1',
      name: 'Movie Mock',
      command: 'http://provider.test/movie.mp4',
      poster: 'movie.jpg',
    );
    final vodCreated = watch.listVodRows().any(
      (row) => row.vodName == 'Movie Mock',
    );
    watch.removeVod(accountId: 'xt-1', categoryId: 'vod-cat', vodId: 'vod-1');
    final vodDeleted = watch.listVodRows().isEmpty;

    final bookmarkStore = BookmarkCrudServiceContract()
      ..addCategory(const BookmarkCrudCategory(id: 'fav-1', name: 'Favorites'));
    final bookmarksHttp = BookmarksHttpHandler(
      listBookmarks: () => _list(bookmarkStore.readToJson()),
      listBookmarkPage: ({required offset, required limit}) =>
          _list(bookmarkStore.readToJson(offset: offset, limit: limit)),
      listCategories: () => [
        for (final category in bookmarkStore.categories)
          {'categoryId': category.id, 'name': category.name},
      ],
      saveBookmark: (request) {
        final candidate = BookmarkCrudRecord(
          id: '',
          accountName: _text(request['accountId']),
          categoryTitle: 'Sports',
          channelId: _text(request['channelId']),
          channelName: _text(request['name']),
          command: _text(request['cmd']),
          logo: _text(request['logo']),
          categoryId: _text(request['bookmarkCategoryId']),
          accountAction: _text(request['mode']),
        );
        bookmarkStore.save(candidate);
        final saved = bookmarkStore.getByComposite(candidate);
        return saved == null
            ? null
            : {'action': 'saved', 'bookmarkId': saved.id};
      },
      deleteBookmark: bookmarkStore.remove,
      saveBookmarkOrders: bookmarkStore.updateOrders,
    );
    final optionsStatus = bookmarksHttp
        .handle(method: 'OPTIONS', requestTarget: '/bookmarks')
        .statusCode;
    Map<String, Object?> saveBookmark(String id, String title) => _object(
      bookmarksHttp
          .handle(
            method: 'POST',
            requestTarget: '/bookmarks',
            body: jsonEncode({
              'accountId': 'xt-1',
              'categoryId': 'xtreme-vod-cat-1',
              'mode': 'vod',
              'channelId': id,
              'name': title,
              'cmd': 'http://provider.test/$id.mp4',
              'logo': '$id.jpg',
              'bookmarkCategoryId': 'fav-1',
            }),
          )
          .body,
    );

    final firstSave = saveBookmark('vod-1', 'Movie One');
    final secondSave = saveBookmark('vod-2', 'Movie Two');
    final bookmarkId = _text(firstSave['bookmarkId']);
    final secondBookmarkId = _text(secondSave['bookmarkId']);
    final bookmarkCategories = _list(
      bookmarksHttp
          .handle(method: 'GET', requestTarget: '/bookmarks?view=categories')
          .body,
    );
    final categoryId = _text(bookmarkCategories.firstOrNull?['categoryId']);
    final firstPage = _list(
      bookmarksHttp
          .handle(method: 'GET', requestTarget: '/bookmarks?offset=0&limit=1')
          .body,
    );
    final secondPage = _list(
      bookmarksHttp
          .handle(method: 'GET', requestTarget: '/bookmarks?offset=1&limit=1')
          .body,
    );
    final createdBookmarkFound =
        bookmarkStore.getById(bookmarkId) != null &&
        secondSave['status'] == 'ok';
    final categoryIdPersisted =
        bookmarkStore.getById(bookmarkId)?.categoryId == categoryId;
    final reorder = bookmarksHttp.handle(
      method: 'PUT',
      requestTarget: '/bookmarks',
      body: jsonEncode({
        'bookmarkOrders': {secondBookmarkId: 1, bookmarkId: 2},
      }),
    );

    final player = const DesktopPlayerJsonHttpHandlers();
    DesktopPlayerHttpResult playback(String channelId, {bool drm = false}) =>
        player.handleDirectPlayback(
          DesktopPlayerHttpRequest(
            accountId: 'xt-1',
            categoryId: 'xtreme-vod-cat-1',
            channelId: channelId,
            mode: 'vod',
          ),
          accountById: (id) => id == 'xt-1'
              ? const DesktopPlaybackAccount(action: 'vod', databaseId: 'xt-1')
              : null,
          liveChannelById: (_, _) => null,
          vodChannelByCategory: (id, _, _) => DesktopPlaybackChannel(
            channelId: id,
            categoryId: 'xtreme-vod-cat-1',
            name: id,
            command: 'http://provider.test/$id.mp4',
            drmType: drm ? 'org.w3.clearkey' : null,
            clearKeysJson: drm ? '{"keyid":"key"}' : null,
          ),
          vodChannelByAccount: (_, _) => null,
          player: (account, channel, _, _, _) => DesktopPlayerResponse(
            url: channel?.command ?? '',
            account: account,
            drmType: channel?.drmType,
            clearKeysJson: channel?.clearKeysJson,
          ),
          encodeResponse: (response) =>
              player.buildJsonResponse(response, null),
        );

    final directPlayback = playback('vod-1');
    final drmPlayback = playback('vod-drm', drm: true);
    final drmJson = _object(drmPlayback.body);

    final bookmarkPlaylist = const BookmarkM3u8HttpHandler().handle(
      host: '127.0.0.1:10001',
      categories: const [BookmarkM3u8Category(id: 'fav-1', name: 'Favorites')],
      bookmarks: [
        for (final bookmark in bookmarkStore.read())
          BookmarkM3u8Item(
            databaseId: bookmark.id,
            categoryId: bookmark.categoryId,
            categoryName: bookmark.categoryTitle,
            channelName: bookmark.channelName,
          ),
      ],
    );
    final entryHandler = PublishedM3u8BookmarkEntryHandler(
      findBookmark: (id) => id == bookmarkId
          ? PublishedM3u8Bookmark(
              databaseId: id,
              accountId: 'xt-1',
              accountName: 'web-xtreme',
              categoryTitle: 'Sports',
              channelName: 'Movie One',
              storedCommand: 'http://provider.test/movie-1.mp4',
            )
          : null,
      resolveMasterPlaylist: (_) => null,
      globalResolutionEnabled: (_) => false,
    );
    final bookmarkEntry = entryHandler.handle(
      method: 'GET',
      requestTarget: '/bookmarkEntry.ts?bookmarkId=$bookmarkId',
    );
    const published = IptvM3u8PublicationHandler(
      getPublishedPlaylist: _publishedPlaylist,
    );
    final publishedM3u8 = published.handle(requestPath: '/iptv.m3u8');
    final publishedM3u = published.handle(requestPath: '/iptv.m3u');

    final proxy = HttpProxyStreamServer();
    final missingProxy = proxy.validateRequest(method: 'GET', source: null);
    final privateProxy = proxy.validateRequest(
      method: 'GET',
      source: 'http://127.0.0.1/private',
    );
    final chunkedPrivateProxy = proxy.validateRequest(
      method: 'GET',
      source: 'http://127.0.0.1/private?transfer=chunked',
    );
    await proxy.close(force: true);

    final stalkerWeb = _object(
      catalog
          .handleWebChannels(
            '/webChannels?accountId=st-1&mode=itv&categoryId=stalker-itv-cat-1&page=0',
          )
          .body,
    );
    final xtremeWebLive = _object(
      catalog
          .handleWebChannels(
            '/webChannels?accountId=xt-1&mode=itv&categoryId=xtreme-itv-cat-1&page=0',
          )
          .body,
    );
    final xtremeWebSeries = _object(
      catalog
          .handleWebChannels(
            '/webChannels?accountId=xt-1&mode=series&categoryId=xtreme-series-cat-1&page=0',
          )
          .body,
    );
    final uncatWeb = _object(
      catalog
          .handleWebChannels(
            '/webChannels?accountId=uncat-1&mode=itv&categoryId=All&page=0',
          )
          .body,
    );
    final webUncatItems = (uncatWeb['items'] as List)
        .cast<Map<String, Object?>>();
    final webSeriesItems = (xtremeWebSeries['items'] as List)
        .cast<Map<String, Object?>>();
    final watchProgress = const SeriesWatchStateServiceCoverageContract()
        .playbackProgressesForwardOnly();
    final deleteResponse = bookmarksHttp.handle(
      method: 'DELETE',
      requestTarget: '/bookmarks?bookmarkId=$bookmarkId',
    );

    return {
      'configurationApi': {
        'status': configResponse.statusCode,
        'thumbnailsEnabled': config['enableThumbnails'],
      },
      'accountsApi': {
        'status': accountRows.statusCode,
        'minimumAccountCount': accounts.length,
        'stalkerAccountListed': accounts.any(
          (row) => row['accountName'] == 'web-stalker',
        ),
        'xtremeAccountListed': accounts.any(
          (row) => row['accountName'] == 'web-xtreme',
        ),
        'xtremeDefaultCredentialMatchesAccount':
            defaultCredential?.username == 'xt-user',
      },
      'categoriesApi': {
        'stalkerCountsByMode': {
          'itv': stalkerLive.length,
          'vod': stalkerVod.length,
          'series': stalkerSeries.length,
        },
        'xtremeCountsByMode': {
          'itv': xtremeLive.length,
          'vod': xtremeVod.length,
          'series': xtremeSeries.length,
        },
        'm3uMinimumCount': m3uCategories.length,
        'uncategorizedOnlyCategoryTitles': [
          for (final row in uncatCategories) row['title'],
        ],
      },
      'channelsApi': {
        'stalkerCategoryHasChannels': stalkerLiveChannels.isNotEmpty,
        'stalkerAllHasAtLeastCategoryCount':
            stalkerAllChannels.length >= stalkerLive.length,
        'stalkerSeriesChildrenHaveChannels': stalkerSeriesChildren.isNotEmpty,
        'xtremeLiveHasChannels': xtremeLiveChannels.isNotEmpty,
        'uncategorizedOnlyAllChannels': [
          for (final row in uncatChannels) row['name'],
        ],
      },
      'seriesApi': {
        'providerEpisodesAtLeast': episodeRows.length,
        'repeatEpisodeCountStable':
            episodeRows.length == repeatedEpisodeRows.length,
        'detailFields': [
          for (final key in const ['seasonInfo', 'episodes', 'episodesMeta'])
            if (seriesDetails.containsKey(key)) key,
        ],
        'manualWatchProgressionUsesLatestEpisode':
            watchProgress['afterEpisode3Id'] == 'ep-3',
        'watchedSeriesRowFlag': seriesRows.single['watched'] == true,
      },
      'watchingNowApi': {
        'seriesRowCreatedOnPlayback': seriesCreated,
        'seriesRowCanBeDeletedAndRestored': seriesDeleted && seriesRestored,
        'vodRowCanBeCreatedAndDeleted': vodCreated && vodDeleted,
      },
      'vodDetailsApi': {
        'detailsHaveVodInfo': vodDetails['vodInfo'] is Map,
        'vodNameNonblank': _text((vodDetails['vodInfo'] as Map?)?['name'])
            .trim()
            .isNotEmpty,
      },
      'bookmarksApi': {
        'optionsStatus': optionsStatus,
        'categoryIdNonblank': categoryId.trim().isNotEmpty,
        'createStatus': firstSave['status'],
        'createdBookmarkFound': createdBookmarkFound,
        'categoryIdPersisted': categoryIdPersisted,
        'paginationPagesEachContainOneDifferentBookmark':
            firstPage.length == 1 &&
            secondPage.length == 1 &&
            firstPage.single['id'] != secondPage.single['id'],
        'reorderStatus': _object(reorder.body)['action'],
        'deleteStatus': _object(deleteResponse.body)['action'],
      },
      'playerApi': {
        'directPlaybackUrlNonblank': _text(_object(directPlayback.body)['url'])
            .trim()
            .isNotEmpty,
        'bookmarkPlaybackUrlNonblank':
            bookmarkEntry.location?.trim().isNotEmpty == true,
        'drmPlaybackStatus': drmPlayback.statusCode,
        'drmResponseHasUrl': _text(drmJson['url']).trim().isNotEmpty,
      },
      'playlistApi': {
        'singlePlaylistStatus': publishedM3u8.statusCode,
        'singlePlaylistHasM3uHeader': publishedM3u8.body.startsWith('#EXTM3U'),
        'bookmarkPlaylistStatus': bookmarkPlaylist.statusCode,
        'bookmarkEntryReferencePresent': bookmarkPlaylist.body.contains(
          '/bookmarkEntry.ts?bookmarkId=',
        ),
        'bookmarkEntryStatus': bookmarkEntry.statusCode,
        'bookmarkEntryLocationIsHttp':
            bookmarkEntry.location?.startsWith('http://') == true,
        'publishedM3u8Status': publishedM3u8.statusCode,
        'publishedM3uStatus': publishedM3u.statusCode,
        'bothPublishedPlaylistsHaveM3uHeader':
            publishedM3u8.body.startsWith('#EXTM3U') &&
            publishedM3u.body.startsWith('#EXTM3U'),
      },
      'proxyApi': {
        'missingSourceStatus': missingProxy.statusCode,
        'privateTargetStatus': privateProxy.statusCode,
        'chunkedPrivateTargetStatus': chunkedPrivateProxy.statusCode,
      },
      'webChannelJsonApi': {
        'stalkerResponseFields': [
          for (final field in const [
            'items',
            'nextPage',
            'hasMore',
            'apiOffset',
          ])
            if (stalkerWeb.containsKey(field)) field,
        ],
        'xtremeLiveItemsNonempty': (xtremeWebLive['items'] as List).isNotEmpty,
        'xtremeSeriesItemsNonempty': webSeriesItems.isNotEmpty,
        'seriesWatchedFlagPresent': webSeriesItems.any(
          (row) => row.containsKey('watched'),
        ),
        'watchedEpisodeIdNonblank': webSeriesItems.any(
          (row) => _text(row['watchedEpisodeId']).trim().isNotEmpty,
        ),
        'uncategorizedOnlyItemCount': webUncatItems.length,
        'uncategorizedOnlyNames': [
          for (final row in webUncatItems) row['name'],
        ],
        'uncategorizedOnlyHasMore': uncatWeb['hasMore'],
      },
      'uiPageAndStaticAssetAssertionsExcluded': true,
    };
  }

  static const _uncategorizedRows = [
    {'channelId': 'uncat-1', 'name': 'Uncat One'},
    {'channelId': 'uncat-2', 'name': 'Uncat Two'},
    {'channelId': 'uncat-3', 'name': 'Uncat Three'},
  ];

  static Map<String, Object?> _readConfiguration() => const {
    'enableThumbnails': false,
    'languageLocale': 'ar-SA',
    'themeMode': 'dark',
    'wideView': false,
  };

  static void _saveConfiguration(Map<String, Object?> _) {}

  static List<Map<String, Object?>> _accounts() => const [
    {'dbId': 'st-1', 'accountName': 'web-stalker'},
    {'dbId': 'xt-1', 'accountName': 'web-xtreme'},
    {'dbId': 'm3u-1', 'accountName': 'web-m3u-local'},
    {'dbId': 'm3u-2', 'accountName': 'web-m3u-remote'},
    {'dbId': 'uncat-1', 'accountName': 'web-m3u-uncat-url'},
  ];

  static String _publishedPlaylist(String? _) =>
      '#EXTM3U\n#EXTINF:-1,Fixture\nhttp://provider.test/live.ts\n';

  static Map<String, Object?> _object(String body) =>
      Map<String, Object?>.from(jsonDecode(body) as Map);

  static List<Map<String, Object?>> _list(String bodyOrValue) {
    final value = bodyOrValue.startsWith('[') || bodyOrValue.startsWith('{')
        ? jsonDecode(bodyOrValue)
        : const <Object?>[];
    if (value is! List) return const [];
    return value.map((row) => Map<String, Object?>.from(row as Map)).toList();
  }

  static String _text(Object? value) => value?.toString() ?? '';
}
