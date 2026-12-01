import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:http/http.dart' as http;

import 'desktop_api_account_shelf_handler.dart';
import 'account_media_context.dart';
import 'desktop_api_catalog_shelf_handler.dart';
import 'desktop_api_publication_shelf_handler.dart';
import 'desktop_api_security.dart';
import 'desktop_api_settings_shelf_handler.dart';
import 'desktop_api_bookmark_categories_handler.dart';
import 'desktop_api_bookmarks_handler.dart';
import 'desktop_api_recent_bookmarks_handler.dart';
import 'sqlite_desktop_bookmark_store.dart';
import 'sqlite_recent_bookmark_store.dart';
import 'desktop_api_gateway_http.dart';
import 'sqlite_bookmark_category_store.dart';
import 'account_config_http.dart';
import 'bookmark_m3u8_http.dart';
import 'config_json_shelf_handler.dart';
import 'desktop_lan_access_service.dart';
import 'desktop_lan_access_shelf_handler.dart';
import 'desktop_backend_database.dart';
import 'desktop_backend_shelf_router.dart';
import 'desktop_server_control_shelf_handler.dart';
import 'desktop_server_control_service.dart';
import 'http_proxy_stream_server.dart';
import 'http_proxy_stream_shelf_handler.dart';
import 'iptv_m3u8_shelf_handler.dart';
import 'm3u8_playlist_http.dart';
import 'm3u8_playlist_shelf_handler.dart';
import 'm3u8_publication_http.dart';
import 'm3u8_publication_service.dart';
import 'published_m3u8_shelf_handler.dart';
import 'playback_playlist_application_contract.dart';
import 'desktop_shelf_server.dart';
import 'local_https_certificate_store.dart';
import 'lan_access_policy.dart';
import 'server_addressing.dart';
import 'sqlite_desktop_api_account_store.dart';
import 'sqlite_desktop_api_catalog_store.dart';
import 'sqlite_desktop_publication_store.dart';
import 'sqlite_database.dart';
import 'sqlite_desktop_api_settings_store.dart';
import 'static_asset_http.dart';
import 'watching_now_json.dart';
import 'watching_now_http.dart';
import 'watching_now_action.dart';
import 'desktop_api_dtos.dart';
import 'watching_now_series_resolver.dart' as watching_resolver;
import 'watching_now_vod_http.dart';
import 'bookmarks_http.dart';
import 'bookmark_resolver.dart';
import 'desktop_remote_sync_runtime_service.dart';
import 'desktop_epg_runtime_service.dart';
import 'desktop_filter_lock_shelf_handler.dart';
import 'desktop_api_cache_clear_shelf_handler.dart';
import 'desktop_backup_shelf_handler.dart';
import 'desktop_api_diagnostics_shelf_handler.dart';
import 'desktop_api_account_import_shelf_handler.dart';
import 'desktop_api_mac_verification_shelf_handler.dart';
import 'desktop_cache_reload_job_manager.dart';
import 'desktop_cache_reload_shelf_handler.dart';
import 'desktop_m3u_cache_reload_service.dart';
import 'desktop_provider_cache_reload_adapter.dart';
import 'desktop_xtreme_cache_reload_service.dart';
import 'desktop_stalker_cache_reload_service.dart';
import 'desktop_xtreme_uncached_category_service.dart';
import 'category_resolver.dart';
import 'sqlite_filter_lock_store.dart';
import 'filter_lock_service.dart';
import 'desktop_binge_watch_runtime_service.dart';
import 'desktop_player_runtime_service.dart';
import 'desktop_stalker_player_service.dart';
import 'provider_playback_proxy.dart';
import 'stalker_mac_verification_service.dart';
import 'catalogue_models.dart';
import 'playback_selection_store.dart';
import 'watching_now_episodes_service.dart';
import 'watching_now_series_api.dart';
import 'desktop_watching_now_episode_reload_service.dart';
import 'async_imdb_metadata_lookup_service.dart';
import 'playback_media_inspector.dart';

typedef DesktopBackendAssetReader = Future<ByteData> Function(String path);

/// Production composition root for the Flutter desktop Shelf server.
///
/// Only routes with connected application services are mounted. Unconnected
/// routes remain explicit 501 responses in [DesktopBackendShelfRouter].
class DesktopBackendServerRuntime {
  DesktopBackendServerRuntime._({
    required this.router,
    required this.server,
    required this.serverControl,
    required this.lanAccess,
    required this.apiToken,
    required this.remoteSync,
    required this.epg,
    required this.player,
    required this.xtremeUncachedCategories,
    required this.filterLock,
    required this.cacheClear,
    required this.backups,
    required this.diagnostics,
    required this.accountImport,
    required this.macVerification,
    required this.cacheReloads,
    required this.cacheReloadService,
    required this.watchingNowApi,
    required this.watchingNowEpisodeReload,
    required this.externalProxy,
    required this.providerHttpClient,
    required this.ownsProviderHttpClient,
    required this._setLanAccess,
  });

  final DesktopBackendShelfRouter router;
  final DesktopShelfServer server;
  final DesktopServerControlService serverControl;
  final DesktopLanAccessService lanAccess;
  final String apiToken;
  final DesktopRemoteSyncRuntimeService remoteSync;
  final DesktopEpgRuntimeService epg;
  final DesktopPlayerRuntimeService player;
  final DesktopXtremeUncachedCategoryService xtremeUncachedCategories;
  final DesktopFilterLockShelfHandler filterLock;
  final DesktopApiCacheClearShelfHandler cacheClear;
  final DesktopBackupShelfHandler backups;
  final DesktopApiDiagnosticsShelfHandler diagnostics;
  final DesktopApiAccountImportShelfHandler accountImport;
  final DesktopApiMacVerificationShelfHandler macVerification;
  final DesktopCacheReloadShelfHandler cacheReloads;
  final DesktopProviderCacheReloadAdapter cacheReloadService;
  final Handler watchingNowApi;
  final DesktopWatchingNowEpisodeReloadService watchingNowEpisodeReload;
  final HttpProxyStreamServer externalProxy;
  final http.Client providerHttpClient;
  final bool ownsProviderHttpClient;
  final Future<String?> Function(bool enabled) _setLanAccess;

  static Future<DesktopBackendServerRuntime> create({
    required DesktopBackendDatabase database,
    required DesktopBackendAssetReader readAsset,
    required String apiToken,
    DesktopLanAccessService? lanAccessService,
    LocalHttpsCertificateStore? certificateStore,
    StalkerMacVerificationService? stalkerMacVerificationService,
    List<String> Function()? lanAddresses,
    http.Client? providerClient,
    AsyncMetadataGet? metadataGet,
    AsyncPlaybackProbeTransport? mediaProbe,
  }) async {
    final connection = database.connection;
    final providerHttpClient = providerClient ?? http.Client();
    final metadataLookup = AsyncImdbMetadataLookupService(
      get:
          metadataGet ??
          ((uri, headers) => providerHttpClient.get(uri, headers: headers)),
    );
    (bool enabled, String language, String token) metadataConfiguration() {
      final rows = connection.query(
        'SELECT enableThumbnails, languageLocale, tmdbReadAccessToken '
        'FROM Configuration ORDER BY id LIMIT 1',
      );
      if (rows.isEmpty) return (true, 'en-US', '');
      final row = rows.single;
      final rawEnabled = '${row['enableThumbnails'] ?? '1'}'.toLowerCase();
      final enabled =
          row['enableThumbnails'] == null ||
          row['enableThumbnails'] == true ||
          const {'1', 'true', 'yes', 'on'}.contains(rawEnabled);
      final rawLanguage = '${row['languageLocale'] ?? 'en-US'}'.trim();
      return (
        enabled,
        rawLanguage.isEmpty ? 'en-US' : rawLanguage.replaceAll('_', '-'),
        '${row['tmdbReadAccessToken'] ?? ''}'.trim(),
      );
    }

    Future<Map<String, Object?>> lookupExternalMetadata(
      String title, {
      required bool moviePreferred,
      List<String> hints = const [],
      String preferredImdbId = '',
    }) {
      final config = metadataConfiguration();
      return metadataLookup.findBestEffortDetails(
        title,
        preferredImdbId,
        fuzzyHints: hints,
        moviePreferred: moviePreferred,
        thumbnailsEnabled: config.$1,
        languageTag: config.$2,
        tmdbBearerToken: config.$3,
      );
    }

    final remoteSync = DesktopRemoteSyncRuntimeService(
      databaseFile: database.file,
      database: connection,
    );
    final epg = DesktopEpgRuntimeService(
      database: connection,
      providerClient: providerHttpClient,
    );
    final settings = SqliteDesktopApiSettingsStore(database: connection);
    final accounts = SqliteDesktopApiAccountStore(database: connection);
    final catalog = SqliteDesktopApiCatalogStore(database: connection);
    final lanAccess = lanAccessService ?? DesktopLanAccessService();
    final discoveredLanAddresses = lanAddresses == null
        ? await _localIpv4Addresses()
        : lanAddresses();
    final addressing = ServerAddressing(
      readConfiguration: () {
        final values = settings.read();
        return (
          httpPort: values['serverPort'] as String?,
          httpsEnabled: values['httpsServerEnabled'] as bool?,
          httpsPort: values['httpsServerPort'] as String?,
        );
      },
      lanEnabled: () => lanAccess.isEnabled,
      lanAddresses: () => discoveredLanAddresses,
    );
    late final DesktopPlayerRuntimeService player;
    final bingeWatch = DesktopBingeWatchRuntimeService(
      database: connection,
      addressing: addressing,
      resolvePlayerResponse: (token, episodeId) => player.handle(
        Request(
          'GET',
          Uri.https('localhost', '/player/series', {
            'bingeWatchToken': token,
            'episodeId': episodeId,
            'mode': 'series',
          }),
        ),
      ),
    );
    final externalProxy = HttpProxyStreamServer();
    final providerPlaybackProxy = ProviderPlaybackProxy(proxy: externalProxy);
    player = DesktopPlayerRuntimeService(
      database: connection,
      addressing: addressing,
      bingeWatch: bingeWatch,
      providerPlaybackProxy: providerPlaybackProxy,
      mediaProbe: mediaProbe,
      stalkerPlayer: DesktopStalkerPlayerService(
        onPortalEndpointResolved: (rawAccountId, endpoint) async {
          final accountId = int.tryParse(rawAccountId);
          if (accountId == null) return;
          connection.execute(
            'UPDATE Account SET serverPortalUrl = ? WHERE id = ?',
            [endpoint, accountId],
          );
        },
        send: (uri, headers, method, body) async {
          final request = http.Request(method, uri)..headers.addAll(headers);
          if (body != null) request.body = body;
          return http.Response.fromStream(
            await providerHttpClient.send(request),
          );
        },
      ),
    );
    final filterLock = DesktopFilterLockShelfHandler(
      store: SqliteFilterLockStore(database: connection),
      service: const FilterLockService(),
    );
    final cacheClear = DesktopApiCacheClearShelfHandler(database: connection);
    final backups = DesktopBackupShelfHandler(database: database);
    final diagnostics = DesktopApiDiagnosticsShelfHandler();
    FutureOr<Response> fallback(Request request) => Response.notFound(
      jsonEncode({'error': 'Unknown desktop API endpoint'}),
      headers: const {'Content-Type': 'application/json; charset=utf-8'},
    );
    final accountHandler = DesktopApiAccountShelfHandler(
      accounts: accounts,
      fallback: fallback,
    );
    final accountImportHandler = DesktopApiAccountImportShelfHandler(
      accounts: accounts,
    );
    final macVerificationHandler = DesktopApiMacVerificationShelfHandler(
      accounts: accounts,
      verifier: stalkerMacVerificationService,
    );
    final xtremeCacheReload = DesktopXtremeCacheReloadService(
      database: connection,
      client: providerHttpClient,
    );
    final xtremeUncachedCategories = DesktopXtremeUncachedCategoryService(
      database: connection,
      xtreme: xtremeCacheReload,
      stalker: DesktopStalkerCacheReloadService(
        database: connection,
        client: providerHttpClient,
      ),
      rememberStalkerCommands: player.stalkerPlayer.rememberUncachedCommands,
      rememberM3uCommands: player.stalkerPlayer.rememberUncachedM3uCommands,
    );
    final cacheReloadService = DesktopProviderCacheReloadAdapter(
      m3u: DesktopM3uCacheReloadService(database: connection),
      xtreme: xtremeCacheReload,
      stalker: xtremeUncachedCategories.stalker,
    );
    final watchingNowEpisodeReload = DesktopWatchingNowEpisodeReloadService(
      database: connection,
      client: providerHttpClient,
      stalkerReload: cacheReloadService.stalker.reloadSeriesEpisodes,
    );
    final cacheReloadsHandler = DesktopCacheReloadShelfHandler(
      accounts: accounts,
      jobs: DesktopCacheReloadJobManager(
        cacheService: cacheReloadService,
        channelCountForAccount: (accountId) {
          final rows = connection.query(
            'SELECT COUNT(*) AS count FROM Channel WHERE categoryId IN '
            '(SELECT id FROM Category WHERE accountId = ?)',
            [accountId],
          );
          return rows.isEmpty ? 0 : (rows.single['count'] as num).toInt();
        },
        refreshAccountInfo: (accountId) {
          final matches = accounts.summaries().where(
            (row) => '${row['dbId']}' == accountId,
          );
          if (matches.isEmpty) return const {};
          final summary = matches.first;
          return {
            'expiryDate': summary['expiryDate'] ?? '',
            'expiryState': summary['expiryState'] ?? 'unknown',
            'accountStatus': summary['accountStatus'] ?? '',
          };
        },
      ),
    );
    final catalogHandler = DesktopApiCatalogShelfHandler(
      accounts: accounts,
      catalog: catalog,
      loadProviderCategories: xtremeUncachedCategories.loadApi,
      loadProviderChannels: xtremeUncachedCategories.loadApiChannels,
    );
    final publicationHandler = DesktopApiPublicationShelfHandler(
      publication: SqliteDesktopPublicationStore(database: connection),
    );
    final bookmarkCategoryStore = SqliteBookmarkCategoryStore(
      database: connection,
    );
    final bookmarkCategoriesHandler = DesktopApiBookmarkCategoriesHandler(
      categories: bookmarkCategoryStore,
    );
    final recentBookmarkStore = SqliteRecentBookmarkStore(database: connection);
    final recentBookmarksHandler = DesktopApiRecentBookmarksHandler(
      bookmarks: recentBookmarkStore,
    );
    final bookmarkStore = SqliteDesktopBookmarkStore(database: connection);
    final bookmarksHandler = DesktopApiBookmarksHandler(
      bookmarks: bookmarkStore,
    );
    const translationGateway = DesktopApiV1GatewayHttpHandler();
    final publicationStore = SqliteDesktopPublicationStore(
      database: connection,
    );
    final iptvPublicationHandler = IptvM3u8ShelfHandler(
      publication: IptvM3u8PublicationHandler(
        getPublishedPlaylist: (requestHost) => _buildPublishedPlaylist(
          database: connection,
          publication: publicationStore,
          requestHost: requestHost,
        ),
      ),
    ).call;
    final m3u8PlaylistHandler = M3u8PlaylistShelfHandler(
      buildPlaylist: (accountId, categoryId, channelId) =>
          _buildCachedM3u8Playlist(
            database: connection,
            accountId: accountId ?? '',
            categoryId: categoryId ?? '',
            channelId: channelId ?? '',
          ),
    ).call;
    final publishedBookmarksHandler = PublishedM3u8ShelfHandler(
      bookmarkPlaylist: const BookmarkM3u8HttpHandler(),
      getCategories: () => [
        for (final row in connection.query(
          'SELECT id, name FROM BookmarkCategory ORDER BY id',
        ))
          BookmarkM3u8Category(id: '${row['id']}', name: '${row['name']}'),
      ],
      getBookmarks: () => [
        for (final row in connection.query(
          'SELECT b.id, b.categoryId, bc.name AS categoryName, b.channelName '
          'FROM Bookmark b LEFT JOIN BookmarkCategory bc ON bc.id = b.categoryId '
          'ORDER BY b.id',
        ))
          BookmarkM3u8Item(
            databaseId: '${row['id']}',
            categoryId: row['categoryId']?.toString(),
            categoryName: '${row['categoryName'] ?? ''}',
            channelName: '${row['channelName'] ?? ''}',
          ),
      ],
      resolveBookmarkEntry: (request) =>
          _resolvePublishedBookmarkEntry(request: request, player: player),
      bookmarkEntry: PublishedM3u8BookmarkEntryHandler(
        findBookmark: (bookmarkId) {
          final rows = connection.query(
            'SELECT b.id, b.accountName, b.categoryTitle, b.channelName, '
            'b.cmd, b.seriesJson, b.channelJson, b.vodJson, '
            'a.id AS accountId FROM Bookmark b LEFT JOIN Account a '
            'ON a.accountName = b.accountName WHERE b.id = ? LIMIT 1',
            [int.tryParse(bookmarkId) ?? -1],
          );
          if (rows.isEmpty) return null;
          final row = rows.single;
          return PublishedM3u8Bookmark(
            databaseId: '${row['id']}',
            accountId: '${row['accountId'] ?? ''}',
            accountName: '${row['accountName'] ?? ''}',
            categoryTitle: '${row['categoryTitle'] ?? ''}',
            channelName: '${row['channelName'] ?? ''}',
            storedCommand: '${row['cmd'] ?? ''}',
            seriesJson: row['seriesJson']?.toString(),
            channelJson: row['channelJson']?.toString(),
            vodJson: row['vodJson']?.toString(),
          );
        },
        globalResolutionEnabled: (_) => false,
        resolveMasterPlaylist: (_) => null,
      ),
    ).handle;
    Response legacyAccounts(Request request) {
      final response = AccountJsonHttpHandler(listAccounts: accounts.summaries)
          .handle(method: request.method);
      return Response(
        response.statusCode,
        body: response.body,
        headers: response.headers,
      );
    }

    Future<Response> legacyCategories(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'GET'},
        );
      }
      try {
        final categories = catalog.legacyCategories(
          accountId: request.requestedUri.queryParameters['accountId'] ?? '',
          mode: request.requestedUri.queryParameters['mode'] ?? 'itv',
        );
        if (categories == null) {
          final accountId =
              request.requestedUri.queryParameters['accountId'] ?? '';
          final accountRows = connection.query(
            'SELECT id, type FROM Account WHERE id = ? LIMIT 1',
            [int.tryParse(accountId) ?? -1],
          );
          if (accountRows.isEmpty) {
            return Response.ok(
              jsonEncode(const <Object?>[]),
              headers: const {
                'Content-Type': 'application/json; charset=UTF-8',
              },
            );
          }
          if (accountRows.isNotEmpty &&
              const {
                'XTREME_API',
                'STALKER_PORTAL',
                'M3U8_URL',
                'M3U8_LOCAL',
              }.contains(accountRows.single['type'])) {
            final mode = request.requestedUri.queryParameters['mode'] ?? 'itv';
            try {
              final fetched = await xtremeUncachedCategories.loadLegacy(
                accountId: accountId,
                mode: mode,
              );
              if (fetched == null) {
                return Response(
                  HttpStatus.notImplemented,
                  body: 'Live provider categories are not connected.',
                  headers: const {'Content-Type': 'text/plain; charset=utf-8'},
                );
              }
              return Response.ok(
                jsonEncode(fetched),
                headers: const {
                  'Content-Type': 'application/json; charset=UTF-8',
                },
              );
            } on Object {
              return Response.ok(
                jsonEncode([
                  {
                    'dbId': CategoryResolver.allCategoryId,
                    'accountId': accountId,
                    'accountType': '${accountRows.single['type']}',
                    'categoryId': CategoryResolver.allCategoryId,
                    'title': 'All',
                    'alias': 'All',
                    'extraJson': '',
                    'activeSub': false,
                    'censored': 0,
                  },
                ]),
                headers: const {
                  'Content-Type': 'application/json; charset=UTF-8',
                },
              );
            }
          }
          return Response.ok(
            jsonEncode(const <Object?>[]),
            headers: const {'Content-Type': 'application/json; charset=UTF-8'},
          );
        }
        return Response.ok(
          jsonEncode(categories),
          headers: const {'Content-Type': 'application/json; charset=UTF-8'},
        );
      } on ArgumentError catch (error) {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({'error': error.message.toString()}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
    }

    Future<Response> legacyChannels(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'GET'},
        );
      }
      try {
        final query = request.requestedUri.queryParameters;
        final channels = catalog.legacyLiveChannels(
          accountId: query['accountId'] ?? '',
          categoryId: query['categoryId'] ?? '',
          mode: query['mode'] ?? 'itv',
          movieId: query['movieId'] ?? '',
        );
        if (channels == null) {
          final accountId = query['accountId'] ?? '';
          final accountRows = connection.query(
            'SELECT type FROM Account WHERE id = ? LIMIT 1',
            [int.tryParse(accountId) ?? -1],
          );
          if (accountRows.isEmpty) {
            return Response.ok(
              jsonEncode(const <Object?>[]),
              headers: const {
                'Content-Type': 'application/json; charset=UTF-8',
              },
            );
          }
          if (accountRows.isNotEmpty &&
              const {
                'XTREME_API',
                'STALKER_PORTAL',
                'M3U8_URL',
                'M3U8_LOCAL',
              }.contains(accountRows.single['type'])) {
            final fetched = await xtremeUncachedCategories.loadLegacyChannels(
              accountId: accountId,
              categoryId: query['categoryId'] ?? '',
              mode: query['mode'] ?? 'itv',
            );
            if (fetched != null) {
              return Response.ok(
                jsonEncode(fetched),
                headers: const {
                  'Content-Type': 'application/json; charset=UTF-8',
                },
              );
            }
          }
          return Response.ok(
            jsonEncode(const <Object?>[]),
            headers: const {'Content-Type': 'application/json; charset=UTF-8'},
          );
        }
        return Response.ok(
          jsonEncode(channels),
          headers: const {'Content-Type': 'application/json; charset=UTF-8'},
        );
      } on ArgumentError catch (error) {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({'error': error.message.toString()}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
    }

    Response legacyWatchingNow(Request request) {
      if (request.method.toUpperCase() != 'GET') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'GET'},
        );
      }
      final rows = _legacyWatchingNowRows(connection);
      final result = WatchingNowJsonHandler(listSeriesRows: () => rows)
          .handle();
      return Response(
        result.statusCode,
        body: result.body,
        headers: const {'Content-Type': 'application/json; charset=UTF-8'},
      );
    }

    Future<Response> legacyWatchingNowSeriesEpisodes(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'GET'},
        );
      }
      final query = request.requestedUri.queryParameters;
      final accountId = query['accountId'] ?? '';
      final categoryId = query['categoryId'] ?? '';
      final seriesId = query['seriesId'] ?? '';
      final account = connection.query(
        'SELECT cacheEnabled FROM Account WHERE id = ?',
        [int.tryParse(accountId) ?? -1],
      );
      if (seriesId.trim().isNotEmpty && account.isEmpty) {
        return Response.ok(
          '[]',
          headers: const {'Content-Type': 'application/json; charset=UTF-8'},
        );
      }
      var cached = connection.query(
        'SELECT channelId, name, cmd, season, episodeNum FROM SeriesEpisode '
        'WHERE accountId = ? AND categoryId = ? AND seriesId = ? ORDER BY id',
        [accountId, categoryId, seriesId],
      );
      var snapshot = connection.query(
        'SELECT episodesJson FROM SeriesWatchingNowSnapshot '
        'WHERE accountId = ? AND categoryId = ? AND seriesId = ? '
        'ORDER BY updatedAt DESC, id DESC LIMIT 1',
        [accountId, categoryId, seriesId],
      );
      if (cached.isEmpty && snapshot.isEmpty && seriesId.trim().isNotEmpty) {
        try {
          final loaded = await watchingNowEpisodeReload.reload(
            accountId: accountId,
            categoryId: categoryId,
            seriesId: seriesId,
          );
          final cacheEnabled =
              account.single['cacheEnabled'] == true ||
              '${account.single['cacheEnabled']}' == '1';
          if (cacheEnabled) {
            cached = connection.query(
              'SELECT channelId, name, cmd, season, episodeNum FROM SeriesEpisode '
              'WHERE accountId = ? AND categoryId = ? AND seriesId = ? ORDER BY id',
              [accountId, categoryId, seriesId],
            );
            if (cached.isNotEmpty) {
              final seriesRows = connection.query(
                'SELECT name, logo FROM SeriesChannel WHERE accountId = ? '
                'AND channelId = ? ORDER BY id LIMIT 1',
                [accountId, _canonicalSeriesId(seriesId)],
              );
              final categoryRows = connection.query(
                'SELECT id FROM SeriesCategory WHERE accountId = ? '
                'AND (categoryId = ? OR id = ?) ORDER BY id LIMIT 1',
                [accountId, categoryId, int.tryParse(categoryId) ?? -1],
              );
              final episodeRows = connection.query(
                'SELECT channelId, name, cmd, logo, season, episodeNum, '
                'description, releaseDate, rating, duration, extraJson '
                'FROM SeriesEpisode WHERE accountId = ? AND categoryId = ? '
                'AND seriesId = ? ORDER BY CAST(season AS INTEGER), '
                'CAST(episodeNum AS INTEGER), id',
                [accountId, categoryId, seriesId],
              );
              final episodesJson = jsonEncode([
                for (final row in episodeRows)
                  {
                    'channelId': '${row['channelId'] ?? ''}',
                    'name': '${row['name'] ?? ''}',
                    'cmd': '${row['cmd'] ?? ''}',
                    'season': '${row['season'] ?? ''}',
                    'episodeNum': '${row['episodeNum'] ?? ''}',
                    'logo': '${row['logo'] ?? ''}',
                    'description': '${row['description'] ?? ''}',
                    'releaseDate': '${row['releaseDate'] ?? ''}',
                    'rating': '${row['rating'] ?? ''}',
                    'duration': '${row['duration'] ?? ''}',
                    'extraJson': '${row['extraJson'] ?? ''}',
                  },
              ]);
              final now = DateTime.now().millisecondsSinceEpoch;
              final existing = connection.query(
                'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ? '
                'AND categoryId = ? AND seriesId = ? LIMIT 1',
                [accountId, categoryId, seriesId],
              );
              final values = [
                categoryRows.isEmpty
                    ? categoryId
                    : '${categoryRows.single['id']}',
                '${seriesRows.firstOrNull?['name'] ?? seriesId}',
                '${seriesRows.firstOrNull?['logo'] ?? ''}',
                episodesJson,
                now,
              ];
              connection.transaction(() {
                if (existing.isEmpty) {
                  connection.execute(
                    'INSERT INTO SeriesWatchingNowSnapshot(accountId, categoryId, '
                    'seriesId, categoryDbId, seriesTitle, seriesPoster, episodesJson, updatedAt) '
                    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                    [accountId, categoryId, seriesId, ...values],
                  );
                } else {
                  connection.execute(
                    'UPDATE SeriesWatchingNowSnapshot SET categoryDbId = ?, '
                    'seriesTitle = ?, seriesPoster = ?, episodesJson = ?, '
                    'updatedAt = ? WHERE id = ?',
                    [...values, existing.single['id']],
                  );
                }
              });
              snapshot = connection.query(
                'SELECT episodesJson FROM SeriesWatchingNowSnapshot '
                'WHERE accountId = ? AND categoryId = ? AND seriesId = ? '
                'ORDER BY updatedAt DESC, id DESC LIMIT 1',
                [accountId, categoryId, seriesId],
              );
            }
          } else {
            cached = [
              for (final row in loaded)
                {
                  'channelId': '${row['channelId'] ?? ''}',
                  'name': '${row['name'] ?? ''}',
                  'cmd': '${row['cmd'] ?? ''}',
                  'season': '${row['season'] ?? ''}',
                  'episodeNum': '${row['episodeNum'] ?? ''}',
                },
            ];
          }
        } on Object {
          // Match Java's JSON route: provider failures produce an empty list.
        }
      }
      final handler = WatchingNowSeriesEpisodesHttpHandler(
        cachedEpisodes: (_, _, _) => [
          for (final row in cached)
            (
              channelId: '${row['channelId'] ?? ''}',
              name: '${row['name'] ?? ''}',
              command: '${row['cmd'] ?? ''}',
              season: '${row['season'] ?? ''}',
              episodeNumber: '${row['episodeNum'] ?? ''}',
            ),
        ],
        snapshotEpisodes: (_, _, _) => snapshot.isEmpty
            ? null
            : _snapshotEpisodes(snapshot.single['episodesJson']?.toString()),
        isWatched: (accountId, categoryId, seriesId, episode) {
          final states = connection.query(
            "SELECT episodeId, season, episodeNum FROM SeriesWatchState "
            "WHERE accountId = ? AND COALESCE(mode, 'series') = 'series' "
            'AND seriesId = ? AND (categoryId = ? OR categoryId = ?) '
            'ORDER BY updatedAt DESC, id DESC LIMIT 1',
            [
              accountId,
              seriesId,
              categoryId,
              _providerCategoryDbId(connection, accountId, categoryId),
            ],
          );
          if (states.isEmpty ||
              '${states.single['episodeId'] ?? ''}' != episode.channelId) {
            return false;
          }
          final state = states.single;
          final stateSeason = _digits('${state['season'] ?? ''}');
          final episodeSeason = _digits(episode.season);
          if (stateSeason.isNotEmpty && stateSeason != episodeSeason) {
            return false;
          }
          final stateEpisode = _asInt(state['episodeNum']);
          return stateEpisode <= 0 ||
              stateEpisode == _asInt(episode.episodeNumber);
        },
      );
      final result = handler.handle(request.requestedUri.toString());
      return Response(
        result.statusCode,
        body: result.body,
        headers: const {'Content-Type': 'application/json; charset=UTF-8'},
      );
    }

    Response legacyWatchingNowVod(Request request) {
      if (request.method.toUpperCase() != 'GET') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'GET'},
        );
      }
      final states = connection.query(
        'SELECT s.accountId, a.accountName, a.type AS accountType, '
        's.categoryId, s.vodId, s.vodName, s.vodLogo, s.vodCmd, s.updatedAt '
        'FROM VodWatchState s JOIN Account a ON a.id = s.accountId '
        'ORDER BY s.updatedAt DESC, s.id',
      );
      final cachedItems = connection.query(
        'SELECT channelId, name, logo, extraJson FROM VodChannel',
      );
      final providerItems = [
        for (final row in cachedItems)
          () {
            final extra =
                _decodeObject(row['extraJson']?.toString()) ?? const {};
            return WatchingNowVodProviderItem(
              vodId: '${row['channelId'] ?? ''}',
              name: '${row['name'] ?? ''}',
              logo: '${row['logo'] ?? ''}',
              plot: '${extra['plot'] ?? ''}',
              releaseDate: '${extra['releaseDate'] ?? ''}',
              rating: '${extra['rating'] ?? ''}',
              duration: '${extra['duration'] ?? ''}',
            );
          }(),
      ];
      final projection = const WatchingNowVodHttpHandler().handle(
        method: request.method,
        states: [
          for (final row in states)
            WatchingNowVodState(
              vodId: '${row['vodId'] ?? ''}',
              vodName: '${row['vodName'] ?? ''}',
              vodLogo: '${row['vodLogo'] ?? ''}',
              command: '${row['vodCmd'] ?? ''}',
              updatedAt: _asInt(row['updatedAt']),
              accountId: '${row['accountId'] ?? ''}',
              accountName: '${row['accountName'] ?? ''}',
              accountType: '${row['accountType'] ?? ''}',
              categoryId: '${row['categoryId'] ?? ''}',
            ),
        ],
        providerItems: providerItems,
      );
      return Response(
        projection.statusCode,
        body: jsonEncode(projection.rows),
        headers: const {'Content-Type': 'application/json; charset=UTF-8'},
      );
    }

    Future<Response> legacyWatchingNowVodAction(Request request) async {
      final method = request.method.toUpperCase();
      if (method != 'POST' && method != 'DELETE') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'POST,DELETE'},
        );
      }
      final body = BytesBuilder(copy: false);
      await for (final chunk in request.read()) {
        if (body.length + chunk.length > 8 * 1024 * 1024) {
          return Response(
            HttpStatus.requestEntityTooLarge,
            body: jsonEncode({
              'status': 'error',
              'message': 'Request body is too large',
            }),
            headers: const {'Content-Type': 'application/json'},
          );
        }
        body.add(chunk);
      }
      Map<String, Object?> values;
      try {
        final decoded = jsonDecode(utf8.decode(body.takeBytes()));
        if (decoded is! Map) throw const FormatException();
        values = Map<String, Object?>.from(decoded);
      } on FormatException {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({
            'status': 'error',
            'message': 'A valid JSON request body is required',
          }),
          headers: const {'Content-Type': 'application/json'},
        );
      } on TypeError {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({
            'status': 'error',
            'message': 'A valid JSON request body is required',
          }),
          headers: const {'Content-Type': 'application/json'},
        );
      }
      final handler = WatchingNowVodActionHandler(
        accountExists: (id) => connection.query(
          'SELECT id FROM Account WHERE id = ?',
          [int.tryParse(id) ?? -1],
        ).isNotEmpty,
        save: (state) {
          final categoryId = state.categoryId.trim();
          final vodId = _canonicalVodId(state.vodId);
          final existing = connection.query(
            'SELECT id FROM VodWatchState WHERE accountId = ? '
            'AND categoryId = ? AND vodId = ? LIMIT 1',
            [state.accountId, categoryId, vodId],
          );
          if (existing.isEmpty) {
            connection.execute(
              'INSERT INTO VodWatchState(accountId, categoryId, vodId, '
              'vodName, vodCmd, vodLogo, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)',
              [
                state.accountId,
                categoryId,
                vodId,
                state.vodName,
                state.vodCommand,
                state.vodLogo,
                DateTime.now().millisecondsSinceEpoch,
              ],
            );
          } else {
            connection.execute(
              'UPDATE VodWatchState SET vodName = ?, vodCmd = ?, vodLogo = ?, '
              'updatedAt = ? WHERE id = ?',
              [
                state.vodName,
                state.vodCommand,
                state.vodLogo,
                DateTime.now().millisecondsSinceEpoch,
                existing.single['id'],
              ],
            );
          }
        },
        remove: (accountId, categoryId, vodId) {
          connection.execute(
            'DELETE FROM VodWatchState WHERE accountId = ? AND categoryId = ? AND vodId = ?',
            [accountId, categoryId.trim(), _canonicalVodId(vodId)],
          );
        },
      );
      final result = handler.handle(method: method, body: jsonEncode(values));
      final responseBody = result.statusCode == HttpStatus.ok
          ? {'status': 'ok'}
          : result.statusCode == HttpStatus.notFound
          ? {'status': 'error', 'message': 'account not found'}
          : {'status': 'error', 'message': 'accountId and vodId are required'};
      return Response(
        result.statusCode,
        body: jsonEncode(responseBody),
        headers: const {'Content-Type': 'application/json'},
      );
    }

    Future<Response> legacyWatchingNowSeriesAction(Request request) async {
      final method = request.method.toUpperCase();
      if (method != 'POST' && method != 'DELETE') {
        return Response(
          HttpStatus.methodNotAllowed,
          headers: const {'Allow': 'POST,DELETE'},
        );
      }
      final body = BytesBuilder(copy: false);
      await for (final chunk in request.read()) {
        if (body.length + chunk.length > 8 * 1024 * 1024) {
          return Response(
            HttpStatus.requestEntityTooLarge,
            body: jsonEncode({
              'status': 'error',
              'message': 'Request body is too large',
            }),
            headers: const {'Content-Type': 'application/json'},
          );
        }
        body.add(chunk);
      }
      final bodyText = utf8.decode(body.takeBytes());
      final handler = WatchingNowSeriesActionHandler(
        accountExists: (id) => connection.query(
          'SELECT id FROM Account WHERE id = ?',
          [int.tryParse(id) ?? -1],
        ).isNotEmpty,
        save: (state, snapshot) {
          connection.transaction(() {
            final accountId = state.accountId;
            final categories = connection.query(
              'SELECT id, categoryId, title FROM SeriesCategory WHERE accountId = ?',
              [accountId],
            );
            final categoryId = _watchingProviderCategory({
              'categoryId': state.categoryId,
              'seriesCategorySnapshot': '',
            }, categories);
            final seriesId = _canonicalSeriesId(state.seriesId);
            final existing = connection.query(
              "SELECT id FROM SeriesWatchState WHERE accountId = ? AND mode = 'series' "
              'AND categoryId = ? AND seriesId = ? LIMIT 1',
              [accountId, categoryId, seriesId],
            );
            final now = DateTime.now().millisecondsSinceEpoch;
            final seriesChannel = connection.query(
              'SELECT channelId, name, logo, extraJson FROM SeriesChannel '
              'WHERE accountId = ? AND channelId = ? ORDER BY id LIMIT 1',
              [accountId, seriesId],
            );
            final category = categories
                .where(
                  (row) =>
                      '${row['categoryId'] ?? ''}' == categoryId ||
                      '${row['id'] ?? ''}' == snapshot.categoryDbId,
                )
                .firstOrNull;
            final categoryJson = category == null
                ? ''
                : jsonEncode({
                    'dbId': '${category['id']}',
                    'categoryId': '${category['categoryId'] ?? ''}',
                    'title': '${category['title'] ?? ''}',
                  });
            final channelJson = seriesChannel.isEmpty
                ? jsonEncode({
                    'channelId': seriesId,
                    'name': snapshot.seriesTitle,
                    'logo': snapshot.seriesPoster,
                  })
                : jsonEncode({
                    'channelId': '${seriesChannel.single['channelId'] ?? ''}',
                    'name': '${seriesChannel.single['name'] ?? ''}',
                    'logo': '${seriesChannel.single['logo'] ?? ''}',
                    'extraJson': '${seriesChannel.single['extraJson'] ?? ''}',
                  });
            final episodeObjects = <Map<String, Object?>>[];
            for (final raw in snapshot.episodes) {
              try {
                final decoded = jsonDecode(raw);
                if (decoded is Map) {
                  episodeObjects.add(Map<String, Object?>.from(decoded));
                }
              } on FormatException {
                continue;
              } on TypeError {
                continue;
              }
            }
            final episodeSnapshot = episodeObjects.where((episode) {
              return '${episode['channelId'] ?? episode['id'] ?? ''}' ==
                  state.episodeId;
            }).firstOrNull;
            final resolvedEpisodeSnapshot = jsonEncode(
              episodeSnapshot ??
                  {
                    'channelId': state.episodeId,
                    'name': state.episodeName,
                    'season': state.season,
                    'episodeNum': state.episodeNumber,
                  },
            );
            final values = [
              accountId,
              'series',
              categoryId,
              seriesId,
              state.episodeId,
              state.episodeName,
              state.season,
              int.tryParse(_digits(state.episodeNumber)) ?? 0,
              now,
              'MANUAL',
              categoryJson,
              channelJson,
              resolvedEpisodeSnapshot,
            ];
            if (existing.isEmpty) {
              connection.execute(
                'INSERT INTO SeriesWatchState(accountId, mode, categoryId, '
                'seriesId, episodeId, episodeName, season, episodeNum, updatedAt, '
                'source, seriesCategorySnapshot, seriesChannelSnapshot, '
                'seriesEpisodeSnapshot) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                values,
              );
            } else {
              connection.execute(
                'UPDATE SeriesWatchState SET episodeId = ?, episodeName = ?, '
                'season = ?, episodeNum = ?, updatedAt = ?, source = ?, '
                'seriesCategorySnapshot = ?, seriesChannelSnapshot = ?, '
                'seriesEpisodeSnapshot = ? WHERE id = ?',
                [...values.skip(4).take(9), existing.single['id']],
              );
            }
            if (episodeObjects.isNotEmpty) {
              final snapshots = connection.query(
                'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ? '
                'AND categoryId = ? AND seriesId = ? LIMIT 1',
                [accountId, categoryId, seriesId],
              );
              final snapshotValues = [
                snapshot.categoryDbId,
                snapshot.seriesTitle,
                snapshot.seriesPoster,
                jsonEncode(episodeObjects),
                now,
              ];
              if (snapshots.isEmpty) {
                connection.execute(
                  'INSERT INTO SeriesWatchingNowSnapshot(accountId, categoryId, '
                  'seriesId, categoryDbId, seriesTitle, seriesPoster, episodesJson, '
                  'updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                  [accountId, categoryId, seriesId, ...snapshotValues],
                );
              } else {
                connection.execute(
                  'UPDATE SeriesWatchingNowSnapshot SET categoryDbId = ?, '
                  'seriesTitle = ?, seriesPoster = ?, episodesJson = ?, updatedAt = ? '
                  'WHERE id = ?',
                  [...snapshotValues, snapshots.single['id']],
                );
              }
            }
          });
        },
        remove: (accountId, categoryId, seriesId) {
          final canonical = _canonicalSeriesId(seriesId);
          connection.transaction(() {
            connection.execute(
              "DELETE FROM SeriesWatchState WHERE accountId = ? AND mode = 'series' AND seriesId = ?",
              [accountId, canonical],
            );
            connection.execute(
              'DELETE FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND seriesId = ?',
              [accountId, canonical],
            );
          });
        },
      );
      WatchingNowActionResponse result;
      try {
        result = handler.handle(method: method, body: bodyText);
      } on FormatException {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({
            'status': 'error',
            'message': 'A valid JSON request body is required',
          }),
          headers: const {'Content-Type': 'application/json'},
        );
      }
      final responseBody = result.statusCode == HttpStatus.ok
          ? {'status': 'ok'}
          : result.statusCode == HttpStatus.notFound
          ? {'status': 'error', 'message': 'account not found'}
          : {
              'status': 'error',
              'message': 'accountId, seriesId, episodeId are required',
            };
      return Response(
        result.statusCode,
        body: jsonEncode(responseBody),
        headers: const {'Content-Type': 'application/json'},
      );
    }

    Future<Response> legacySeriesEpisodes(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(405, headers: const {'Allow': 'GET'});
      }
      final query = request.requestedUri.queryParameters;
      final accountId = query['accountId']?.trim() ?? '';
      final categoryId = query['categoryId']?.trim() ?? '';
      final seriesId = _canonicalSeriesId(query['seriesId'] ?? '');
      if (accountId.isEmpty || seriesId.isEmpty) {
        return Response.ok(
          '[]',
          headers: const {'Content-Type': 'application/json'},
        );
      }
      final account = connection.query(
        'SELECT id, cacheEnabled FROM Account WHERE id = ?',
        [int.tryParse(accountId) ?? -1],
      );
      if (account.isEmpty) {
        return Response.ok(
          '[]',
          headers: const {'Content-Type': 'application/json'},
        );
      }
      var episodes = connection.query(
        'SELECT channelId, name, cmd, categoryId, season, episodeNum, logo, '
        'extraJson FROM SeriesEpisode WHERE accountId = ? AND seriesId = ? '
        'AND (categoryId = ? OR categoryId = CAST(? AS TEXT)) ORDER BY '
        'CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
        [accountId, seriesId, categoryId, int.tryParse(categoryId) ?? -1],
      );
      if (episodes.isEmpty) {
        try {
          episodes = await watchingNowEpisodeReload.reload(
            accountId: accountId,
            categoryId: categoryId,
            seriesId: seriesId,
          );
        } on Object {
          // The Java JSON endpoint treats provider failures as an empty
          // episode list; keep the legacy route's response shape stable.
          episodes = const [];
        }
      }
      final states = connection.query(
        "SELECT episodeId, season FROM SeriesWatchState WHERE accountId = ? "
        "AND mode = 'series' AND seriesId = ?",
        [accountId, seriesId],
      );
      final result = [
        for (final episode in episodes)
          {
            'channelId': '${episode['channelId'] ?? ''}',
            'name': '${episode['name'] ?? ''}',
            'cmd': '${episode['cmd'] ?? ''}',
            'categoryId': '${episode['categoryId'] ?? ''}',
            'season': '${episode['season'] ?? ''}',
            'episodeNum': '${episode['episodeNum'] ?? ''}',
            'logo': '${episode['logo'] ?? ''}',
            'extraJson': '${episode['extraJson'] ?? ''}',
            'watched':
                states.any(
                  (state) =>
                      '${state['episodeId'] ?? ''}' ==
                          '${episode['channelId'] ?? ''}' &&
                      _digits('${state['season'] ?? ''}') ==
                          _digits('${episode['season'] ?? ''}'),
                )
                ? '1'
                : '0',
          },
      ];
      return Response.ok(
        jsonEncode(result),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    Future<Response> legacyVodDetails(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(405, headers: const {'Allow': 'GET'});
      }
      final query = request.requestedUri.queryParameters;
      final accountId = query['accountId']?.trim() ?? '';
      final channelId = query['channelId']?.trim() ?? '';
      if (accountId.isEmpty || channelId.isEmpty) {
        return Response(
          HttpStatus.badRequest,
          body: jsonEncode({'error': 'accountId and channelId are required'}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final account = connection.query(
        'SELECT cacheEnabled, type FROM Account WHERE id = ?',
        [int.tryParse(accountId) ?? -1],
      );
      var providerInfo = <String, Object?>{};
      var coverFallback = '';
      if (account.isNotEmpty) {
        final channels = connection.query(
          'SELECT name, logo, extraJson FROM VodChannel '
          'WHERE accountId = ? AND channelId = ? ORDER BY id LIMIT 1',
          [accountId, channelId],
        );
        if (channels.isNotEmpty) {
          providerInfo =
              _decodeObject(channels.single['extraJson']?.toString()) ?? {};
          providerInfo.putIfAbsent('name', () => channels.single['name'] ?? '');
          coverFallback = '${channels.single['logo'] ?? ''}';
        } else if ('${account.single['cacheEnabled'] ?? '1'}' == '0' &&
            account.single['type'] == 'XTREME_API') {
          try {
            final details = await xtremeCacheReload.loadDetails(
              accountId,
              id: channelId,
              action: AccountAction.vod,
            );
            providerInfo = details['info'] is Map
                ? Map<String, Object?>.from(details['info']! as Map)
                : Map<String, Object?>.from(details);
            coverFallback =
                '${providerInfo['movie_image'] ?? providerInfo['cover'] ?? ''}';
          } on Object {
            providerInfo = {};
          }
        } else if ('${account.single['cacheEnabled'] ?? '1'}' == '0' &&
            account.single['type'] == 'STALKER_PORTAL') {
          try {
            final directChannels = await xtremeUncachedCategories
                .loadLegacyChannels(
                  accountId: accountId,
                  categoryId: query['categoryId'] ?? '',
                  mode: 'vod',
                );
            final channel = directChannels
                ?.where((row) => '${row['channelId'] ?? ''}' == channelId)
                .firstOrNull;
            if (channel != null) {
              providerInfo =
                  _decodeObject(channel['extraJson']?.toString()) ?? {};
              providerInfo.putIfAbsent('name', () => channel['name'] ?? '');
              coverFallback = '${channel['logo'] ?? ''}';
            }
          } on Object {
            providerInfo = {};
          }
        }
      }
      final requestedName = query['vodName']?.trim() ?? '';
      final providerName = '${providerInfo['name'] ?? ''}'.trim();
      final baseInfo = _vodInfo(
        requestedName.isNotEmpty ? requestedName : providerName,
        providerInfo,
        coverFallback: coverFallback,
      );
      final title = requestedName.isNotEmpty ? requestedName : providerName;
      final external = await lookupExternalMetadata(
        title,
        moviePreferred: true,
        hints: [
          title,
          '${providerInfo['plot'] ?? providerInfo['description'] ?? ''}',
          '${providerInfo['releasedate'] ?? providerInfo['release_date'] ?? ''}',
        ],
      );
      String first(String key, String fallback) {
        final value = '${external[key] ?? ''}'.trim();
        return value.isNotEmpty ? value : fallback;
      }

      String baseFirst(String key, String fallback) {
        final value = '${baseInfo[key] ?? ''}'.trim();
        return value.isNotEmpty ? value : fallback;
      }

      return Response.ok(
        jsonEncode({
          'vodInfo': {
            ...baseInfo,
            'name': baseFirst('name', title),
            'cover': first('cover', '${baseInfo['cover'] ?? ''}'),
            'plot': baseFirst('plot', '${external['plot'] ?? ''}'),
            'cast': baseFirst('cast', '${external['cast'] ?? ''}'),
            'director': baseFirst('director', '${external['director'] ?? ''}'),
            'genre': baseFirst('genre', '${external['genre'] ?? ''}'),
            'releaseDate': baseFirst(
              'releaseDate',
              '${external['releaseDate'] ?? ''}',
            ),
            'rating': baseFirst('rating', '${external['rating'] ?? ''}'),
            'tmdb': baseFirst('tmdb', '${external['tmdb'] ?? ''}'),
            'imdbUrl': baseFirst('imdbUrl', '${external['imdbUrl'] ?? ''}'),
          },
        }),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    Future<Response> legacySeriesDetails(Request request) async {
      if (request.method.toUpperCase() != 'GET') {
        return Response(405, headers: const {'Allow': 'GET'});
      }
      final query = request.requestedUri.queryParameters;
      final accountId = query['accountId']?.trim() ?? '';
      final categoryId = query['categoryId']?.trim() ?? '';
      final seriesId = _canonicalSeriesId(query['seriesId'] ?? '');
      if (accountId.isEmpty || seriesId.isEmpty) {
        return Response.ok(
          jsonEncode({'seasonInfo': {}, 'episodes': [], 'episodesMeta': []}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final account = connection.query(
        'SELECT cacheEnabled, type FROM Account WHERE id = ?',
        [int.tryParse(accountId) ?? -1],
      );
      if (account.isEmpty) {
        return Response.ok(
          jsonEncode({'seasonInfo': {}, 'episodes': [], 'episodesMeta': []}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final episodes = connection.query(
        'SELECT channelId, name, cmd, logo, categoryId, season, episodeNum, '
        'description, releaseDate, rating, duration, extraJson FROM SeriesEpisode '
        'WHERE accountId = ? AND seriesId = ? '
        'AND categoryId = ? ORDER BY CAST(season AS INTEGER), '
        'CAST(episodeNum AS INTEGER), id',
        [accountId, seriesId, categoryId],
      );
      var episodeRows = [
        for (final row in episodes) Map<String, Object?>.from(row),
      ];
      var providerInfo = <String, Object?>{};
      if (episodeRows.isEmpty &&
          '${account.single['cacheEnabled'] ?? '1'}' == '0') {
        if (account.single['type'] == 'XTREME_API') {
          try {
            final details = await xtremeCacheReload.loadDetails(
              accountId,
              id: seriesId,
              action: AccountAction.series,
            );
            providerInfo = details['info'] is Map
                ? Map<String, Object?>.from(details['info']! as Map)
                : const <String, Object?>{};
            episodeRows = details['episodes'] is Map
                ? (details['episodes']! as Map).entries
                      .expand((season) {
                        final values = season.value;
                        if (values is! List)
                          return const <Map<String, Object?>>[];
                        return [
                          for (final value in values)
                            if (value is Map)
                              <String, Object?>{
                                'channelId': '${value['id'] ?? ''}',
                                'name':
                                    '${value['title'] ?? value['name'] ?? ''}',
                                'cmd': '',
                                'logo':
                                    '${value['info'] is Map ? (value['info'] as Map)['movie_image'] ?? '' : ''}',
                                'categoryId': categoryId,
                                'season': '${value['season'] ?? season.key}',
                                'episodeNum':
                                    '${value['episode_num'] ?? value['episode'] ?? ''}',
                                'extraJson': jsonEncode(
                                  value['info'] is Map
                                      ? value['info']
                                      : const {},
                                ),
                              },
                        ];
                      })
                      .toList(growable: false)
                : const <Map<String, Object?>>[];
          } on Object {
            episodeRows = [];
          }
        } else if (account.single['type'] == 'STALKER_PORTAL') {
          try {
            episodeRows = await watchingNowEpisodeReload.reload(
              accountId: accountId,
              categoryId: categoryId,
              seriesId: seriesId,
            );
          } on Object {
            episodeRows = [];
          }
        }
      }
      final title = (query['seriesName']?.trim().isNotEmpty == true
          ? query['seriesName']!.trim()
          : '${providerInfo['name'] ?? ''}'.trim());
      final external = title.isEmpty
          ? <String, Object?>{}
          : await lookupExternalMetadata(
              title,
              moviePreferred: false,
              hints: [
                title,
                '${providerInfo['plot'] ?? providerInfo['description'] ?? ''}',
                '${providerInfo['releaseDate'] ?? providerInfo['release_date'] ?? ''}',
                for (final row in episodeRows.take(8)) '${row['name'] ?? ''}',
              ],
            );
      final seasonInfo = <String, Object?>{};
      for (final key in const [
        'name',
        'cover',
        'plot',
        'cast',
        'director',
        'genre',
        'releaseDate',
        'rating',
        'tmdb',
        'imdbUrl',
      ]) {
        final value = '${external[key] ?? ''}'.trim();
        if (value.isNotEmpty) seasonInfo[key] = value;
      }
      for (final key in const [
        'name',
        'cover',
        'plot',
        'cast',
        'director',
        'genre',
        'releaseDate',
        'rating',
        'tmdb',
        'imdbUrl',
      ]) {
        final value = '${providerInfo[key] ?? ''}'.trim();
        if ('${seasonInfo[key] ?? ''}'.trim().isEmpty && value.isNotEmpty) {
          seasonInfo[key] = value;
        }
      }
      final episodesMeta = external['episodesMeta'] is List
          ? List<Object?>.from(external['episodesMeta']! as List)
          : <Object?>[];
      final episodesByKey = <String, Map<String, Object?>>{};
      for (final raw in episodesMeta) {
        if (raw is! Map) continue;
        final meta = Map<String, Object?>.from(raw);
        final season = _digits('${meta['season'] ?? ''}');
        final number = _digits('${meta['episodeNum'] ?? ''}');
        if (season.isNotEmpty && number.isNotEmpty)
          episodesByKey['$season:$number'] = meta;
      }
      final enrichedEpisodes = [
        for (final raw in episodeRows)
          () {
            final episode = Map<String, Object?>.from(raw);
            final extra =
                _decodeObject(episode['extraJson']?.toString()) ?? const {};
            episode['description'] =
                '${episode['description'] ?? ''}'.trim().isNotEmpty
                ? episode['description']
                : '${extra['plot'] ?? extra['description'] ?? ''}';
            for (final field in const ['releaseDate', 'rating', 'duration']) {
              if ('${episode[field] ?? ''}'.trim().isEmpty &&
                  '${extra[field] ?? ''}'.trim().isNotEmpty) {
                episode[field] = extra[field];
              }
            }
            final meta =
                episodesByKey['${_digits('${episode['season'] ?? ''}')}:${_digits('${episode['episodeNum'] ?? ''}')}'];
            if (meta != null) {
              for (final pair in const [
                ('description', 'plot'),
                ('releaseDate', 'releaseDate'),
                ('logo', 'logo'),
                ('rating', 'rating'),
              ]) {
                final current = '${episode[pair.$1] ?? ''}'.trim();
                final incoming = '${meta[pair.$2] ?? ''}'.trim();
                if (incoming.isNotEmpty &&
                    (pair.$1 == 'logo' || current.isEmpty)) {
                  episode[pair.$1] = incoming;
                }
              }
            }
            return episode;
          }(),
      ];
      return Response.ok(
        jsonEncode({
          'seasonInfo': seasonInfo,
          'episodes': [
            for (final episode in enrichedEpisodes)
              {
                'channelId': '${episode['channelId'] ?? ''}',
                'name': '${episode['name'] ?? ''}',
                'cmd': '${episode['cmd'] ?? ''}',
                'logo': '${episode['logo'] ?? ''}',
                'description': '${episode['description'] ?? ''}',
                'releaseDate': '${episode['releaseDate'] ?? ''}',
                'rating': '${episode['rating'] ?? ''}',
                'duration': '${episode['duration'] ?? ''}',
                'categoryId': '${episode['categoryId'] ?? ''}',
                'season': '${episode['season'] ?? ''}',
                'episodeNum': '${episode['episodeNum'] ?? ''}',
                'extraJson': '${episode['extraJson'] ?? ''}',
              },
          ],
          'episodesMeta': episodesMeta,
        }),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    Future<Response> legacyBookmarks(Request request) async {
      String? requestBody;
      if (request.method.toUpperCase() == 'POST' ||
          request.method.toUpperCase() == 'PUT' ||
          request.method.toUpperCase() == 'DELETE') {
        final body = BytesBuilder(copy: false);
        await for (final chunk in request.read()) {
          if (body.length + chunk.length > 8 * 1024 * 1024) {
            return Response(
              HttpStatus.requestEntityTooLarge,
              body: jsonEncode({
                'status': 'error',
                'message': 'Request body is too large',
              }),
              headers: const {'Content-Type': 'application/json'},
            );
          }
          body.add(chunk);
        }
        requestBody = utf8.decode(body.takeBytes());
      }
      final handler = BookmarksHttpHandler(
        listBookmarks: () => _legacyBookmarkRows(connection),
        listBookmarkPage: ({required offset, required limit}) {
          return _legacyBookmarkRows(connection, offset: offset, limit: limit);
        },
        listCategories: () => [
          for (final row in connection.query(
            'SELECT id, name FROM BookmarkCategory ORDER BY id',
          ))
            {'id': '${row['id']}', 'name': '${row['name'] ?? ''}'},
        ],
        saveBookmark: (input) {
          final accountId = '${input['accountId'] ?? ''}'.trim();
          final channelId = '${input['channelId'] ?? ''}'.trim();
          final name = '${input['name'] ?? ''}'.trim();
          if (accountId.isEmpty || channelId.isEmpty || name.isEmpty) {
            return null;
          }
          final accountRows = connection.query(
            'SELECT accountName, type, url, serverPortalUrl FROM Account WHERE id = ?',
            [int.tryParse(accountId) ?? -1],
          );
          if (accountRows.isEmpty) return null;
          final account = accountRows.single;
          final mode = '${input['mode'] ?? 'itv'}'.toLowerCase();
          final accountAction = switch (mode) {
            'vod' => 'vod',
            'series' => 'series',
            _ => 'itv',
          };
          final bookmarkCategoryId = '${input['bookmarkCategoryId'] ?? ''}'
              .trim();
          if (bookmarkCategoryId.isNotEmpty &&
              connection.query('SELECT id FROM BookmarkCategory WHERE id = ?', [
                int.tryParse(bookmarkCategoryId) ?? -1,
              ]).isEmpty) {
            return null;
          }
          final categoryId = '${input['categoryId'] ?? ''}'.trim();
          final categoryTable = switch (accountAction) {
            'vod' => 'VodCategory',
            'series' => 'SeriesCategory',
            _ => 'Category',
          };
          final categoryRows = categoryId.isEmpty
              ? const <Map<String, Object?>>[]
              : connection.query(
                  'SELECT title FROM $categoryTable WHERE id = ? LIMIT 1',
                  [int.tryParse(categoryId) ?? -1],
                );
          final accountName = '${account['accountName'] ?? ''}';
          final existing = connection.query(
            'SELECT id FROM Bookmark WHERE accountName = ? AND channelId = ? AND accountAction = ? LIMIT 1',
            [accountName, channelId, accountAction],
          );
          if (existing.isNotEmpty) {
            return {
              'action': 'exists',
              'bookmarkId': '${existing.single['id']}',
            };
          }
          final channel = <String, Object?>{
            'channelId': channelId,
            'name': name,
            'cmd': '${input['cmd'] ?? ''}',
            'logo': '${input['logo'] ?? ''}',
            'drmType': '${input['drmType'] ?? ''}',
            'drmLicenseUrl': '${input['drmLicenseUrl'] ?? ''}',
            'clearKeysJson': '${input['clearKeysJson'] ?? ''}',
            'inputstreamaddon': '${input['inputstreamaddon'] ?? ''}',
            'manifestType': '${input['manifestType'] ?? ''}',
          };
          connection.execute(
            'INSERT INTO Bookmark(accountName, categoryTitle, channelId, channelName, logo, cmd, serverPortalUrl, categoryId, accountAction, drmType, drmLicenseUrl, clearKeysJson, inputstreamaddon, manifestType, categoryJson, channelJson) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              accountName,
              categoryRows.isEmpty
                  ? ''
                  : '${categoryRows.single['title'] ?? ''}',
              channelId,
              name,
              '${input['logo'] ?? ''}',
              '${input['cmd'] ?? ''}',
              '${account['serverPortalUrl'] ?? account['url'] ?? ''}',
              bookmarkCategoryId.isEmpty ? null : bookmarkCategoryId,
              accountAction,
              '${input['drmType'] ?? ''}',
              '${input['drmLicenseUrl'] ?? ''}',
              '${input['clearKeysJson'] ?? ''}',
              '${input['inputstreamaddon'] ?? ''}',
              '${input['manifestType'] ?? ''}',
              categoryRows.isEmpty
                  ? ''
                  : jsonEncode({
                      'dbId': categoryId,
                      'title': categoryRows.single['title'],
                    }),
              jsonEncode(channel),
            ],
          );
          final id = connection
              .query('SELECT last_insert_rowid() AS id')
              .single['id'];
          return {'action': 'saved', 'bookmarkId': '$id'};
        },
        deleteBookmark: (id) => connection.transaction(() {
          connection.execute('DELETE FROM Bookmark WHERE id = ?', [
            int.tryParse(id) ?? -1,
          ]);
          connection.execute(
            'DELETE FROM BookmarkOrder WHERE bookmark_db_id = ?',
            [id],
          );
        }),
        saveBookmarkOrders: (orders) => connection.transaction(() {
          for (final entry in orders.entries) {
            connection.execute(
              'DELETE FROM BookmarkOrder WHERE bookmark_db_id = ?',
              [entry.key],
            );
            connection.execute(
              'INSERT INTO BookmarkOrder(bookmark_db_id, category_id, display_order) VALUES (?, ?, ?)',
              [entry.key, null, entry.value],
            );
          }
        }),
      );
      final result = handler.handle(
        method: request.method,
        requestTarget: request.requestedUri.toString(),
        body: requestBody,
      );
      return Response(
        result.statusCode,
        body: result.body,
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    final settingsHandler = DesktopApiSettingsShelfHandler(settings: settings);
    final configHandler = ConfigJsonShelfHandler(
      ConfigJsonHttpHandler(
        readConfiguration: settings.read,
        saveConfiguration: (configuration) {
          final editable = <String, Object?>{
            for (final field in const ['wideView', 'enableThumbnails'])
              if (configuration[field] is bool) field: configuration[field],
          };
          if (editable.isNotEmpty) settings.save(editable);
        },
      ),
    );
    DesktopShelfServer? server;
    Future<void> startServer() async => server!.start();
    Future<void> stopServer() async => server!.stop();
    final controlService = DesktopServerControlService(
      addressing: addressing,
      isRunning: () => server?.isRunning ?? false,
      start: startServer,
      stop: stopServer,
    );
    final serverControl = DesktopServerControlShelfHandler(
      control: controlService,
    );
    Future<String?> updateLanAccess(bool enabled) async {
      final currentServer = server;
      final wasRunning = currentServer?.isRunning ?? false;
      final key = enabled ? lanAccess.enableAndCreateAccessKey() : null;
      if (!enabled) lanAccess.disable();
      if (!wasRunning || currentServer == null) return key;
      await currentServer.stop();
      try {
        await currentServer.start();
        return key;
      } on Object {
        if (enabled) lanAccess.disable();
        try {
          await currentServer.start();
        } on Object {
          // Preserve the original listener error.
        }
        rethrow;
      }
    }

    final lanHandler = DesktopLanAccessShelfHandler(
      isEnabled: () => lanAccess.isEnabled,
      setEnabled: updateLanAccess,
    );
    Future<Response> watchingNowApi(Request request) async {
      final method = request.method.toUpperCase();
      final query = request.requestedUri.queryParameters;
      if (request.requestedUri.path == '/api/v1/watching-now') {
        if (method == 'DELETE') {
          final playbackId = query['playbackId']?.trim() ?? '';
          if (playbackId.isEmpty) {
            return Response(
              400,
              body: jsonEncode({'error': 'playbackId is required'}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          final selection = const DesktopWatchingNowPlaybackStore().resolve(
            playbackId,
          );
          if (selection == null ||
              selection.episodeId.isEmpty ||
              (selection.mode != 'series' && selection.mode != 'vod')) {
            return Response(
              404,
              body: jsonEncode({'error': 'Watching item not found or expired'}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          if (selection.mode == 'series') {
            connection.transaction(() {
              connection.execute(
                "DELETE FROM SeriesWatchState WHERE accountId = ? AND COALESCE(mode, 'series') = 'series' AND seriesId = ?",
                [selection.accountId, selection.seriesId],
              );
              connection.execute(
                'DELETE FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND seriesId = ?',
                [selection.accountId, selection.seriesId],
              );
            });
          } else {
            connection.execute(
              'DELETE FROM VodWatchState WHERE accountId = ? AND categoryId = ? AND vodId = ?',
              [selection.accountId, selection.categoryId, selection.episodeId],
            );
          }
          return Response.ok(
            jsonEncode({'status': 'ok'}),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        if (method != 'GET') {
          return Response(405, headers: const {'Allow': 'GET,DELETE'});
        }
        final offset = int.tryParse(query['offset'] ?? '0');
        final limit = int.tryParse(query['limit'] ?? '100');
        if (offset == null ||
            offset < 0 ||
            limit == null ||
            limit < 1 ||
            limit > 200) {
          return Response(
            400,
            body: jsonEncode({
              'error': 'offset must be non-negative and limit must be 1-200',
            }),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        final result = const WatchingNowSeriesApi().list(
          rows: _legacyWatchingNowRows(connection),
          offset: offset,
          limit: limit,
          search: query['search'] ?? '',
        );
        final search = (query['search'] ?? '').trim().toLowerCase();
        final vodRows =
            connection
                .query(
                  'SELECT s.accountId, a.accountName, a.type AS accountType, '
                  's.categoryId, s.vodId, s.vodName, s.vodLogo, s.vodCmd, s.updatedAt, '
                  'c.name AS cachedName, c.logo AS cachedLogo, c.extraJson, '
                  'cat.id AS categoryDbId FROM VodWatchState s '
                  'JOIN Account a ON a.id = s.accountId '
                  'LEFT JOIN VodChannel c ON c.accountId = s.accountId AND c.channelId = s.vodId '
                  'LEFT JOIN VodCategory cat ON cat.accountId = s.accountId AND cat.categoryId = s.categoryId '
                  'ORDER BY s.updatedAt DESC, s.id',
                )
                .where((row) {
                  if (search.isEmpty) return true;
                  return '${row['vodName'] ?? row['cachedName'] ?? ''}'
                          .toLowerCase()
                          .contains(search) ||
                      '${row['accountName'] ?? ''}'.toLowerCase().contains(
                        search,
                      );
                })
                .toList()
              ..sort((left, right) {
                final byUpdated = _asInt(right['updatedAt'])
                    .compareTo(_asInt(left['updatedAt']));
                if (byUpdated != 0) return byUpdated;
                final leftName =
                    '${left['vodName'] ?? left['cachedName'] ?? ''}';
                final rightName =
                    '${right['vodName'] ?? right['cachedName'] ?? ''}';
                return leftName.toLowerCase().compareTo(
                  rightName.toLowerCase(),
                );
              });
        final vodPage = vodRows.skip(offset).take(limit);
        final vodItems = [
          for (final row in vodPage)
            () {
              final extra =
                  _decodeObject(row['extraJson']?.toString()) ?? const {};
              final vodId = '${row['vodId'] ?? ''}';
              final name = '${row['vodName'] ?? ''}'.trim().isNotEmpty
                  ? '${row['vodName']}'
                  : '${row['cachedName'] ?? vodId}';
              final logo = '${row['vodLogo'] ?? ''}'.trim().isNotEmpty
                  ? '${row['vodLogo']}'
                  : '${row['cachedLogo'] ?? ''}';
              final channel = CatalogueChannel(
                channelId: vodId,
                dbId: '',
                categoryId: '${row['categoryId'] ?? ''}',
                name: name,
                command: '${row['vodCmd'] ?? ''}',
                logo: logo,
                description: '${extra['plot'] ?? ''}',
                rating: '${extra['rating'] ?? ''}',
                releaseDate: '${extra['releaseDate'] ?? ''}',
                extraJson: row['extraJson']?.toString(),
              );
              final playbackId = const DesktopWatchingNowPlaybackStore()
                  .registerVod(
                    accountId: '${row['accountId'] ?? ''}',
                    categoryId: '${row['categoryId'] ?? ''}',
                    categoryDbId:
                        '${row['categoryDbId'] ?? row['categoryId'] ?? ''}',
                    channel: channel,
                  );
              return {
                'accountName': '${row['accountName'] ?? ''}',
                'vodName': vodId == name ? '' : name,
                'vodLogo': logo,
                'plot': '${extra['plot'] ?? ''}',
                'releaseDate': '${extra['releaseDate'] ?? ''}',
                'rating': '${extra['rating'] ?? ''}',
                'duration': '${extra['duration'] ?? ''}',
                'updatedAt': _asInt(row['updatedAt']),
                if (playbackId.isNotEmpty) 'playbackId': playbackId,
              };
            }(),
        ];
        return Response(
          200,
          body: jsonEncode({
            'series': result['series'],
            'vod': vodItems,
            'offset': offset,
            'limit': limit,
            'hasMoreSeries': result['hasMoreSeries'],
            'hasMoreVod': vodRows.length > offset + limit,
          }),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      if (request.requestedUri.path == '/api/v1/watching-now/episodes') {
        if (method != 'GET' && method != 'POST') {
          return Response(405, headers: const {'Allow': 'GET,POST'});
        }
        final playbackId = query['playbackId']?.trim() ?? '';
        final offset = int.tryParse(query['offset'] ?? '0');
        final limit = int.tryParse(query['limit'] ?? '100');
        if (playbackId.isEmpty ||
            offset == null ||
            offset < 0 ||
            limit == null ||
            limit < 1 ||
            limit > 200) {
          return Response(
            400,
            body: jsonEncode({
              'error': 'playbackId and bounded pagination are required',
            }),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        final episodeSelection = const DesktopWatchingNowPlaybackStore()
            .resolve(playbackId);
        if (episodeSelection == null || episodeSelection.mode != 'series') {
          return Response(
            404,
            body: jsonEncode({'error': 'Watching series not found or expired'}),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        if (method == 'POST') {
          try {
            final refreshed = await watchingNowEpisodeReload.reload(
              accountId: episodeSelection.accountId,
              categoryId: episodeSelection.categoryId,
              seriesId: episodeSelection.seriesId,
            );
            final states = connection.query(
              "SELECT episodeId, season FROM SeriesWatchState WHERE accountId = ? "
              "AND COALESCE(mode, 'series') = 'series' AND seriesId = ?",
              [episodeSelection.accountId, episodeSelection.seriesId],
            );
            final series = episodeSelection;
            final items = [
              for (final row in refreshed)
                () {
                  final episode = CatalogueChannel(
                    channelId: '${row['channelId'] ?? ''}',
                    name: '${row['name'] ?? ''}',
                    categoryId: episodeSelection.categoryId,
                    command: '${row['cmd'] ?? ''}',
                    logo: '${row['logo'] ?? ''}',
                    season: '${row['season'] ?? ''}',
                    episodeNumber: '${row['episodeNum'] ?? ''}',
                    description: '${row['description'] ?? ''}',
                    rating: '${row['rating'] ?? ''}',
                    releaseDate: '${row['releaseDate'] ?? ''}',
                  );
                  final watched = states.any(
                    (state) =>
                        '${state['episodeId'] ?? ''}' == episode.channelId &&
                        _digits('${state['season'] ?? ''}') ==
                            _digits(episode.season ?? ''),
                  );
                  final resultEpisode = CatalogueChannel(
                    channelId: episode.channelId,
                    name: episode.name,
                    categoryId: episode.categoryId,
                    command: episode.command,
                    logo: episode.logo,
                    season: episode.season,
                    episodeNumber: episode.episodeNumber,
                    description: episode.description,
                    rating: episode.rating,
                    releaseDate: episode.releaseDate,
                    watched: watched,
                  );
                  return const DesktopApiDtos().watchingEpisode(
                    resultEpisode,
                    const DesktopWatchingNowPlaybackStore().registerEpisode(
                      series,
                      resultEpisode,
                    ),
                  );
                }(),
            ];
            return Response.ok(
              jsonEncode({'items': items, 'hasMore': false}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          } on UnsupportedError catch (error) {
            return Response(
              501,
              body: jsonEncode({'error': error.message}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          } on Object {
            return Response(
              502,
              body: jsonEncode({'error': 'Unable to reload provider episodes'}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
        }
        final selection = const DesktopWatchingNowPlaybackStore().resolve(
          playbackId,
        );
        if (selection == null || selection.mode != 'series') {
          return Response(
            404,
            body: jsonEncode({'error': 'Watching series not found or expired'}),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        final account = connection.query(
          'SELECT cacheEnabled FROM Account WHERE id = ?',
          [int.tryParse(selection.accountId) ?? -1],
        );
        var episodeRows = connection.query(
          'SELECT id, channelId, categoryId, name, cmd, logo, extraJson, season, episodeNum '
          'FROM SeriesEpisode WHERE accountId = ? AND seriesId = ? AND '
          '(categoryId = ? OR categoryId = CAST(? AS TEXT)) ORDER BY '
          'CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
          [
            selection.accountId,
            selection.seriesId,
            selection.categoryId,
            int.tryParse(selection.categoryId) ?? -1,
          ],
        );
        if (episodeRows.isEmpty && account.isNotEmpty) {
          try {
            final liveRows = await watchingNowEpisodeReload.reload(
              accountId: selection.accountId,
              categoryId: selection.categoryId,
              seriesId: selection.seriesId,
            );
            episodeRows = [
              for (final row in liveRows)
                <String, Object?>{
                  'id': '',
                  'channelId': row['channelId'] ?? '',
                  'categoryId': row['categoryId'] ?? selection.categoryId,
                  'name': row['name'] ?? '',
                  'cmd': row['cmd'] ?? '',
                  'logo': row['logo'] ?? '',
                  'extraJson': row['extraJson'] ?? '',
                  'season': row['season'] ?? '',
                  'episodeNum': row['episodeNum'] ?? '',
                },
            ];
          } on Object {
            episodeRows = [];
          }
        }
        final states = connection.query(
          "SELECT episodeId, season FROM SeriesWatchState WHERE accountId = ? "
          "AND COALESCE(mode, 'series') = 'series' AND seriesId = ?",
          [selection.accountId, selection.seriesId],
        );
        final episodes = [
          for (final row in episodeRows)
            CatalogueChannel(
              dbId: '${row['id'] ?? ''}',
              channelId: '${row['channelId'] ?? ''}',
              categoryId: '${row['categoryId'] ?? ''}',
              name: '${row['name'] ?? ''}',
              command: '${row['cmd'] ?? ''}',
              logo: '${row['logo'] ?? ''}',
              season: '${row['season'] ?? ''}',
              episodeNumber: '${row['episodeNum'] ?? ''}',
              extraJson: row['extraJson']?.toString(),
              watched: states.any(
                (state) =>
                    '${state['episodeId'] ?? ''}' ==
                        '${row['channelId'] ?? ''}' &&
                    _digits('${state['season'] ?? ''}') ==
                        _digits('${row['season'] ?? ''}'),
              ),
            ),
        ];
        final result = const WatchingNowEpisodesService().list(
          playbackId: playbackId,
          episodes: episodes,
          offset: offset,
          limit: limit,
        );
        if (result == null) {
          return Response(
            404,
            body: jsonEncode({'error': 'Watching series not found or expired'}),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        return Response.ok(
          jsonEncode(result),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      if (request.requestedUri.path == '/api/v1/watching-now/action' ||
          request.requestedUri.path == '/api/v1/watching-now/details') {
        final isAction =
            request.requestedUri.path == '/api/v1/watching-now/action';
        if (isAction && method != 'POST') {
          return Response(405, headers: const {'Allow': 'POST'});
        }
        if (!isAction && method != 'GET') {
          return Response(405, headers: const {'Allow': 'GET'});
        }
        if (!isAction) {
          final playbackId = query['playbackId']?.trim() ?? '';
          final selection = const DesktopWatchingNowPlaybackStore().resolve(
            playbackId,
          );
          if (selection == null || selection.mode != 'series') {
            return Response(
              404,
              body: jsonEncode({
                'error': 'Watching series not found or expired',
              }),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          final seriesId = _canonicalSeriesId(selection.seriesId);
          final seriesRows = connection.query(
            'SELECT name, logo, extraJson FROM SeriesChannel '
            'WHERE accountId = ? AND channelId = ? ORDER BY id LIMIT 1',
            [selection.accountId, seriesId],
          );
          final seriesRow = seriesRows.firstOrNull;
          final metadata =
              _decodeObject(seriesRow?['extraJson']?.toString()) ??
              const <String, Object?>{};
          final rawEpisodes = metadata['episodesMeta'];
          final episodesMeta = rawEpisodes is List
              ? rawEpisodes
              : connection
                    .query(
                      'SELECT channelId, name, season, episodeNum, logo, '
                      'description, releaseDate, rating, duration FROM SeriesEpisode '
                      'WHERE accountId = ? AND seriesId = ? AND '
                      '(categoryId = ? OR categoryId = ?) ORDER BY '
                      'CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
                      [
                        selection.accountId,
                        seriesId,
                        selection.categoryId,
                        selection.categoryDbId,
                      ],
                    )
                    .map(
                      (row) => <String, Object?>{
                        'id': '${row['channelId'] ?? ''}',
                        'name': '${row['name'] ?? ''}',
                        'season': '${row['season'] ?? ''}',
                        'episode': '${row['episodeNum'] ?? ''}',
                        'poster': '${row['logo'] ?? ''}',
                        'plot': '${row['description'] ?? ''}',
                        'releaseDate': '${row['releaseDate'] ?? ''}',
                        'rating': '${row['rating'] ?? ''}',
                        'duration': '${row['duration'] ?? ''}',
                      },
                    )
                    .toList(growable: false);
          final external = await lookupExternalMetadata(
            selection.seriesTitle,
            moviePreferred: false,
            hints: [selection.seriesTitle],
          );
          String textValue(Object? value) => value == null ? '' : '$value';
          String firstValue(Object? value, String fallback) =>
              value is String && value.trim().isNotEmpty ? value : fallback;
          final externalEpisodesMeta = external['episodesMeta'];
          return Response.ok(
            jsonEncode({
              'name': firstValue(
                external['name'],
                firstValue(seriesRow?['name'], selection.seriesTitle),
              ),
              'poster': firstValue(
                external['cover'],
                firstValue(seriesRow?['logo'], selection.seriesPoster),
              ),
              'plot': firstValue(external['plot'], textValue(metadata['plot'])),
              'rating': firstValue(
                external['rating'],
                textValue(metadata['rating']),
              ),
              'genre': firstValue(
                external['genre'],
                textValue(metadata['genre']),
              ),
              'releaseDate': firstValue(
                external['releaseDate'],
                textValue(metadata['releaseDate']),
              ),
              'episodesMeta':
                  externalEpisodesMeta is List &&
                      externalEpisodesMeta.isNotEmpty
                  ? externalEpisodesMeta
                  : episodesMeta,
            }),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        if (isAction) {
          final body = BytesBuilder(copy: false);
          await for (final chunk in request.read()) {
            if (body.length + chunk.length > 8 * 1024 * 1024) {
              return Response(
                413,
                body: jsonEncode({'error': 'Request body is too large'}),
                headers: const {
                  'Content-Type': 'application/json; charset=utf-8',
                },
              );
            }
            body.add(chunk);
          }
          final Map<String, dynamic> value;
          try {
            final decoded = jsonDecode(utf8.decode(body.takeBytes()));
            if (decoded is! Map<String, dynamic>) throw const FormatException();
            value = decoded;
          } on FormatException {
            return Response(
              400,
              body: jsonEncode({
                'error': 'A valid JSON request body is required',
              }),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          if (value.keys.any(
            (key) => !{'playbackId', 'action'}.contains(key),
          )) {
            return Response(
              400,
              body: jsonEncode({
                'error': 'Unsupported Watching Now action field',
              }),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          final playbackId = value['playbackId']?.toString().trim() ?? '';
          final action = value['action']?.toString().trim() ?? '';
          if (playbackId.isEmpty || !{'save', 'remove'}.contains(action)) {
            return Response(
              400,
              body: jsonEncode({
                'error': 'playbackId and a valid action are required',
              }),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          final selection = const DesktopWatchingNowPlaybackStore().resolve(
            playbackId,
          );
          if (selection == null ||
              selection.episodeId.isEmpty ||
              (selection.mode != 'series' && selection.mode != 'vod')) {
            return Response(
              404,
              body: jsonEncode({'error': 'Watching item not found or expired'}),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
              },
            );
          }
          if (action == 'save' && selection.mode == 'series') {
            final categoryId = _watchingProviderCategory(
              {
                'categoryId': selection.categoryId,
                'seriesCategorySnapshot': '',
              },
              connection.query(
                'SELECT id, categoryId, title FROM SeriesCategory WHERE accountId = ?',
                [selection.accountId],
              ),
            );
            final seriesId = _canonicalSeriesId(selection.seriesId);
            final episode = selection.channel;
            final episodeId = selection.episodeId;
            final persistedEpisodeRows = connection.query(
              'SELECT channelId, name, cmd, season, episodeNum, logo, extraJson '
              'FROM SeriesEpisode WHERE accountId = ? AND seriesId = ? '
              'AND channelId = ? AND (categoryId = ? OR categoryId = ?) '
              'ORDER BY id LIMIT 1',
              [
                selection.accountId,
                seriesId,
                episodeId,
                categoryId,
                selection.categoryDbId,
              ],
            );
            final persistedEpisode = persistedEpisodeRows.isEmpty
                ? const <String, Object?>{}
                : persistedEpisodeRows.single;
            final episodeName =
                episode?.name ?? '${persistedEpisode['name'] ?? ''}';
            final season =
                episode?.season ??
                '${persistedEpisode['season'] ?? selection.season}';
            final episodeNumber =
                episode?.episodeNumber ??
                (selection.episodeNum > 0
                    ? '${selection.episodeNum}'
                    : '${persistedEpisode['episodeNum'] ?? ''}');
            final episodeNum = int.tryParse(_digits(episodeNumber)) ?? 0;
            final seriesTitle = selection.seriesTitle.trim().isNotEmpty
                ? selection.seriesTitle
                : seriesId;
            final seriesPoster = selection.seriesPoster;
            connection.transaction(() {
              final category = connection.query(
                'SELECT id, categoryId, title FROM SeriesCategory '
                'WHERE accountId = ? AND (categoryId = ? OR id = ?) ORDER BY id LIMIT 1',
                [
                  selection.accountId,
                  categoryId,
                  int.tryParse(selection.categoryDbId) ?? -1,
                ],
              );
              final categorySnapshot = category.isEmpty
                  ? ''
                  : jsonEncode({
                      'dbId': '${category.single['id']}',
                      'categoryId':
                          '${category.single['categoryId'] ?? categoryId}',
                      'title': '${category.single['title'] ?? ''}',
                    });
              final seriesChannel = connection.query(
                'SELECT channelId, name, logo, extraJson FROM SeriesChannel '
                'WHERE accountId = ? AND channelId = ? ORDER BY id LIMIT 1',
                [selection.accountId, seriesId],
              );
              final channelSnapshot = seriesChannel.isEmpty
                  ? jsonEncode({
                      'channelId': seriesId,
                      'name': seriesTitle,
                      'logo': seriesPoster,
                    })
                  : jsonEncode({
                      'channelId':
                          '${seriesChannel.single['channelId'] ?? seriesId}',
                      'name': '${seriesChannel.single['name'] ?? seriesTitle}',
                      'logo': '${seriesChannel.single['logo'] ?? seriesPoster}',
                      'extraJson': '${seriesChannel.single['extraJson'] ?? ''}',
                    });
              final episodeRows = connection.query(
                'SELECT channelId, name, cmd, season, episodeNum, logo, '
                'description, releaseDate, rating, duration, extraJson '
                'FROM SeriesEpisode WHERE accountId = ? AND seriesId = ? '
                'AND (categoryId = ? OR categoryId = ?) '
                'ORDER BY CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
                [
                  selection.accountId,
                  seriesId,
                  categoryId,
                  selection.categoryDbId,
                ],
              );
              final episodeObjects = [
                for (final row in episodeRows)
                  {
                    'channelId': '${row['channelId'] ?? ''}',
                    'name': '${row['name'] ?? ''}',
                    'cmd': '${row['cmd'] ?? ''}',
                    'season': '${row['season'] ?? ''}',
                    'episodeNum': '${row['episodeNum'] ?? ''}',
                    'logo': '${row['logo'] ?? ''}',
                    'description': '${row['description'] ?? ''}',
                    'releaseDate': '${row['releaseDate'] ?? ''}',
                    'rating': '${row['rating'] ?? ''}',
                    'duration': '${row['duration'] ?? ''}',
                    'extraJson': '${row['extraJson'] ?? ''}',
                  },
              ];
              final selectedEpisode = episodeObjects
                  .where((row) => '${row['channelId']}' == episodeId)
                  .firstOrNull;
              final resolvedEpisode =
                  selectedEpisode ??
                  (persistedEpisode.isNotEmpty
                      ? {
                          'channelId':
                              '${persistedEpisode['channelId'] ?? episodeId}',
                          'name': episodeName,
                          'cmd': '${persistedEpisode['cmd'] ?? ''}',
                          'season': season,
                          'episodeNum': episodeNumber,
                          'logo': '${persistedEpisode['logo'] ?? ''}',
                          'extraJson': '${persistedEpisode['extraJson'] ?? ''}',
                        }
                      : {
                          'channelId': episodeId,
                          'name': episodeName,
                          'cmd': episode?.command ?? '',
                          'season': season,
                          'episodeNum': episodeNumber,
                          'logo': episode?.logo ?? '',
                          'extraJson': episode?.extraJson ?? '',
                        });
              final now = DateTime.now().millisecondsSinceEpoch;
              final existing = connection.query(
                "SELECT id FROM SeriesWatchState WHERE accountId = ? AND COALESCE(mode, 'series') = 'series' "
                'AND categoryId = ? AND seriesId = ? LIMIT 1',
                [selection.accountId, categoryId, seriesId],
              );
              final values = [
                selection.accountId,
                'series',
                categoryId,
                seriesId,
                episodeId,
                episodeName,
                season,
                episodeNum,
                now,
                'MANUAL',
                categorySnapshot,
                channelSnapshot,
                jsonEncode(resolvedEpisode),
              ];
              if (existing.isEmpty) {
                connection.execute(
                  'INSERT INTO SeriesWatchState(accountId, mode, categoryId, '
                  'seriesId, episodeId, episodeName, season, episodeNum, updatedAt, '
                  'source, seriesCategorySnapshot, seriesChannelSnapshot, seriesEpisodeSnapshot) '
                  'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                  values,
                );
              } else {
                connection.execute(
                  'UPDATE SeriesWatchState SET episodeId = ?, episodeName = ?, '
                  'season = ?, episodeNum = ?, updatedAt = ?, source = ?, '
                  'seriesCategorySnapshot = ?, seriesChannelSnapshot = ?, '
                  'seriesEpisodeSnapshot = ? WHERE id = ?',
                  [...values.skip(4).take(9), existing.single['id']],
                );
              }
              if (episodeObjects.isNotEmpty) {
                final snapshot = connection.query(
                  'SELECT id FROM SeriesWatchingNowSnapshot WHERE accountId = ? '
                  'AND categoryId = ? AND seriesId = ? LIMIT 1',
                  [selection.accountId, categoryId, seriesId],
                );
                final snapshotValues = [
                  selection.categoryDbId,
                  seriesTitle,
                  seriesPoster,
                  jsonEncode(episodeObjects),
                  now,
                ];
                if (snapshot.isEmpty) {
                  connection.execute(
                    'INSERT INTO SeriesWatchingNowSnapshot(accountId, categoryId, '
                    'seriesId, categoryDbId, seriesTitle, seriesPoster, episodesJson, updatedAt) '
                    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                    [
                      selection.accountId,
                      categoryId,
                      seriesId,
                      ...snapshotValues,
                    ],
                  );
                } else {
                  connection.execute(
                    'UPDATE SeriesWatchingNowSnapshot SET categoryDbId = ?, '
                    'seriesTitle = ?, seriesPoster = ?, episodesJson = ?, updatedAt = ? WHERE id = ?',
                    [...snapshotValues, snapshot.single['id']],
                  );
                }
              }
            });
          }
          if (action == 'remove' && selection.mode == 'series') {
            connection.transaction(() {
              connection.execute(
                "DELETE FROM SeriesWatchState WHERE accountId = ? AND COALESCE(mode, 'series') = 'series' AND seriesId = ?",
                [selection.accountId, selection.seriesId],
              );
              connection.execute(
                'DELETE FROM SeriesWatchingNowSnapshot WHERE accountId = ? AND seriesId = ?',
                [selection.accountId, selection.seriesId],
              );
            });
          } else if (action == 'remove') {
            connection.execute(
              'DELETE FROM VodWatchState WHERE accountId = ? AND categoryId = ? AND vodId = ?',
              [selection.accountId, selection.categoryId, selection.episodeId],
            );
          } else if (action == 'save' && selection.mode == 'vod') {
            final channel = selection.channel;
            if (channel == null) {
              return Response(
                400,
                body: jsonEncode({'error': 'Unsupported Watching Now item'}),
                headers: const {
                  'Content-Type': 'application/json; charset=utf-8',
                },
              );
            }
            final existing = connection.query(
              'SELECT id FROM VodWatchState WHERE accountId = ? AND categoryId = ? AND vodId = ? LIMIT 1',
              [selection.accountId, selection.categoryId, selection.episodeId],
            );
            final values = [
              channel.name,
              channel.command ?? '',
              channel.logo ?? '',
              DateTime.now().millisecondsSinceEpoch,
            ];
            if (existing.isEmpty) {
              connection.execute(
                'INSERT INTO VodWatchState(accountId, categoryId, vodId, vodName, vodCmd, vodLogo, updatedAt) '
                'VALUES (?, ?, ?, ?, ?, ?, ?)',
                [
                  selection.accountId,
                  selection.categoryId,
                  selection.episodeId,
                  ...values,
                ],
              );
            } else {
              connection.execute(
                'UPDATE VodWatchState SET vodName = ?, vodCmd = ?, vodLogo = ?, updatedAt = ? WHERE id = ?',
                [...values, existing.single['id']],
              );
            }
          }
          return Response.ok(
            jsonEncode({'status': 'ok'}),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        return Response(
          400,
          body: jsonEncode({'error': 'Unsupported Watching Now item'}),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      return Response(
        404,
        body: jsonEncode({'error': 'Unknown watching-now endpoint'}),
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    FutureOr<Response> apiGateway(Request request) {
      final path = request.requestedUri.path;
      if (path == '/api/v1/health') {
        if (request.method.toUpperCase() != 'GET') {
          return Response(405, headers: const {'Allow': 'GET'});
        }
        return Response.ok(
          jsonEncode({'status': 'ok', 'apiVersion': 'v1'}),
          headers: const {
            'Content-Type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store',
          },
        );
      }
      if (path == '/api/v1/remote-sync') return remoteSync.gateway(request);
      if (path == '/api/v1/accounts/import') {
        return accountImportHandler.call(request);
      }
      if (path == '/api/v1/cache-reloads' ||
          path.startsWith('/api/v1/cache-reloads/')) {
        return cacheReloadsHandler.call(request);
      }
      if (path == '/api/v1/epg/live') return epg.live(request);
      if (path == '/api/v1/epg/player') return epg.player(request);
      if (path == '/api/v1/player') return player.handle(request);
      if (path == '/api/v1/filter-lock' ||
          path == '/api/v1/filter-lock/filters') {
        return filterLock.call(request);
      }
      if (path == '/api/v1/cache' || path == '/api/v1/watching-now/history') {
        return cacheClear.call(request);
      }
      if (path == '/api/v1/backups/current') return backups.call(request);
      if (path == '/api/v1/about' || path == '/api/v1/logs') {
        return diagnostics.call(request);
      }
      if (path == '/api/v1/bookmark-categories') {
        return bookmarkCategoriesHandler.call(request);
      }
      if (path == '/api/v1/bookmarks/recent') {
        return recentBookmarksHandler.call(request);
      }
      if (path == '/api/v1/bookmarks') {
        return bookmarksHandler.call(request);
      }
      if (path == '/api/v1/translations') {
        final result = translationGateway.handle(
          method: request.method,
          requestTarget: request.requestedUri.toString(),
        );
        return Response(
          result.statusCode,
          body: result.body,
          headers: result.headers,
        );
      }
      if (path == '/api/v1/series/episodes') {
        return legacySeriesEpisodes(request);
      }
      if (path == '/api/v1/series/details') {
        return legacySeriesDetails(request);
      }
      if (path == '/api/v1/vod/details') return legacyVodDetails(request);
      if (path == '/api/v1/series/binge-watch') {
        return bingeWatch.create(request);
      }
      if (path == '/api/v1/watching-now' ||
          path == '/api/v1/watching-now/episodes' ||
          path == '/api/v1/watching-now/action' ||
          path == '/api/v1/watching-now/details') {
        return watchingNowApi(request);
      }
      if (path == '/api/v1/settings') return settingsHandler.call(request);
      if (path == '/api/v1/settings/server') {
        return serverControl.call(request);
      }
      if (path == '/api/v1/settings/lan') return lanHandler.call(request);
      if (path == '/api/v1/config') return configHandler.call(request);
      if (path == '/api/v1/categories' ||
          path == '/api/v1/channels' ||
          path == '/api/v1/categories/remove') {
        return catalogHandler.call(request);
      }
      if (path == '/api/v1/publication') {
        return publicationHandler.call(request);
      }
      if (path == '/api/v1/accounts' || path.startsWith('/api/v1/accounts/')) {
        final verifyMacMatch = RegExp(r'^/api/v1/accounts/([^/]+)/verify-mac$')
            .firstMatch(path);
        if (verifyMacMatch != null) {
          return macVerificationHandler.call(
            request,
            Uri.decodeComponent(verifyMacMatch.group(1)!),
          );
        }
        return accountHandler.call(request);
      }
      return fallback(request);
    }

    final proxyHandler = HttpProxyStreamShelfHandler(externalProxy).call;
    final router = DesktopBackendShelfRouter(
      playback: null,
      playbackRoutes: {
        '/player': player.handle,
        '/player/*': player.handle,
        '/proxy-stream': proxyHandler,
        '/proxy-stream/*': proxyHandler,
        '/provider-playback/*': providerPlaybackProxy.handle,
        '/remote-sync/*': remoteSync.httpHandler.call,
        '/bingewatch.m3u8': bingeWatch.playbackHandler,
        '/bingwatch/*': bingeWatch.playbackHandler,
        '/bingwatch': bingeWatch.playbackHandler,
        '/iptv.m3u8': iptvPublicationHandler,
        '/iptv.m3u': iptvPublicationHandler,
        '/playlist.m3u8': m3u8PlaylistHandler,
        '/bookmarks.m3u8': publishedBookmarksHandler,
        '/bookmarkEntry.ts': publishedBookmarksHandler,
      },
      desktopApiGateway: apiGateway,
      legacyRoutes: {
        '/player': player.handle,
        '/player/*': player.handle,
        '/accounts': legacyAccounts,
        '/categories': legacyCategories,
        '/channels': legacyChannels,
        '/watchingNow': legacyWatchingNow,
        '/watchingNowSeriesEpisodes': legacyWatchingNowSeriesEpisodes,
        '/seriesEpisodes': legacySeriesEpisodes,
        '/vodDetails': legacyVodDetails,
        '/seriesDetails': legacySeriesDetails,
        '/watchingNowVod': legacyWatchingNowVod,
        '/watchingNowVodAction': legacyWatchingNowVodAction,
        '/liveGuide': epg.live,
        '/playerEpg': epg.player,
        '/bingeWatchSession': bingeWatch.create,
        '/watchingNowSeriesAction': legacyWatchingNowSeriesAction,
        '/bookmarks': legacyBookmarks,
        '/config': configHandler.call,
      },
      assets: StaticAssetHttpServer.bundled(readAsset: readAsset),
    );
    server = DesktopShelfServer(
      handler: (request) async {
        try {
          final path = request.requestedUri.path;
          if (!path.startsWith('/api/v1/') &&
              !path.startsWith('/remote-sync/')) {
            diagnostics.appendWebLog('${request.method} $path');
          }
          return await router.call(request);
        } on Object catch (error) {
          diagnostics.appendAppLog('Shelf request failed: $error');
          rethrow;
        }
      },
      addressing: addressing,
      accessPolicy: LanAccessPolicy(
        isEnabled: () => lanAccess.isEnabled,
        isPairingKeyAuthorized: lanAccess.isAuthorized,
        nowMilliseconds: () => DateTime.now().millisecondsSinceEpoch,
      ),
      apiSecurityFilter: DesktopApiSecurityFilter(apiToken),
      certificateStore: certificateStore,
    );
    return DesktopBackendServerRuntime._(
      router: router,
      server: server,
      serverControl: controlService,
      lanAccess: lanAccess,
      apiToken: apiToken,
      remoteSync: remoteSync,
      epg: epg,
      player: player,
      xtremeUncachedCategories: xtremeUncachedCategories,
      filterLock: filterLock,
      cacheClear: cacheClear,
      backups: backups,
      diagnostics: diagnostics,
      accountImport: accountImportHandler,
      macVerification: macVerificationHandler,
      cacheReloads: cacheReloadsHandler,
      cacheReloadService: cacheReloadService,
      watchingNowApi: watchingNowApi,
      watchingNowEpisodeReload: watchingNowEpisodeReload,
      externalProxy: externalProxy,
      providerHttpClient: providerHttpClient,
      ownsProviderHttpClient: providerClient == null,
      setLanAccess: updateLanAccess,
    );
  }

  Future<void> start() => server.start();

  Future<void> stop() async {
    await server.stop();
    player.close();
    remoteSync.dispose();
    cacheReloadService.close();
    await externalProxy.close();
    if (ownsProviderHttpClient) providerHttpClient.close();
  }

  Future<String?> setLanAccessEnabled(bool enabled) async {
    return _setLanAccess(enabled);
  }

  String get localBaseUrl => server.addressing.loopbackUrl;

  static Future<List<String>> _localIpv4Addresses() async => [
    for (final interface in await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    ))
      for (final address in interface.addresses) address.address,
  ];

  static String _buildPublishedPlaylist({
    required SqliteDatabase database,
    required SqliteDesktopPublicationStore publication,
    required String? requestHost,
  }) {
    final selections = publication.read();
    final accountIds = (selections['accountIds'] as List)
        .cast<String>()
        .toSet();
    final selectedCategories = <(String, String), bool>{};
    for (final row in (selections['categories'] as List).cast<Map>()) {
      selectedCategories[(
            row['accountId'] as String,
            row['category'] as String,
          )] =
          row['selected'] == true;
    }
    final selectedChannels = <(String, String, String), bool>{};
    for (final row in (selections['channels'] as List).cast<Map>()) {
      selectedChannels[(
            row['accountId'] as String,
            row['category'] as String,
            row['channelId'] as String,
          )] =
          row['selected'] == true;
    }
    final rawSources = database.query(
      "SELECT a.id, a.accountName, a.cacheEnabled, c.title AS categoryName, "
      "ch.channelId, ch.name, ch.logo, ch.cmd FROM Account a "
      "JOIN Category c ON c.accountId = a.id AND c.accountType = 'itv' "
      "JOIN Channel ch ON ch.categoryId = c.id "
      "WHERE a.type IN ('M3U8_LOCAL', 'M3U8_URL') ORDER BY a.id, c.id, ch.id",
    );
    final sourceRows =
        <String, ({String name, bool cacheEnabled, StringBuffer content})>{};
    for (final row in rawSources) {
      final id = '${row['id']}';
      final source = sourceRows.putIfAbsent(
        id,
        () => (
          name: '${row['accountName'] ?? ''}',
          cacheEnabled:
              row['cacheEnabled'] == true || '${row['cacheEnabled']}' == '1',
          content: StringBuffer('#EXTM3U\n'),
        ),
      );
      source.content
        ..write('#EXTINF:-1 group-title="')
        ..write('${row['categoryName'] ?? ''}'.replaceAll('"', '\\"'))
        ..write('" tvg-logo="')
        ..write('${row['logo'] ?? ''}'.replaceAll('"', '\\"'))
        ..write('",')
        ..writeln(row['name'] ?? '')
        ..writeln(row['cmd'] ?? '');
    }
    final sources = <PublishedM3u8Source>[
      for (final entry in sourceRows.entries)
        if (entry.value.cacheEnabled)
          PublishedM3u8Source(
            accountId: entry.key,
            name: entry.value.name,
            content: entry.value.content.toString(),
          ),
    ];
    return const M3u8PublicationService().getPublishedM3u8(
      sources: sources,
      selections: M3u8PublicationSelectionState(
        accountIds: accountIds,
        categorySelections: selectedCategories,
        channelSelections: selectedChannels,
      ),
      requestHost: requestHost ?? '',
      categoryMode: PublishedCategoryMode.fromPersistedValue(
        selections['mode'] as String?,
      ),
    );
  }

  static Future<Response> _resolvePublishedBookmarkEntry({
    required Request request,
    required DesktopPlayerRuntimeService player,
  }) async {
    final method = request.method.toUpperCase();
    if (method != 'GET' && method != 'HEAD') {
      return Response(
        HttpStatus.methodNotAllowed,
        headers: const {'Allow': 'GET, HEAD'},
      );
    }
    final bookmarkId = request.requestedUri.queryParameters['bookmarkId'];
    if (bookmarkId == null || bookmarkId.trim().isEmpty) {
      return Response.notFound('');
    }
    final playerResponse = await player.handle(
      Request(
        'GET',
        Uri(
          scheme: 'http',
          host: 'localhost',
          path: '/player',
          queryParameters: {'bookmarkId': bookmarkId},
        ),
      ),
    );
    if (playerResponse.statusCode != HttpStatus.ok) {
      await playerResponse.readAsString();
      return Response.notFound('');
    }
    try {
      final body = jsonDecode(await playerResponse.readAsString());
      final url = body is Map ? '${body['url'] ?? ''}'.trim() : '';
      if (url.isEmpty) {
        return Response(
          HttpStatus.badGateway,
          body: 'Unable to resolve bookmark playback.',
          headers: const {
            'Content-Type': 'text/plain; charset=utf-8',
            'Access-Control-Allow-Origin': '*',
          },
        );
      }
      final target = Uri.tryParse(url);
      final location =
          target != null && target.path.startsWith('/provider-playback/')
          ? target.path
          : url;
      return Response(
        HttpStatus.temporaryRedirect,
        headers: {'Location': location, 'Access-Control-Allow-Origin': '*'},
      );
    } on FormatException {
      return Response(
        HttpStatus.badGateway,
        body: 'Unable to resolve bookmark playback.',
        headers: const {
          'Content-Type': 'text/plain; charset=utf-8',
          'Access-Control-Allow-Origin': '*',
        },
      );
    }
  }

  static PlaybackPlaylistResultContract _buildCachedM3u8Playlist({
    required SqliteDatabase database,
    required String accountId,
    required String categoryId,
    required String channelId,
  }) {
    final account = database.query(
      "SELECT id, accountName, cacheEnabled, type FROM Account WHERE id = ? "
      "AND type IN ('M3U8_LOCAL', 'M3U8_URL')",
      [int.tryParse(accountId) ?? -1],
    );
    if (account.isEmpty ||
        !(account.single['cacheEnabled'] == true ||
            '${account.single['cacheEnabled']}' == '1')) {
      throw StateError('Cached M3U account not found');
    }
    final channels = database.query(
      'SELECT c.channelId, c.name, c.cmd FROM Channel c '
      'JOIN Category cat ON cat.id = c.categoryId '
      "WHERE cat.accountId = ? AND cat.accountType = 'itv' "
      'AND cat.id = ? AND c.channelId = ? ORDER BY c.id LIMIT 1',
      [accountId, categoryId, channelId],
    );
    if (channels.isEmpty) throw StateError('Cached M3U channel not found');
    final storedCommand = '${channels.single['cmd'] ?? ''}';
    var playbackCommand = storedCommand;
    try {
      playbackCommand = Uri.decodeComponent(storedCommand.replaceAll('+', ' '));
    } on FormatException {
      // Preserve provider text when a legacy command has invalid escaping.
    }
    final playlist = const M3u8PlaylistHttpHandler().handle(
      M3u8PlaylistRequest(
        accountId: accountId,
        categoryId: categoryId,
        channelId: channelId,
        accountName: '${account.single['accountName'] ?? ''}',
        channelName: '${channels.single['name'] ?? ''}',
        storedCommand: storedCommand,
        playbackCommand: playbackCommand,
      ),
    );
    return PlaybackPlaylistResultContract(
      filename: '$accountId-$categoryId-$channelId.m3u8',
      body: playlist.body,
    );
  }

  static List<WatchingNowJsonRow> _legacyWatchingNowRows(
    SqliteDatabase database,
  ) {
    final result = <WatchingNowJsonRow>[];
    final resolver = const watching_resolver.WatchingNowSeriesResolver();
    for (final account in database.query(
      'SELECT id, accountName, type FROM Account ORDER BY id',
    )) {
      final accountId = '${account['id']}';
      final states = database.query(
        "SELECT categoryId, seriesId, episodeId, episodeName, season, "
        'episodeNum, updatedAt, seriesCategorySnapshot, '
        "seriesChannelSnapshot, seriesEpisodeSnapshot FROM SeriesWatchState "
        "WHERE accountId = ? AND COALESCE(mode, 'series') = 'series' "
        'ORDER BY updatedAt DESC, id DESC',
        [accountId],
      );
      if (states.isEmpty) continue;
      final categories = database.query(
        'SELECT id, categoryId FROM SeriesCategory WHERE accountId = ?',
        [accountId],
      );
      final channels = database.query(
        'SELECT channelId, categoryId, name, logo FROM SeriesChannel '
        'WHERE accountId = ?',
        [accountId],
      );
      final snapshots = database.query(
        'SELECT categoryId, seriesId, categoryDbId, seriesTitle, seriesPoster '
        'FROM SeriesWatchingNowSnapshot WHERE accountId = ?',
        [accountId],
      );
      final mappedStates = <watching_resolver.WatchingNowSeriesState>[
        for (final row in states)
          watching_resolver.WatchingNowSeriesState(
            categoryId: _watchingProviderCategory(row, categories),
            seriesId: '${row['seriesId'] ?? ''}',
            updatedAt: _asInt(row['updatedAt']),
            snapshotTitle: _snapshotText(
              row['seriesChannelSnapshot']?.toString(),
              const ['seriesTitle', 'name', 'title'],
            ),
            snapshotPoster: _snapshotText(
              row['seriesChannelSnapshot']?.toString(),
              const ['seriesPoster', 'logo', 'poster', 'movieImage'],
            ),
          ),
      ];
      final cachedSeries = [
        for (final row in channels)
          watching_resolver.WatchingNowSeriesCacheItem(
            categoryId: '${row['categoryId'] ?? ''}',
            seriesId: '${row['channelId'] ?? ''}',
            title: '${row['name'] ?? ''}',
            poster: '${row['logo'] ?? ''}',
          ),
      ];
      final mappedSnapshots = [
        for (final row in snapshots)
          watching_resolver.WatchingNowSeriesSnapshot(
            categoryId: '${row['categoryId'] ?? ''}',
            seriesId: '${row['seriesId'] ?? ''}',
            categoryDatabaseId: '${row['categoryDbId'] ?? ''}',
            title: '${row['seriesTitle'] ?? ''}',
            poster: '${row['seriesPoster'] ?? ''}',
          ),
      ];
      final resolved = resolver.resolveForAccount(
        accountId: accountId,
        states: mappedStates,
        cachedSeries: cachedSeries,
        snapshots: mappedSnapshots,
      );
      for (final item in resolved) {
        final state = states.firstWhere(
          (row) => '${row['seriesId'] ?? ''}' == item.stateSeriesId,
          orElse: () => const <String, Object?>{},
        );
        if (state.isEmpty) continue;
        result.add(
          WatchingNowJsonRow(
            accountId: accountId,
            accountName: '${account['accountName'] ?? ''}',
            accountType: '${account['type'] ?? ''}',
            categoryId: _watchingProviderCategory(state, categories),
            categoryDatabaseId: item.categoryDatabaseId,
            seriesId: item.stateSeriesId,
            episodeId: '${state['episodeId'] ?? ''}',
            episodeName: '${state['episodeName'] ?? ''}',
            season: '${state['season'] ?? ''}',
            episodeNumber: _asInt(state['episodeNum']),
            seriesTitle: item.title,
            seriesPoster: item.poster,
            updatedAt: _asInt(state['updatedAt']),
          ),
        );
      }
    }
    return result;
  }

  static String _watchingProviderCategory(
    Map<String, Object?> state,
    List<Map<String, Object?>> categories,
  ) {
    final raw = '${state['categoryId'] ?? ''}';
    final snapshot = _decodeObject(state['seriesCategorySnapshot']?.toString());
    final snapshotId = snapshot?['categoryId']?.toString().trim() ?? '';
    if (snapshotId.isNotEmpty) return snapshotId;
    for (final category in categories) {
      if ('${category['id']}' == raw &&
          '${category['categoryId'] ?? ''}'.trim().isNotEmpty) {
        return '${category['categoryId']}';
      }
    }
    return raw;
  }

  static String _snapshotText(String? raw, List<String> keys) {
    final value = _decodeObject(raw);
    if (value == null) return '';
    for (final key in keys) {
      final candidate = value[key]?.toString().trim() ?? '';
      if (candidate.isNotEmpty) return candidate;
    }
    return '';
  }

  static Map<String, Object?>? _decodeObject(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static int _asInt(Object? value) =>
      value is int ? value : int.tryParse('$value') ?? 0;

  static String _providerCategoryDbId(
    SqliteDatabase database,
    String accountId,
    String categoryId,
  ) {
    final rows = database.query(
      'SELECT id FROM SeriesCategory WHERE accountId = ? '
      'AND (categoryId = ? OR id = ?) ORDER BY id LIMIT 1',
      [accountId, categoryId, int.tryParse(categoryId) ?? -1],
    );
    return rows.isEmpty ? categoryId : '${rows.single['id']}';
  }

  static List<WatchingNowEpisode> _snapshotEpisodes(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final value in decoded)
          if (value is Map)
            (
              channelId: '${value['channelId'] ?? value['id'] ?? ''}',
              name: '${value['name'] ?? value['title'] ?? ''}',
              command: '${value['cmd'] ?? value['command'] ?? ''}',
              season: '${value['season'] ?? ''}',
              episodeNumber: '${value['episodeNum'] ?? ''}',
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  static String _digits(String value) =>
      RegExp(r'\d+').allMatches(value).map((match) => match.group(0)!).join();

  static String _canonicalVodId(String value) {
    final normalized = value.trim();
    if (!normalized.contains(':')) return normalized;
    for (final part in normalized.split(':').reversed) {
      if (part.trim().isNotEmpty) return part.trim();
    }
    return normalized;
  }

  static List<Map<String, Object?>> _legacyBookmarkRows(
    SqliteDatabase database, {
    int offset = 0,
    int? limit,
  }) {
    final page = limit != null && limit > 0;
    final rows = database.query(
      'SELECT b.id, b.accountName, b.categoryTitle, b.channelId, b.channelName, '
      'b.logo, b.cmd, b.serverPortalUrl, b.categoryId, b.accountAction, '
      'b.drmType, b.drmLicenseUrl, b.clearKeysJson, b.inputstreamaddon, '
      'b.manifestType, b.categoryJson, b.channelJson, b.vodJson, b.seriesJson '
      'FROM Bookmark b LEFT JOIN BookmarkOrder bo '
      'ON bo.bookmark_db_id = CAST(b.id AS TEXT) '
      'ORDER BY COALESCE(bo.display_order, 2147483647), b.id'
      '${page ? ' LIMIT ? OFFSET ?' : ''}',
      [if (page) limit, if (page) offset],
    );
    final resolved = SqliteBookmarkResolutionService(database: database)
        .resolveRows([
          for (final row in rows)
            {
              'dbId': '${row['id']}',
              'accountName': '${row['accountName'] ?? ''}',
              'categoryTitle': '${row['categoryTitle'] ?? ''}',
              'channelId': '${row['channelId'] ?? ''}',
              'channelName': '${row['channelName'] ?? ''}',
              'logo': '${row['logo'] ?? ''}',
              'cmd': '${row['cmd'] ?? ''}',
              'serverPortalUrl': '${row['serverPortalUrl'] ?? ''}',
              'categoryId': row['categoryId']?.toString(),
              'accountAction': '${row['accountAction'] ?? 'itv'}',
              'drmType': '${row['drmType'] ?? ''}',
              'drmLicenseUrl': '${row['drmLicenseUrl'] ?? ''}',
              'clearKeysJson': '${row['clearKeysJson'] ?? ''}',
              'inputstreamaddon': '${row['inputstreamaddon'] ?? ''}',
              'manifestType': '${row['manifestType'] ?? ''}',
              'categoryJson': '${row['categoryJson'] ?? ''}',
              'channelJson': '${row['channelJson'] ?? ''}',
              'vodJson': '${row['vodJson'] ?? ''}',
              'seriesJson': '${row['seriesJson'] ?? ''}',
            },
        ]);
    return [
      for (final row in resolved)
        Map<String, Object?>.from(row)..remove('sourceCategoryId'),
    ];
  }

  static Map<String, Object?> _vodInfo(
    String name,
    Map<String, Object?> metadata, {
    String coverFallback = '',
  }) {
    String value(List<String> keys, [String fallback = '']) {
      for (final key in keys) {
        final candidate = metadata[key]?.toString().trim() ?? '';
        if (candidate.isNotEmpty) return candidate;
      }
      return fallback;
    }

    return {
      'name': name,
      'cover': value(const [
        'cover',
        'movie_image',
        'stream_icon',
      ], coverFallback),
      'plot': value(const ['plot', 'description']),
      'rating': value(const ['rating', 'imdb_rating']),
      'cast': value(const ['cast', 'actors']),
      'director': value(const ['director']),
      'genre': value(const ['genre']),
      'tmdb': value(const ['tmdb', 'tmdb_id']),
      'releaseDate': value(const [
        'releaseDate',
        'releasedate',
        'release_date',
      ]),
      'imdbUrl': value(const ['imdbUrl', 'imdb_url', 'imdb_id']),
      'duration': value(const ['duration', 'duration_secs']),
    };
  }

  static String _canonicalSeriesId(String value) {
    final normalized = value.trim();
    if (!normalized.contains(':')) return normalized;
    for (final part in normalized.split(':').reversed) {
      if (part.trim().isNotEmpty) return part.trim();
    }
    return normalized;
  }
}
