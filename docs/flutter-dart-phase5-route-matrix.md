# Flutter Dart backend route matrix (Stage 5)

This records every servlet mapping registered in
`api-server/src/main/java/com/uiptv/server/UIptvServer.java` and its current
Dart route owner. **A Dart dispatch entry is not proof of behavioral parity.**
The Flutter app has a production composition root that creates and mounts
`DesktopBackendShelfRouter` and starts `DesktopShelfServer` when
`autoRunServerOnStartup` is enabled or when the user starts the server. It
mounts bundled web assets, legacy JSON routes, Desktop API v1 handlers,
playback and playlist routes, proxy, Remote Sync, account-scoped EPG, settings,
and security controls. The desktop client dispatches API-shaped calls through
that router in-process; catalogue, account, settings, publication, bookmark,
playback, EPG, and other operations use their SQLite-backed or application
services directly where the client already has a typed service path. The
optional listener is for external local/LAN clients and web assets.

Global Java filters apply LAN access authentication to all paths, bearer
authorization to `/api/v1/*`, and Remote Sync session-secret authorization to
`/remote-sync/*`. Dart's production listener applies the LAN, bearer, and Remote
Sync filters. It persists machine-local LAN preferences in a private file,
binds HTTP to loopback only, and enables HTTPS on loopback plus detected
site-local IPv4 interfaces when LAN access is enabled. `/api/v1/settings/lan`
is loopback-only and returns the pairing key only when enabling it. The app
passes a per-run token (or configured `UIPTV_API_TOKEN`) to its listener and
API client.

## Browser assets and playback

| Java mapping | Java behavior owner | Dart route owner | Current evidence / gap |
|---|---|---|---|
| `/`, `/index.html`, `/drm.html`, `/*` | `HttpSpaHtmlServer` | `DesktopBackendShelfRouter` + bundled `StaticAssetHttpServer` | The 107 Java web assets are copied byte-for-byte into the Flutter bundle; bundle-reader, inventory parity, and production runtime tests pass. Mounted when the configured server starts. |
| `/manifest.json`, `/epg-labels.json` | `HttpManifestServer` | Bundled `StaticAssetHttpServer` | Bundle-backed adapter and content tests pass; mounted by the production runtime. |
| `/sw.js`, `/javascript/*`, `/js/*` | `HttpJavascriptServer` | Bundled `StaticAssetHttpServer` | Bundle-backed adapter tests pass; mounted by the production runtime. |
| `/css/*` | `HttpCssServer` | Bundled `StaticAssetHttpServer` | Bundle-backed adapter tests pass; mounted by the production runtime. |
| `/images/*` | `HttpImageServer` | Bundled `StaticAssetHttpServer` | Bundle-backed adapter tests pass; mounted by the production runtime. |
| `/icon.ico`, `/icon.png`, `/icon-192.png`, `/icon-512.png`, `/icon-maskable-512.png` | `HttpIconServer` | Bundled `StaticAssetHttpServer` | Bundle-backed adapter tests pass; mounted by the production runtime. |
| `/proxy-stream/*` | `HttpProxyStreamServer` | `HttpProxyStreamShelfHandler` | Mounted by the production runtime. Adapter tests cover method, CORS, target checks, HLS rewrite and streaming; runtime integration verifies missing-source and method responses. |
| `/bingewatch.m3u8`, `/bingwatch/*` | `HttpBingeWatchPlaylistServer`, `HttpBingeWatchEntryServer` | `DesktopBingeWatchRuntimeService` + `BingeWatchShelfHandler` | Mounted; in-memory session playlists, season ordering, last-watched start, bounded session input, CORS, and GET/HEAD redirect behavior are covered. Episode entry requests resolve through the production player route before redirecting, so cached Xtreme/Stalker episodes receive provider resolution and opaque proxy URLs. Loopback integration coverage passes in the full backend suite. |
| `/playlist.m3u8` | `HttpM3u8PlayListServer` | `M3u8PlaylistShelfHandler` + cached SQLite M3U lookup | Mounted in production for cached `M3U8_LOCAL`/`M3U8_URL` accounts. Runtime coverage verifies the selected channel becomes an M3U entry with the stored command decoded. Provider-backed Xtream and Stalker player/handshake resolution is mounted on the player route; this playlist builder remains scoped to M3U accounts, matching the Java handler contract. |
| `/bookmarks.m3u8`, `/bookmarkEntry.ts` | `HttpM3u8BookmarkPlayListServer`, `HttpM3u8BookmarkEntry` | `PublishedM3u8ShelfHandler` + SQLite bookmark rows + `DesktopPlayerRuntimeService` | Mounted in production. Runtime coverage verifies the host-based entry URL and Stalker bookmark handshake/create-link resolution; provider URLs stay behind opaque playback tokens and entry redirects are host-relative. Dart: `desktop_backend_server_runtime_test.dart`, `bookmark_m3u8_http_test.dart`, `desktop_player_stalker_runtime_route_test.dart`; Java: `HttpM3u8BookmarkPlayListServerTest`, `HttpM3u8ServersTest`. |
| `/iptv.m3u8`, `/iptv.m3u` | `HttpIptvM3u8Server` | `IptvM3u8ShelfHandler` + `SqliteDesktopPublicationStore` + `M3u8PublicationService` | Mounted in production. Runtime coverage verifies persisted selected M3U rows are rendered and source URLs are rewritten through the local proxy. Local playlist files are parsed into the cache by the M3U reload service; uncached accounts are excluded from saved publication selections. Bookmark entries are included when the Bookmarks pseudo-account is selected. |

## Legacy web JSON routes

Each row is recognized by `DesktopBackendShelfRouter`, but requires a handler
in its injected `legacyRoutes` map. Missing handlers return 501. Production
mounts `/accounts`, `/categories` and `/channels`, `/seriesEpisodes`,
`/seriesDetails`, `/bingeWatchSession`, `/watchingNow`, `/liveGuide`,
`/playerEpg`, `/watchingNowSeriesEpisodes`, `/watchingNowSeriesAction`,
`/watchingNowVod`, `/watchingNowVodAction`, cached `/vodDetails`, `/bookmarks`,
and `/config`. Cache-disabled Xtream, Stalker, and M3U catalogue operations
are mounted for the modes listed below; remaining limitations are recorded
per route.

| Java mapping | Java handler | Dart candidate handler(s) | Stage 5 state |
|---|---|---|---|
| `/accounts` | `HttpAccountJsonServer` | `AccountJsonHttpHandler` | Mounted in production using the same persisted SQLite account summaries as the versioned account API; runtime tests verify the Java-compatible empty-list response. |
| `/categories` | `HttpCategoryJsonServer` | Runtime SQLite category adapter + `DesktopXtremeUncachedCategoryService` | Mounted for cached categories with Java `Category` JSON fields and mode normalization. Cache-disabled Xtream, Stalker, and M3U accounts fetch categories per mode directly from their provider/source without writing cache rows; synthetic `All` and multi-group behavior is preserved. Unknown accounts return an empty list. Dart: `desktop_legacy_uncached_xtreme_categories_test.dart`, `desktop_stalker_cache_reload_service_test.dart`, `desktop_legacy_uncached_m3u_test.dart`. |
| `/channels` | `HttpChannelJsonServer` | Runtime SQLite cached-ITV adapter + `DesktopXtremeUncachedCategoryService` | Mounted for cached live ITV rows, preserving Java `Channel` fields and local row IDs. Cache-disabled Xtream ITV/VOD/series, Stalker ITV/VOD/series, and M3U rows are fetched without persistence or provider commands in response bodies; Stalker and M3U commands remain in bounded process memory for playback resolution. Unknown accounts return an empty list. Dart: `desktop_legacy_uncached_xtreme_categories_test.dart`, `desktop_stalker_cache_reload_service_test.dart`, `desktop_player_stalker_runtime_route_test.dart`, `desktop_legacy_uncached_m3u_test.dart`. |
| `/seriesEpisodes` | `HttpSeriesEpisodesJsonServer` | Production SQLite episode/watch-state adapter + provider reload service | Mounted for cached series episodes and watched flags; cache misses load Xtream or Stalker provider episodes, persisting only when account caching is enabled. Runtime coverage verifies cached canonical IDs/watched state; uncached Xtream coverage verifies the response and absence of cache writes. Java: `HttpSeriesEpisodesJsonServerTest`; Dart: `catalog_api_handlers_test.dart`, `desktop_backend_server_runtime_test.dart`, `desktop_legacy_uncached_xtreme_categories_test.dart`. |
| `/seriesDetails` | `HttpSeriesDetailsJsonServer` | SQLite metadata adapter + Xtream/Stalker episode loaders + async IMDb metadata lookup | Mounted with Java response keys `seasonInfo`, `episodes`, and `episodesMeta`; cache-disabled Xtream accounts call `get_series_info`, while Stalker misses use the portal episode loader without persisting when caching is disabled. IMDb/Cinemeta/TVMaze metadata, configured TMDB localization, provider fallback fields, and episode enrichment are merged in the Java precedence order. Episode commands are omitted from response JSON and player requests resolve by provider ID. Java: `HttpSeriesDetailsJsonServerTest`, `ImdbMetadataServiceTest`; Dart: `catalog_api_handlers_test.dart`, `desktop_backend_server_runtime_test.dart`, `desktop_legacy_uncached_xtreme_categories_test.dart`, `async_imdb_metadata_lookup_service_test.dart`. |
| `/bingeWatchSession` | `HttpBingeWatchSessionJsonServer` | `DesktopBingeWatchRuntimeService` + `BingeWatchSessionHttpHandler` | Mounted; validates account/session input, orders the requested season from the last watched episode, returns a playlist token/URL, and enforces an 8 MiB request bound. Provider playback resolution remains limited as noted above. |
| `/watchingNow` | `HttpWatchingNowJsonServer` | `WatchingNowJsonHandler` + SQLite watch-state/cache projection | Mounted in production. Runtime coverage verifies account, provider/local category identity, cached series title/poster, and most-recent episode fields from persisted state. Its three Java tests map directly to `watching_now_json_test.dart`; this projection route does not resolve provider playback. Dart: `desktop_backend_server_runtime_test.dart` adds persisted-store coverage. |
| `/liveGuide` | `HttpLiveGuideJsonServer` | `DesktopEpgRuntimeService.live` | Mounted; account-scoped cached ITV channel rows, bookmark rows, visible-ID filtering, disabled setting behavior, no-store and 32-row visible limit are implemented. Runtime covers the account list response. |
| `/playerEpg` | `HttpPlayerEpgJsonServer` | `DesktopEpgRuntimeService.player` + `PlayerEpgApplicationService` | Mounted; resolves local channel/category IDs before provider lookup, resolves bookmark snapshots, performs live XMLTV, Xtream, or Stalker lookups, returns Java guide DTOs, bounds details to 100, and uses no-store. Runtime verifies a live XMLTV details response; native Stalker request and parser tests verify Java action order and UTC parameters. Configured account XMLTV fallback is supported. |
| `/watchingNowSeriesEpisodes` | `HttpWatchingNowSeriesEpisodesJsonServer` | `WatchingNowSeriesEpisodesHttpHandler` + SQLite episode/watch-state/snapshot reads + provider reload service | Cache/snapshot misses fetch Xtream or Stalker episodes. Cache-enabled accounts update `SeriesEpisode` and the Watching Now snapshot; cache-disabled requests keep provider data in the response only. Provider errors return Java-compatible empty lists. Java: `HttpWatchingNowSeriesEpisodesJsonServerTest`; Dart: `watching_now_http_test.dart`, `desktop_backend_server_runtime_test.dart`, `desktop_legacy_uncached_xtreme_categories_test.dart`. |
| `/watchingNowSeriesAction` | `HttpWatchingNowSeriesActionServer` | `WatchingNowSeriesActionHandler` + SQLite `SeriesWatchState`/`SeriesWatchingNowSnapshot` | Mounted in production for bounded POST/DELETE. POST canonicalizes provider series IDs and atomically persists watch state and cached episode snapshot; DELETE removes both. Runtime coverage verifies persistence and removal. Java: `HttpWatchingNowSeriesActionServerTest`; Dart: `watching_now_action_test.dart`, `desktop_backend_server_runtime_test.dart`. |
| `/watchingNowVod` | `HttpWatchingNowVodJsonServer` | `WatchingNowVodHttpHandler` + SQLite watch-state/cache reads | Mounted in production from persisted VOD watch states and cached VOD metadata. Runtime coverage verifies the saved playback item and cached plot. Java: `HttpWatchingNowVodJsonServerTest`; Dart: `watching_now_vod_http_test.dart`, `desktop_backend_server_runtime_test.dart`. |
| `/watchingNowVodAction` | `HttpWatchingNowVodActionServer` | `WatchingNowVodActionHandler` + SQLite `VodWatchState` | Mounted in production for POST/DELETE persisted VOD watch state. Runtime coverage verifies ID canonicalization, save, and remove. Java: `HttpWatchingNowVodActionServerTest`; Dart: `watching_now_action_test.dart`, `desktop_backend_server_runtime_test.dart`. |
| `/vodDetails` | `HttpVodDetailsJsonServer` | SQLite metadata adapter + uncached provider loader + async IMDb metadata lookup | Mounted with Java `vodInfo` fields; cache-disabled Xtream and Stalker accounts resolve provider details without writing catalogue rows. External IMDb/Cinemeta metadata and configured TMDB localization fill missing provider fields; provider plot, cast, and descriptive values retain Java precedence while external artwork wins when available. TMDB credentials are read from configuration and sent only as an outbound authorization header. Java: `HttpVodDetailsJsonServerTest`, `ImdbMetadataServiceTest`; Dart: `catalog_api_handlers_test.dart`, `desktop_backend_server_runtime_test.dart`, `desktop_legacy_uncached_xtreme_categories_test.dart`, `async_imdb_metadata_lookup_service_test.dart`. |
| `/player/*` (including `/player`) | `HttpPlayerGatewayServer` | `DesktopPlayerRuntimeService` + `DesktopPlayerJsonHttpHandlers` | Mounted for direct URLs, cached selections, uncached Xtream ITV/VOD/series IDs, uncached Stalker ITV IDs, uncached M3U rows, Binge Watch episodes, Watching Now selections, and saved bookmark snapshots. Xtream URLs are synthesized from provider identity; Stalker uses handshake and `create_link` with query restoration, live command fallback, and token-refresh retry. Provider URLs stay server-side behind expiring opaque playback tokens; local M3U file commands bypass the HTTP-only proxy. VOD/series requests now return Java-shaped media inspection metadata using a bounded 2 KiB range probe, while native output and DRM/direct-URL requests skip inspection as Java does. Java: `HttpPlayerJsonServerTest`, `PlaybackMediaInspectorTest`, `PlayerRequestResolverTest`; Dart: `player_json_http_test.dart`, `playback_media_inspector_test.dart`, `desktop_player_binge_runtime_route_test.dart`, `desktop_player_xtreme_runtime_route_test.dart`, `desktop_player_stalker_runtime_route_test.dart`, `desktop_player_local_file_runtime_test.dart`, `desktop_legacy_uncached_m3u_test.dart`, `xtreme_player_url_test.dart`, `desktop_stalker_player_service_test.dart`, `provider_playback_proxy_test.dart`, `desktop_backend_server_runtime_test.dart`. |
| `/provider-playback/{token}` (Dart internal stream route) | No Java route; replaces exposing credential-bearing provider playback URLs | `ProviderPlaybackProxy` + shared `HttpProxyStreamServer` | Provider URLs are kept in process memory behind 256-bit random, eight-hour tokens. The route supports GET/HEAD/OPTIONS, rejects unknown/expired tokens, and forwards range and playback headers through the existing safe proxy. Unit and no-listener router tests verify URL secrecy, expiry, methods, and Xtreme account URL construction. |
| `/bookmarks` | `HttpBookmarksJsonServer` | `BookmarksHttpHandler` + SQLite Bookmark/BookmarkOrder projection | Mounted with bounded JSON input, category listing, page slicing, save/deduplication, reorder, delete, and Java snapshot-first/cache-policy-aware bookmark metadata resolution. Runtime and resolver tests cover saved-row metadata and removal. Java: `HttpBookmarksJsonServerTest`; Dart: `bookmarks_http_test.dart`, `bookmark_resolver_sqlite_test.dart`, `desktop_backend_server_runtime_test.dart`. |
| `/config` | `HttpConfigJsonServer` | `ConfigJsonShelfHandler` | Mounted in production and covered for Java-compatible GET behavior; writes remain limited to Java-supported wide-view and thumbnail fields. |

## Remote Sync

The production runtime composes the REST/WebSocket handler over the already
open desktop SQLite connection and mounts it at `/remote-sync/*`. Its
authenticated Desktop API gateway is mounted at `/api/v1/remote-sync`; Flutter
calls the runtime application service directly. Uploads stream to owner-only
temporary files, encrypted transfers are authenticated, and imports apply
through the active SQLite handle.

| Java mapping | Java handler | Dart route owner | Current evidence / gap |
|---|---|---|---|
| `/remote-sync/health` | `HttpRemoteSyncHealthServer` | `DesktopRemoteSyncShelfHandler` | Mounted and verified through the production runtime; public no-store JSON response. |
| `/remote-sync/request` | `HttpRemoteSyncRequestServer` | `DesktopRemoteSyncShelfHandler` + approval queue | Mounted; bounded JSON, 128-bit URL-safe secret, peer address and explicit approval lifecycle covered. Runtime verifies the request reaches the approval queue. |
| `/remote-sync/status` | `HttpRemoteSyncStatusServer` | `DesktopRemoteSyncShelfHandler` + session registry | Mounted; session-secret authorization and status DTO covered. Runtime verifies the rejected state after a UI decision. |
| `/remote-sync/keepalive` | `RemoteSyncKeepAliveWebSocket` | `DesktopRemoteSyncShelfHandler` + `RemoteSyncKeepAliveConnection` | Mounted; Dart renews the lease only for the exact outstanding 8-byte pong sequence. The live mismatched-pong test passes with local socket access; malformed and mismatched pongs do not renew the lease. |
| `/remote-sync/upload` | `HttpRemoteSyncUploadServer` | `DesktopRemoteSyncShelfHandler` + SQLite restore service | Mounted; bounded streaming upload, archive/encryption validation, failure mapping, active-connection restore, and configuration/path exclusions covered. |
| `/remote-sync/download` | `HttpRemoteSyncDownloadServer` | `DesktopRemoteSyncShelfHandler` + snapshot service | Mounted; session authorization, no-store and snapshot download covered. |
| `/remote-sync/complete` | `HttpRemoteSyncCompleteServer` | `DesktopRemoteSyncShelfHandler` + session registry | Mounted; completion body, state transition and cleanup covered. |

JSON request bodies are limited to 8 MiB; database transfers retain the Java
contract's 256 MiB bound. Outbound HTTPS uses platform certificate validation.
For self-signed UIPTV peers, Remote Sync records a host-and-port-scoped
candidate fingerprint after checking certificate validity and hostname SAN.
The client accepts the peer only after an explicit `trust-certificate` action
matches that observed fingerprint; pins persist in an owner-only machine-local
file and can be revoked with `remove-certificate-pin`. `UiptvApiClient` exposes
both actions. The Remote Sync dialog displays the candidate fingerprint after
certificate validation fails, asks the user to compare it over a separate
trusted channel, and requires an explicit trust-and-retry action. Users can
also remove a saved host-and-port pin. Automatic first-use trust remains
disabled. Live loopback interoperability has now been exercised for all four
transfer paths: Java export to Dart, Dart export to Java, Java import from
Dart, and Dart import from Java. The import paths include encrypted archive
download/decryption, configuration application, WebSocket keepalive, and
session completion. The Java importer also sends its completion session ID in
the request body without a query parameter; Dart authenticates that ID against
the session-secret header and rejects query/body mismatches. These probes use
isolated databases and loopback listeners; they do not establish live LAN
provider behavior.

## Desktop `/api/v1/*` gateway

Java dispatches these exact paths and dynamic prefixes in
`HttpDesktopApiV1GatewayServer`. Dart production behavior is composed in
`DesktopBackendServerRuntime` from Shelf handlers and application services;
the smaller `DesktopApiV1GatewayHttpHandler` remains a contract adapter for
selected operations. The runtime has more routes than that adapter, so route
parity must be assessed from the production composition and verified against
the Java handler tests endpoint by endpoint.

| Java route | Java handler/operation | Dart gateway state |
|---|---|---|
| `/api/v1/health` | health | Implemented response contract; the production desktop client dispatches through `DesktopApiV1GatewayHttpHandler` in-process, while the Shelf route remains mounted for local clients. Client tests use an invalid HTTP base URL to prove transport independence. |
| `/api/v1/accounts`, `/api/v1/accounts/{id}` | list/create/details/update/delete | A SQLite-backed Shelf handler and store cover these operations against the baseline schema, including secret-free summaries, persisted AccountInfo expiry/status, and bounded request bodies. The production runtime mounts the handler; app account calls use the local store directly. |
| `/api/v1/accounts/import` | bulk account import | Production route parses and persists M3U, Xtream, and Stalker source text through Dart parsers and the SQLite account store. It enforces the Java option schema, body bound, error statuses, and secret-free response DTOs. `UiptvApiClient` calls the handler directly. Runtime covers HTTP/direct M3U import and verifies no credentials leak; parser and import tests cover the supported source formats and account grouping. The Java gateway suite has an M3U route fixture and invalid/empty-input cases; it does not contain route fixtures for every source format or replacement mode. |
| `/api/v1/accounts/{id}/verify-mac` | Stalker MAC verification | Production route validates the Java method/body/account contract, discovers the portal, performs the candidate MAC handshake and profile/account-info calls, checks the requested category list, and returns expiry/status fields. Candidate MAC is used only on a detached request and never persisted to the saved account. Flutter calls the verifier directly in-process. Runtime and protocol tests cover valid/invalid categories, returned status, and preservation of the saved MAC. Live-provider verification remains unverified. |
| `/api/v1/about`, `/api/v1/logs` | about, logs | Mounted; `/about` returns Dart runtime and OS metadata using Java-compatible response keys. `/logs` supports redacted app/web log reads, source validation, and deletion. The desktop client now dispatches these calls directly to the in-process diagnostics handler. Runtime and client tests cover metadata, redaction, invalid source, web request capture, log clearing, and transport-independent dispatch. |
| `/api/v1/categories/remove`, `/api/v1/categories` | cached category removal and listing | Cached category reads and removal use the SQLite catalogue store directly in the app. The production Shelf gateway also mounts these operations, preserving persisted media modes, local/provider ID separation, VOD watch state, Java `All`/M3U rules, and provider-ID search. Cache-disabled Xtream, Stalker, and M3U categories use live provider/source reads without persistence; desktop `UiptvApiClient` calls these services in-process. |
| `/api/v1/channels` | paged channel listing | Cached ITV/M3U pages read persisted `Channel` rows directly in the app and the production Shelf gateway. Cache-disabled Xtream ITV/VOD/series, Stalker ITV/VOD/series, and M3U pages fetch rows without persistence or credential-bearing commands; desktop `UiptvApiClient` calls that service in-process. Local/provider ID separation and Java page/`hasMore`/`apiOffset` behavior are preserved. |
| `/api/v1/series/episodes`, `/api/v1/series/details`, `/api/v1/vod/details` | series and VOD operations | Mounted through production handlers. Legacy series episode cache misses fetch Xtream or Stalker episodes and only persist them when caching is enabled. Xtream and Stalker VOD/series details use provider rows where available and external IMDb/Cinemeta/TVMaze metadata with configured TMDB localization; provider responses are not copied into the cache-disabled catalogue. |
| `/api/v1/series/binge-watch` | create Binge Watch session | Mounted to the same bounded session service as `/bingeWatchSession`; runtime test verifies authorized session creation. Episode link requests resolve through the same player service as `/player/*`; live provider verification remains outstanding. |
| `/api/v1/remote-sync` | internal Remote Sync control | Mounted for incoming status, approval decisions, health checks, and asynchronous import/export progress. Flutter calls `DesktopRemoteSyncRuntimeService` directly; HTTP remains for compatible local clients. |
| `/api/v1/publication` | publication selection settings and cached account playlist views | Production GET/PUT routes persist publication selection tables and category mode; per-account playlist views read cached M3U category/channel rows. `UiptvApiClient` calls this SQLite application service directly in the desktop app. Uncached or unavailable accounts return 404 rather than a fabricated empty playlist. |
| `/api/v1/cache`, `/api/v1/watching-now/history` | clear cache/history | Mounted over SQLite. Supports transactional full/account cache clearing with account validation and server portal URL reset, plus transactional removal of series/VOD watching history. Desktop calls use the in-process handler. Runtime covers direct client dispatch, unknown-account 404, account-scoped row deletion, portal URL reset, and series/VOD history deletion. |
| `/api/v1/watching-now` | paged mixed Watching Now history and removal | Production GET returns persisted series and VOD rows with generated playback IDs, search, bounded paging, Java response keys, and cached VOD metadata. DELETE removes a selected series state and its snapshot transactionally or removes a selected VOD state. Flutter uses the same service directly in-process. Runtime tests verify series/VOD projections and client access. |
| `/api/v1/watching-now/episodes` | cached episode page and provider reload | Production GET reads cached episodes and fetches Xtream or Stalker episodes on a cache miss; POST explicitly refreshes. Both paths apply watched-state flags, generate episode playback IDs, and return Java pagination fields. Provider reload persists rows only when account caching is enabled and falls back to saved episodes on provider failure. Mocked provider, SQLite, and loopback runtime integration tests pass when local socket access is allowed. |
| `/api/v1/watching-now/action` | save/remove item | Production POST validates Java request fields and persists selected series episodes as `MANUAL` watch state with category, series, and episode snapshots; cached episode lists are upserted into the Watching Now snapshot table. Removal deletes the selected series state and snapshot transactionally. VOD actions save/remove their provider item and preserve the Java timestamp behavior. Runtime verifies direct-client series save and VOD action persistence. |
| `/api/v1/watching-now/details` | series metadata details | Mounted; resolves the server-side series playback selection and returns Java-shaped name, poster, plot, rating, genre, releaseDate, and episodesMeta fields. Cached series/episode metadata is the fallback for the shared async IMDb/Cinemeta/TVMaze lookup and configured TMDB localization. |
| `/api/v1/epg/live`, `/api/v1/epg/player` | live/player guide | Mounted in production. Flutter player-guide calls use `DesktopEpgRuntimeService` directly; the versioned and legacy Shelf routes share the account-scoped service. Account XMLTV and Xtream schedules are covered. Native Stalker schedules now handshake per request and try `get_short_epg`, then `get_epg_info`, without retaining guide data. |
| `/api/v1/player` | playback | Production route uses `DesktopPlayerRuntimeService`; direct URLs, cached rows, uncached Xtream ITV/VOD/series IDs, uncached Stalker ITV IDs, uncached M3U rows, Watching Now selections, Binge Watch episodes, and saved bookmark snapshots are supported. Provider commands are resolved or synthesized and exposed through opaque local playback tokens. Flutter resolves live and Watching Now playback in-process. Requests without a resolvable provider identity still return an explicit error. |
| `/api/v1/translations` | translation lookup | Production Shelf route enforces the Java key allowlist and maps missing/unsupported keys to 400. The desktop client invokes the same Dart handler directly. Runtime and direct-client tests cover localized values and the unsupported-key response. |
| `/api/v1/bookmark-categories` | bookmark category list/create/delete | Production GET/POST/DELETE routes now use `SqliteBookmarkCategoryStore`; deletion transaction clears bookmark assignment and order rows. Runtime and direct-client tests cover persisted create/list/delete, blank-name validation, and missing-category status. |
| `/api/v1/bookmarks/recent`, `/api/v1/bookmarks` | recent and saved bookmark operations | Both routes are mounted over SQLite. Saved bookmarks support Java-compatible paging/order, cached live creation using account/category/channel dbIds translated to provider IDs, category moves, and delete. The Java BookmarkResolver snapshot-first, cache-policy-aware channel metadata fallback now feeds the legacy and versioned bookmark DTOs. Recent history returns at most 25 sanitized DTOs and supports clear/remove, promotion to a saved bookmark, and deletion of the recent record. Runtime/direct-client and SQLite resolver tests cover these paths. |
| `/api/v1/config`, `/api/v1/settings`, `/api/v1/settings/server`, `/api/v1/settings/lan` | config/settings/server/LAN control | All four paths are mounted. Config has Java-compatible GET and bounded request handling; settings persist through SQLite; server control implements GET status and POST start/stop. LAN key persistence, one-time key issuance, revocation, listener restart, loopback-only HTTP, HTTPS binding, and certificate pin validation have backend integration coverage. |
| `/api/v1/filter-lock`, `/api/v1/filter-lock/filters` | parental filter lock | Mounted over `Configuration` with hash excluded from responses. Supports Java-compatible PBKDF2-SHA256 hashes, trim-aware password minimum, lock/unlock, initial/change/clear password, protected filter GET/partial PUT, Java error shapes, request bounds, and no-store. Desktop calls invoke the in-process handler. Runtime coverage exercises persistence, invalid unlock, locked access, partial updates, validation, relock, password change/clear (including wrong credentials), and malformed JSON. Java has route coverage for the primary lifecycle and service-level change/clear tests; malformed Java JSON handling is implemented in the route but has no dedicated mapped Java test. |
| `/api/v1/backups/current` | backup restore/export | Mounted over `DatabaseBackupArchiveService`: GET streams a bounded ZIP archive with attachment headers; POST accepts bounded ZIP/octet-stream archives, validates and restores the SQLite snapshot, then reopens the shared connection so existing stores continue using the restored database. `UiptvApiClient` calls the handler directly. Runtime covers HTTP and direct export/restore, ZIP signature/content type, byte counts, and restored setting state. |
| `GET /api/v1/cache-reloads/accounts` | list reloadable accounts | Dart production handler is mounted and returns M3U, Xtream, and Stalker account summaries. The no-listener runtime test verifies router composition; provider-specific tests verify Stalker account fields and handshake request behavior. Dart: `desktop_cache_reload_shelf_handler_test.dart`, `desktop_stalker_cache_reload_service_test.dart`; Java gateway and cache reload tests remain references. |
| `POST /api/v1/cache-reloads` | start reload job | Dart production handler starts jobs for M3U, Xtream, and Stalker accounts; it rejects unsupported account types, validates account IDs, body fields and failure policies, and returns 202. M3U and both provider services replace catalogue rows transactionally; Xtream loads VOD/series categories and falls back to per-category live requests, while Stalker performs a portal handshake, probes bulk request shapes, falls back to bounded category paging, and retains previous mode categories on request failures. Job decisions now pause the provider reloader at the same global-failure callback as Java; selected account/domain rules are preserved. Dart: `desktop_cache_reload_shelf_handler_test.dart`, `desktop_cache_reload_job_manager_test.dart`, `desktop_m3u_cache_reload_service_test.dart`, `desktop_xtreme_cache_reload_service_test.dart`, `desktop_stalker_cache_reload_service_test.dart`; Java: `DesktopCacheReloadJobManagerTest`, `HttpDesktopApiV1GatewayServerTest`. |
| `GET /api/v1/cache-reloads/{jobId}`, `POST .../{jobId}/stop`, `POST .../{jobId}/decision` | inspect, stop, and decide reload jobs | Dart job snapshots now carry Java-compatible cached/fetched channel counts, censor counts, critical-failure and empty/yellow/done status distinctions, account-info refresh, reasons and bounded/redacted logs. Stop completes the active account and skips the remaining accounts. Both APIs inherit `/api/v1/*` bearer authorization; request bodies are bounded at Java's 8 MiB limit. Dart: `desktop_cache_reload_shelf_handler_test.dart`, `desktop_cache_reload_job_manager_test.dart`; Java: `DesktopCacheReloadJobManagerTest`, `HttpDesktopApiV1GatewayServerTest`. |

`DesktopBackendDatabase` opens the compatible database path and applies
bundled SQL migrations during Flutter startup. Account, settings, cached
catalogue, category-removal, publication, Remote Sync, player-guide,
bookmark-category, filter-lock, cache-clear, Stalker MAC verification, cached
Watching Now series/VOD and episode reads, and cached live/Watching Now playback resolution in
`UiptvApiClient` use SQLite-backed or runtime application services directly
when the app constructs the client. Remaining request-shaped operations invoke
the mounted Shelf router in-process and preserve the same request/response
contracts without opening a socket. The desktop app no longer accepts
`UIPTV_API_BASE_URL` as a backend override.

The listener now also applies Java's `LocalRequestOriginFilter` equivalent
before bearer and LAN checks: Host must identify a configured local interface
or loopback address on the listener port, Origin must equal that authority,
and `Sec-Fetch-Site: cross-site` is rejected. Policy and real listener tests
cover Host spoofing, wrong ports, Origin mismatch, cross-site requests, and
valid loopback/LAN authorities.

The operation-by-operation request, response, authorization, limit, error, and
Java-test-to-Dart-test table is in
[`flutter-dart-phase5-operation-matrix.md`](flutter-dart-phase5-operation-matrix.md).

The Flutter release workflow now builds and packages the native Flutter runner
directly. It does not build the Java backend, invoke `jpackage`, or include a
JVM runtime. The JavaFX release workflows and Java backend test suite remain in
the repository as separate products and migration references.

## Acceptance gaps

- Flutter startup opens the migrated SQLite database, composes and mounts
  `DesktopBackendShelfRouter`, and starts `DesktopShelfServer` from the saved
  setting or the server controls. The production legacy route map includes
  `/accounts`, `/categories`, `/channels`, `/seriesEpisodes`, `/seriesDetails`,
  `/bingeWatchSession`, `/watchingNow`, `/liveGuide`, `/playerEpg`,
  `/watchingNowSeriesEpisodes`, `/watchingNowSeriesAction`, `/watchingNowVod`,
  `/watchingNowVodAction`, `/vodDetails`, `/player`, `/bookmarks`, and `/config`.
  Public playlist, publication, proxy, provider playback, and Binge Watch routes
  are also mounted. The internal Flutter API client now uses application
  services, SQLite stores, and the in-process router; it does not depend on the
  optional HTTP listener.
- Local M3U file paths and `file:` player commands bypass the HTTP-only stream
  proxy, including when web proxying is enabled. The publication route serves
  saved selections from the SQLite cache and preserves the bookmark
  pseudo-account flow. External metadata coverage uses mocked HTTP responses;
  live IPTV-provider and third-party responses have not been exercised.
  XMLTV, Xtream, and Stalker EPG paths have fixture coverage; live provider EPG
  behavior is still unverified.
- TLS behavior is covered locally, including LAN HTTPS binding, SAN and
  fingerprint checks, and the explicit Remote Sync compare-and-trust/revoke UI.
  Bidirectional Java/Dart Remote Sync exports and imports have passed against
  isolated loopback peers. Live IPTV-provider and third-party metadata
  responses have not been exercised because no provider credentials or
  endpoints were supplied.
- The Flutter release job no longer builds the Java backend or packages a JVM.
  The macOS release build completed from the Flutter source; its executable is
  universal arm64/x86_64, its linked frameworks contain no Java/JVM library,
  and the packaged archive contains no JAR or JRE. This establishes Flutter
  build/runtime independence, but not complete behavior parity.
- The final Dart backend regression run passed all 1,097 visible tests with no
  failures or skips. Static analysis found no errors and 21 warnings
  across backend/coverage and test files. The Java reference run passed 768
  core tests with one fixture-gated metadata probe skipped, plus 202 API-server
  tests with no failures or skips.
- The route and operation matrices are complete for review. Bidirectional
  Java/Dart Remote Sync imports and exports passed in isolated loopback probes.
  Live provider responses and third-party metadata responses remain outside
  the fixture checks and still require provider credentials/endpoints for
  external verification.
- The Flutter package has no Java/JVM runtime dependency. The Java modules are
  also the separately maintained JavaFX product and the reference backend test
  suite, so deleting them from the repository would require retiring that
  product and accepting the migration against the live interoperability checks.
