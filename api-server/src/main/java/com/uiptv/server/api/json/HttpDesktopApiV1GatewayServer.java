package com.uiptv.server.api.json;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import com.uiptv.application.AccountApplicationService;
import com.uiptv.application.BulkAccountImportApplicationService;
import com.uiptv.application.CatalogApplicationService;
import com.uiptv.application.CatalogMode;
import com.uiptv.application.CatalogPagedChannelsResult;
import com.uiptv.application.CatalogWebChannelsQuery;
import com.uiptv.application.BookmarkApplicationService;
import com.uiptv.application.WatchingNowApplicationService;
import com.uiptv.application.WatchingNowSeriesRow;
import com.uiptv.application.WatchingNowVodRow;
import com.uiptv.model.Bookmark;
import com.uiptv.model.BookmarkCategory;
import com.uiptv.model.Account;
import com.uiptv.model.AccountInfo;
import com.uiptv.model.Category;
import com.uiptv.model.Channel;
import com.uiptv.service.CacheServiceImpl;
import com.uiptv.service.HandshakeService;
import com.uiptv.service.AccountService;
import com.uiptv.service.AccountResolver;
import com.uiptv.service.CategoryCacheRemovalService;
import com.uiptv.util.I18n;
import com.uiptv.util.AccountType;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.IOException;
import java.util.List;
import java.util.Set;

import static com.uiptv.util.ServerUtils.generateJsonResponse;
import static com.uiptv.util.ServerUtils.getParam;
import static com.uiptv.util.ServerUtils.writeJsonResponse;

public final class HttpDesktopApiV1GatewayServer implements HttpHandler {
    private static final Set<String> ACCOUNT_EDIT_FIELDS = Set.of(
            "accountName", "type", "username", "password", "xtremeCredentials", "url", "macAddress", "macAddressList",
            "serialNumber", "deviceId1", "deviceId2", "signature", "epg", "m3u8Path", "httpMethod",
            "timezone", "pinToTop", "cacheEnabled", "resolveChainAndDeepRedirects", "webPlaybackProxy",
            "parentalLock");
    private static final Set<String> DESKTOP_TRANSLATION_KEYS = Set.of(
            "bookmarkRecent", "autoFavoritesEmptyDetail", "autoRecentItemsEmptyDetail",
            "autoManageCategories", "autoCategoryName", "autoAdd", "autoAddTo",
            "autoRemoveFromFavorite", "autoRemove", "autoManage",
            "autoCancel", "autoClear", "autoAll", "autoBookmark", "autoRemoveBookmark",
            "commonAll", "commonClose", "commonConfirm", "commonSearch", "commonInfo", "commonLoading",
            "configClearRecent", "configRecentClearConfirm", "configRecentCleared", "configRecentClearFailed",
            "autoImportBulkAccounts", "bulkImportSourceType", "bulkImportSourceDescription",
            "bulkImportDataTitle", "bulkImportDataDescription", "autoGroupAccountsByMACAddress",
            "autoGroupAccountsByUsernamePassword", "autoGroupConvertedM3UAccountsByUrl",
            "autoWherePossibleConvertM3UToXtreme", "autoStartVerificationAfterParsing", "parseAndSave",
            "parseMultipleAccountsInputHint", "autoInputCannotBeEmpty", "autoErrorParsingOrSavingAccounts",
            "autoAnErrorOccurredDuringPlayback", "autoFailedToReconnectAfter5Attempts",
            "autoSeasonNumber",
            "autoAccountsParsedAndSaved", "autoUiptvLogs", "autoCopy", "autoWebLogs", "autoDetach",
            "autoAccount", "autoNewAccount", "autoEditManageAccount", "autoDeleteAccount",
            "autoTvChannels", "autoChannels", "autoVod", "autoSeries", "autoBack", "autoCategories",
            "autoNothingFoundFor", "manageAccountNameMustBeUniquePrompt",
            "autoManageMACAddresses", "autoAddMACAddressEsCommaSeparated",
            "autoVerify", "autoNoMACAddressesToVerify", "autoAllMACAddressesAreValid",
            "manageResultValid", "manageResultInvalid", "manageAccountInfoExpireDate",
            "manageAccountInfoStatus", "manageNoValidMacAddressesFoundDeleteAccount",
            "manageFoundInvalidMacAddresses", "manageDeleteInvalidMacAddressesQuestion",
            "manageDefaultMacAddressInvalidAndWillBeRemoved", "macHoverConfirmDelete",
            "autoSetAsDefault", "mobileAccountCredentialsLabel",
            "autoSort", "autoSortDefault", "autoSortDefaultCompact", "autoSortNameAscending",
            "autoSortNameAscendingCompact", "autoSortNameDescending", "autoSortNameDescendingCompact",
            "autoSortAccountNameAscending", "autoSortAccountNameAscendingCompact",
            "autoSortAccountNameDescending", "autoSortAccountNameDescendingCompact",
            "manageUserNamePrompt", "managePasswordPrompt", "manageUrlPrompt", "manageEpgPrompt",
            "managePrimaryMacAddressHint", "manageMacAddressListPrompt", "manageSerialNumberPrompt",
            "manageDeviceId1Prompt", "manageDeviceId2Prompt", "manageSignaturePrompt",
            "autoBrowse", "manageM3u8FilePathUrlPrompt", "manageHttpMethodPrompt", "manageTimezonePrompt",
            "manageAccountDisableCaching", "manageResolveChainAndDeepRedirects", "manageWebPlaybackProxy",
            "autoAttach", "autoLogsDetachedInASeparateWindow", "autoAboutUIPTV", "autoAboutUiptvTitle",
            "autoAboutUiptvTagline", "autoAboutUiptvOverview", "autoAboutUiptvWebSync",
            "autoAboutUiptvReleaseNotes", "autoAuthorXixogo5105", "autoAboutUiptvRuntime",
            "autoAboutUiptvPlatform", "autoAboutUiptvPoweredBy", "autoCopyright2024Xixogo5105",
            "autoHttpsGithubComXixogo5105Uiptv", "autoHelp", "autoClose", "autoCheckForUpdates",
            "autoYouAreCurrentlyOnTheLatestVersion", "autoUpdateCheckFailed",
            "autoUpdateAvailablePrompt", "autoUiptvVersion", "autoOk",
            "autoEpisodeNumber", "autoEpisodes", "autoViewEpisodes", "autoReloadFromServer",
            "autoRatingPrefix", "autoGenrePrefix", "autoReleasePrefix", "autoWatchingNow",
            "autoRemoveFromWatchingNowConfirm",
            "autoSettings", "autoLogs", "autoAbout", "autoCheckForUpdates2", "autoStayOnTop",
            "autoEnablePlainTextMode", "autoDisablePlainTextMode", "autoEnableDarkTheme",
            "autoDisableDarkTheme", "autoUseSystemTheme", "epgEnableMode", "epgDisableMode",
            "autoParentalLockAccessEnabled", "autoParentalLockAccessDisabled",
            "configLightweightModeSwitchTitle", "configLightweightModeSwitchConfirm",
            "filterLockUnlockTitle",
            "configVideoPlayers", "configFilters", "configDarkTheme", "configDatabaseSyncTitle",
            "configWebServer", "configPublishM3u8", "publishM3uCategoryModeLabel", "configTmdbMetadata", "configAddPlayerPathsHint", "configWideView",
            "configResolveChainAndDeepRedirects", "configEnableThumbnails",
            "configShowBookmarkAndAccountCounts", "configLanguage", "configCacheExpiresInDays",
            "configDatabaseRestoreSummary", "configDatabaseSyncInProgress",
            "configDatabaseSyncModeRemote", "configDatabaseSyncRemoteHost", "configDatabaseSyncRemotePort",
            "configSyncConfiguration", "configSyncExternalPlayerPaths", "configDatabaseSyncTestConnection",
            "remoteSyncConnecting", "remoteSyncWaitingForApproval", "remoteSyncCreatingSnapshot",
            "remoteSyncPreparingDownload", "remoteSyncUploading", "remoteSyncDownloading",
            "remoteSyncApplyingSync", "remoteSyncCompletingRemote", "remoteSyncFinished",
            "remoteSyncAllow", "remoteSyncReject", "remoteSyncApprovalTitle", "configDatabaseSyncConnectionSuccess",
            "remoteSyncRemoteFailedMessage", "configDatabaseSyncRemoteHostRequired", "configDatabaseSyncRemotePortInvalid",
            "configExportDatabaseFailed", "configExportDatabaseSuccess",
            "configImportDatabaseFailed", "configImportDatabaseSuccess",
            "configRestoreBackupConfirm",
            "configServerPortPrompt", "configHttpsServerPortPrompt", "configAutoRunServerOnStartup",
            "configEnableHttpsServer", "configWebPlaybackProxyEnabled", "configTmdbReadAccessToken",
            "configStartServer", "configStopServer", "configTmdbApiGuideLink", "configTmdbApiKeyPageLink",
            "configEnableEpg", "configPlainTextMode", "configThemeZoom", "commonLight", "commonDark",
            "commonSystem", "commonSave", "autoRestore", "autoPlayer1", "autoPlayer2", "autoPlayer3",
            "autoEmbeddedPlayer", "configCacheExpiryPrompt", "configClearCache", "configCacheClearConfirm",
            "configCacheCleared", "configCacheClearFailed", "configClearWatchingNow", "configWatchNowConfirm",
            "configWatchNowCleared", "configWatchNowClearFailed", "manageClearAllCachedDataForThisAccount",
            "autoCacheCleared",
            "configTmdbReadAccessTokenPrompt", "configDatabaseSyncDescription", "configExportDatabase",
            "configImportDatabase", "filterLockStateToggleLabel", "filterLockStateLocked",
            "filterLockStateUnlocked", "filterLockStateNotSet", "configFiltersHelpText",
            "filterLockSetPasswordAction", "filterLockSetPasswordTitle",
            "filterLockStatusLocked", "filterLockStatusNotSet", "filterLockStatusUnlocked",
            "filterLockUnlockAction",
            "autoFit", "playerScaleCrop", "playerScaleStretch", "commonError", "autoAudioTracksSection", "autoSubtitleTracksSection",
            "autoNoAudioTracks", "autoNoOptions", "commonDisabled", "autoPlay",
            "epgNow", "epgNext", "epgNoGuide", "epgOpenGuide",
            "playerPreviousItem", "playerNextItem",
            "autoHideThisBar", "autoReloadCache", "autoPinAccountOnTop",
            "configDefaultWebBrowserPlayer", "filterLockChangePasswordAction",
            "filterLockLockNowAction", "filterLockDisablePasswordAction",
            "filterLockDisablePasswordPrompt", "filterLockNewPasswordPrompt",
            "filterLockCurrentPasswordPrompt", "filterLockPasswordPrompt",
            "filterLockConfirmPasswordPrompt", "filterLockDisablePasswordTitle",
            "filterLockDisablePasswordWarning", "configFilterCategoriesPrompt",
            "configFilterChannelsPrompt", "filterLockHiddenCategoriesPrompt",
            "filterLockChangePasswordTitle",
            "filterLockPasswordRequirements", "filterLockPasswordSetSuccess",
            "filterLockPasswordChangeSuccess", "filterLockPasswordDisableSuccess",
            "filterLockPasswordTooShort", "filterLockPasswordConfirmMismatch",
            "filterLockPasswordInvalid", "filterLockCurrentPasswordInvalid",
            "filterLockPasswordNotSet", "autoEnableParentalLockAccess", "autoDisableParentalLockAccess",
            "autoReloadAccountsCache", "autoStartCacheReload", "autoStop", "autoRunningProgress",
            "autoQueued", "reloadStalkerPortalAccounts", "reloadXtremeAccount", "reloadM3uRemotePlaylist",
            "reloadM3uLocalPlaylist", "reloadBulkFailureHandlingTitle", "reloadBulkFailureHandlingMessage",
            "reloadBulkFailureAskEachAccount", "reloadCarryOn", "reloadMarkBadIgnoreDomain",
            "reloadMarkBadAndNext", "reloadStopAll", "reloadGlobalCallFailure",
            "reloadGlobalFailurePrompt", "reloadGlobalFailurePromptWithIgnoreDomain", "reloadNoChannelsFound",
            "reloadFailedReason", "reloadMarkedBadByUser", "reloadSkippedIgnoredDomain", "reloadDone",
            "reloadPartial", "reloadFailed", "reloadNoChannelsLoaded", "reloadDoneWithChannels",
            "reloadPartialWithChannels", "reloadCacheDisabledSkipping",
            "autoRunSummary", "reloadSummaryLabel", "reloadReasonsLabel", "reloadSummaryLevelGood", "reloadSummaryLevelYellow", "reloadSummaryLevelBad", "reloadSummaryLevelSkipped", "reloadSummaryCensoredCategories", "reloadSummaryCensoredChannels",
             "reloadSummaryCompleted", "reloadSummaryGood", "reloadSummaryYellow", "reloadSummaryBad", "reloadSummarySkipped", "reloadSummaryChannelsLoaded", "reloadSummaryYellowAccounts", "reloadSummaryBadAccounts", "reloadSummarySkippedAccounts");

    static {
        DesktopApiLogBuffer.initialize();
    }
    private final HttpDesktopPublicationServer publication = new HttpDesktopPublicationServer();
    private final HttpSeriesEpisodesJsonServer seriesEpisodes = new HttpSeriesEpisodesJsonServer();
    private final HttpSeriesDetailsJsonServer seriesDetails = new HttpSeriesDetailsJsonServer();
    private final HttpVodDetailsJsonServer vodDetails = new HttpVodDetailsJsonServer();
    private final HttpLiveGuideJsonServer liveGuide = new HttpLiveGuideJsonServer();
    private final HttpPlayerEpgJsonServer playerEpg = new HttpPlayerEpgJsonServer();
    private final HttpPlayerJsonServer player = new HttpPlayerJsonServer();
    private final HttpConfigJsonServer config = new HttpConfigJsonServer();
    private final HttpDesktopSettingsJsonServer settings = new HttpDesktopSettingsJsonServer();
    private final HttpDesktopServerControlJsonServer serverControl = new HttpDesktopServerControlJsonServer();
    private final HttpDesktopFilterLockJsonServer filterLock = new HttpDesktopFilterLockJsonServer();
    private final HttpDesktopBackupJsonServer backup = new HttpDesktopBackupJsonServer();
    private final HttpDesktopCacheReloadJsonServer cacheReload = new HttpDesktopCacheReloadJsonServer();

    @Override
    public void handle(HttpExchange exchange) throws IOException {
        String path = exchange.getRequestURI().getPath();
        switch (path) {
            case "/api/v1/health" -> handleHealth(exchange);
            case "/api/v1/accounts" -> handleAccounts(exchange);
            case "/api/v1/accounts/import" -> handleBulkAccountImport(exchange);
            case "/api/v1/about" -> handleAbout(exchange);
            case "/api/v1/logs" -> handleLogs(exchange);
            case "/api/v1/categories/remove" -> handleRemoveCachedCategories(exchange);
            case "/api/v1/categories" -> handleCategories(exchange);
            case "/api/v1/channels" -> handleChannels(exchange);
            case "/api/v1/series/episodes" -> seriesEpisodes.handle(exchange);
            case "/api/v1/series/binge-watch" -> handleBingeWatchSession(exchange);
            case "/api/v1/series/details" -> seriesDetails.handle(exchange);
            case "/api/v1/vod/details" -> vodDetails.handle(exchange);
            case "/api/v1/remote-sync" -> HttpDesktopRemoteSyncServer.getInstance().handle(exchange);
            case "/api/v1/publication" -> publication.handle(exchange);
            case "/api/v1/cache" -> handleClearData(exchange, false);
            case "/api/v1/watching-now/history" -> handleClearData(exchange, true);
            case "/api/v1/watching-now" -> handleWatchingNow(exchange);
            case "/api/v1/watching-now/action" -> handleWatchingNowAction(exchange);
            case "/api/v1/watching-now/episodes" -> handleWatchingNowEpisodes(exchange);
            case "/api/v1/watching-now/details" -> handleWatchingNowDetails(exchange);
            case "/api/v1/epg/live" -> liveGuide.handle(exchange);
            case "/api/v1/epg/player" -> playerEpg.handle(exchange);
            case "/api/v1/player" -> player.handle(exchange);
            case "/api/v1/translations" -> handleTranslations(exchange);
            case "/api/v1/bookmark-categories" -> handleBookmarkCategories(exchange);
            case "/api/v1/bookmarks/recent" -> handleRecentBookmarks(exchange);
            case "/api/v1/bookmarks" -> handleBookmarks(exchange);
            case "/api/v1/config" -> config.handle(exchange);
            case "/api/v1/settings" -> settings.handle(exchange);
            case "/api/v1/settings/server" -> serverControl.handle(exchange);
            case "/api/v1/filter-lock" -> filterLock.handle(exchange);
            case "/api/v1/filter-lock/filters" -> filterLock.handle(exchange);
            case "/api/v1/backups/current" -> backup.handle(exchange);
            case "/api/v1/cache-reloads" -> cacheReload.handle(exchange);
            default -> {
                if (path.startsWith("/api/v1/accounts/")) {
                    String accountPath = path.substring("/api/v1/accounts/".length());
                    if (accountPath.endsWith("/verify-mac")) {
                        handleAccountMacVerification(
                                exchange,
                                accountPath.substring(0, accountPath.length() - "/verify-mac".length()));
                    } else {
                        handleAccount(exchange, accountPath);
                    }
                } else if (path.startsWith("/api/v1/cache-reloads/")) {
                    cacheReload.handle(exchange);
                } else {
                    writeJsonResponse(exchange, 404, "{\"error\":\"Unknown desktop API endpoint\"}");
                }
            }
        }
    }

    private void handleHealth(HttpExchange exchange) throws IOException {
        if (!"GET".equalsIgnoreCase(exchange.getRequestMethod())) {
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject response = new JSONObject();
        response.put("status", "ok");
        response.put("apiVersion", "v1");
        writeJsonResponse(exchange, 200, response.toString());
    }

    private void handleAbout(HttpExchange exchange) throws IOException {
        if (!requireGet(exchange)) {
            return;
        }
        JSONObject response = new JSONObject()
                .put("version", com.uiptv.util.VersionManager.getCurrentVersion())
                .put("javaVersion", System.getProperty("java.version", "N/A"))
                .put("vmName", System.getProperty("java.vm.name", "N/A"))
                .put("osName", System.getProperty("os.name", "N/A"))
                .put("osArch", System.getProperty("os.arch", "N/A"))
                .put("projectUrl", "https://github.com/xixogo5105/uiptv")
                .put("helpUrl", "https://github.com/xixogo5105/uiptv/blob/main/GUIDE.md")
                .put("releaseUrl", com.uiptv.util.VersionManager.getReleaseUrl());
        generateJsonResponse(exchange, response.toString());
    }

    private void handleLogs(HttpExchange exchange) throws IOException {
        String source = getParam(exchange, "source");
        boolean webLogs = "web".equalsIgnoreCase(source);
        if (source != null && !source.isBlank() && !webLogs && !"app".equalsIgnoreCase(source)) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported log source\"}");
            return;
        }
        if ("GET".equalsIgnoreCase(exchange.getRequestMethod())) {
            List<String> lines = webLogs
                    ? java.util.Arrays.stream(com.uiptv.util.WebActivityLog.readAllText().split("\\R"))
                            .filter(line -> !line.isBlank()).toList()
                    : DesktopApiLogBuffer.readAll();
            writeJsonResponse(exchange, 200, new JSONObject()
                    .put("lines", new JSONArray(lines))
                    .toString());
            return;
        }
        if ("DELETE".equalsIgnoreCase(exchange.getRequestMethod())) {
            if (webLogs) {
                com.uiptv.util.WebActivityLog.clear();
            } else {
                DesktopApiLogBuffer.clear();
            }
            writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
            return;
        }
        exchange.getResponseHeaders().set("Allow", "GET,DELETE");
        writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
    }

    private void handleBulkAccountImport(HttpExchange exchange) throws IOException {
        if (!"POST".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject body;
        try {
            body = new JSONObject(com.uiptv.util.ServerUtils.readRequestBodyText(exchange));
        } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
            writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
            return;
        } catch (org.json.JSONException _) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
            return;
        }
        String sourceType = body.optString("sourceType", "").trim();
        String data = body.optString("data", "");
        if (sourceType.isEmpty() || data.isBlank()) {
            writeJsonResponse(exchange, 400, "{\"error\":\"sourceType and data are required\"}");
            return;
        }
        for (String key : body.keySet()) {
            if (!Set.of("sourceType", "data", "groupAccounts", "convertM3uToXtreme",
                    "startVerificationAfterParsing").contains(key)) {
                writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported account-import field\"}");
                return;
            }
        }
        if (body.has("groupAccounts") && !(body.opt("groupAccounts") instanceof Boolean)
                || body.has("convertM3uToXtreme") && !(body.opt("convertM3uToXtreme") instanceof Boolean)
                || body.has("startVerificationAfterParsing")
                && !(body.opt("startVerificationAfterParsing") instanceof Boolean)) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Import options must be boolean\"}");
            return;
        }
        List<com.uiptv.service.AccountResolver.AccountRow> accounts;
        try {
            accounts = new BulkAccountImportApplicationService().importAccounts(
                    sourceType,
                    data,
                    body.optBoolean("groupAccounts", true),
                    body.optBoolean("convertM3uToXtreme", true));
        } catch (IllegalArgumentException error) {
            writeJsonResponse(exchange, 400, new JSONObject().put("error", error.getMessage()).toString());
            return;
        } catch (Exception error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Bulk account import failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 422, "{\"error\":\"Unable to parse or save the supplied accounts\"}");
            return;
        }
        if (accounts.isEmpty()) {
            writeJsonResponse(exchange, 422, "{\"error\":\"No accounts could be parsed and saved\"}");
            return;
        }
        JSONArray items = new JSONArray();
        accounts.stream().map(DesktopApiV1Dtos::account).forEach(items::put);
        JSONArray verificationAccountIds = new JSONArray();
        if (body.optBoolean("startVerificationAfterParsing", true)) {
            accounts.stream().map(com.uiptv.service.AccountResolver.AccountRow::getDbId)
                    .forEach(verificationAccountIds::put);
        }
        writeJsonResponse(exchange, 201, new JSONObject()
                .put("items", items)
                .put("count", items.length())
                .put("verificationAccountIds", verificationAccountIds)
                .toString());
    }

    private void handleCategories(HttpExchange exchange) throws IOException {
        if (!requireGet(exchange)) {
            return;
        }
        String accountId = getParam(exchange, "accountId");
        CatalogMode mode = parseMode(exchange);
        if (accountId == null || accountId.isBlank() || mode == null) {
            writeJsonResponse(exchange, 400, "{\"error\":\"accountId and a valid mode are required\"}");
            return;
        }
        if (AccountService.getInstance().getById(accountId) == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }
        JSONArray response = new JSONArray();
        List<Category> categories = CatalogApplicationService.getInstance().listCategories(accountId, mode);
        String search = searchTerm(getParam(exchange, "search"));
        categories.stream()
                .filter(category -> searchTerm(category.getTitle()).contains(search)
                        || searchTerm(category.getCategoryId()).contains(search))
                .map(DesktopApiV1Dtos::category).forEach(response::put);
        generateJsonResponse(exchange, response.toString());
    }

    private void handleChannels(HttpExchange exchange) throws IOException {
        if (!requireGet(exchange)) {
            return;
        }
        String accountId = getParam(exchange, "accountId");
        String categoryDbId = getParam(exchange, "categoryId");
        CatalogMode mode = parseMode(exchange);
        Integer page = parsePositiveInt(getParam(exchange, "page"), 1);
        Integer pageSize = parsePositiveInt(getParam(exchange, "pageSize"), 100);
        Integer apiOffset = parseNonNegativeInt(getParam(exchange, "apiOffset"), 0);
        if (accountId == null || accountId.isBlank()
                || categoryDbId == null || categoryDbId.isBlank()
                || mode == null || page == null || pageSize == null || pageSize > 200 || apiOffset == null) {
            writeJsonResponse(exchange, 400,
                    "{\"error\":\"accountId, categoryId, valid mode, and bounded pagination are required\"}");
            return;
        }
        if (AccountService.getInstance().getById(accountId) == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }

        CatalogPagedChannelsResult result;
        try {
            result = CatalogApplicationService.getInstance().listWebChannels(
                    new CatalogWebChannelsQuery(accountId, mode, categoryDbId, getParam(exchange, "movieId"),
                            page, pageSize, 1, apiOffset)
            );
        } catch (IOException e) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Desktop channel listing failed (" + e.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 502, "{\"error\":\"Unable to load channels from this account\"}");
            return;
        }
        JSONArray items = new JSONArray();
        java.util.Map<String, String> bookmarkIds =
                BookmarkApplicationService.getInstance().listBookmarkIdsForChannels(accountId, mode);
        result.items().stream()
                .map(channel -> {
                    String playbackId = mode == CatalogMode.SERIES
                            ? DesktopWatchingNowPlaybackStore.getInstance().registerCatalogueSeries(accountId, categoryDbId, channel)
                            : channel.getDbId() == null || channel.getDbId().isBlank()
                            ? DesktopPlaybackSelectionStore.getInstance().register(accountId, categoryDbId, channel)
                            : "";
                    boolean watchingNow = false;
                    String watchingActionId = "";
                    if (mode == CatalogMode.SERIES) {
                        watchingNow = channel.isWatched();
                        watchingActionId = playbackId;
                    } else if (mode == CatalogMode.VOD) {
                        watchingNow = com.uiptv.service.VodWatchStateService.getInstance().isSaved(
                                accountId, channel.getCategoryId(), channel.getChannelId());
                        watchingActionId = DesktopWatchingNowPlaybackStore.getInstance()
                                .registerCatalogueVod(accountId, categoryDbId, channel);
                    }
                    return DesktopApiV1Dtos.channel(
                            channel, playbackId, bookmarkIds.get(channel.getChannelId()),
                            watchingActionId, watchingNow);
                })
                .forEach(items::put);
        JSONObject response = new JSONObject()
                .put("items", items)
                .put("nextPage", result.nextPage())
                .put("hasMore", result.hasMore())
                .put("apiOffset", result.apiOffset());
        generateJsonResponse(exchange, response.toString());
    }

    private CatalogMode parseMode(HttpExchange exchange) {
        String rawMode = getParam(exchange, "mode");
        if (rawMode == null || rawMode.isBlank()) {
            return CatalogMode.ITV;
        }
        try {
            return CatalogMode.valueOf(rawMode.trim().toUpperCase());
        } catch (IllegalArgumentException _) {
            return null;
        }
    }

    private Integer parsePositiveInt(String rawValue, int defaultValue) {
        if (rawValue == null || rawValue.isBlank()) {
            return defaultValue;
        }
        try {
            int parsed = Integer.parseInt(rawValue);
            return parsed > 0 ? parsed : null;
        } catch (NumberFormatException _) {
            return null;
        }
    }

    private Integer parseNonNegativeInt(String rawValue, int defaultValue) {
        if (rawValue == null || rawValue.isBlank()) {
            return defaultValue;
        }
        try {
            int parsed = Integer.parseInt(rawValue);
            return parsed >= 0 ? parsed : null;
        } catch (NumberFormatException _) {
            return null;
        }
    }

    private boolean requireGet(HttpExchange exchange) throws IOException {
        if ("GET".equalsIgnoreCase(exchange.getRequestMethod())) {
            return true;
        }
        exchange.getResponseHeaders().set("Allow", "GET");
        writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
        return false;
    }

    private void handleBookmarkCategories(HttpExchange exchange) throws IOException {
        String method = exchange.getRequestMethod();
        if ("GET".equalsIgnoreCase(method)) {
            writeBookmarkCategories(exchange);
            return;
        }
        if ("POST".equalsIgnoreCase(method)) {
            JSONObject body;
            try {
                body = new JSONObject(com.uiptv.util.ServerUtils.readRequestBodyText(exchange));
            } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
                writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
                return;
            } catch (org.json.JSONException _) {
                writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
                return;
            }
            String name = body.optString("name", "").trim();
            if (name.isEmpty()) {
                writeJsonResponse(exchange, 400, "{\"error\":\"name is required\"}");
                return;
            }
            BookmarkApplicationService.getInstance().addBookmarkCategory(name);
            writeJsonResponse(exchange, 201, "{\"status\":\"created\"}");
            return;
        }
        if ("DELETE".equalsIgnoreCase(method)) {
            String categoryId = getParam(exchange, "categoryId");
            if (categoryId == null || categoryId.isBlank()) {
                writeJsonResponse(exchange, 400, "{\"error\":\"categoryId is required\"}");
                return;
            }
            if (!BookmarkApplicationService.getInstance().removeBookmarkCategory(categoryId)) {
                writeJsonResponse(exchange, 404, "{\"error\":\"Bookmark category not found\"}");
                return;
            }
            writeJsonResponse(exchange, 200, "{\"status\":\"deleted\"}");
            return;
        }
        exchange.getResponseHeaders().set("Allow", "GET,POST,DELETE");
        writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
    }

    private void writeBookmarkCategories(HttpExchange exchange) throws IOException {
        JSONArray categories = new JSONArray();
        List<BookmarkCategory> savedCategories = BookmarkApplicationService.getInstance().listCategories();
        savedCategories.stream().map(DesktopApiV1Dtos::bookmarkCategory).forEach(categories::put);
        generateJsonResponse(exchange, categories.toString());
    }

    private void handleTranslations(HttpExchange exchange) throws IOException {
        if (!requireGet(exchange)) {
            return;
        }
        String rawKeys = getParam(exchange, "keys");
        if (rawKeys == null || rawKeys.isBlank()) {
            writeJsonResponse(exchange, 400, "{\"error\":\"keys are required\"}");
            return;
        }
        String[] keys = rawKeys.split(",", -1);
        if (keys.length > DESKTOP_TRANSLATION_KEYS.size()) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Too many translation keys\"}");
            return;
        }
        JSONObject translations = new JSONObject();
        for (String rawKey : keys) {
            String key = rawKey.trim();
            if (!DESKTOP_TRANSLATION_KEYS.contains(key)) {
                writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported translation key\"}");
                return;
            }
            translations.put(key, I18n.tr(key));
        }
        generateJsonResponse(exchange, translations.toString());
    }

    private void handleRecentBookmarks(HttpExchange exchange) throws IOException {
        String method = exchange.getRequestMethod();
        if ("GET".equalsIgnoreCase(method)) {
            JSONArray items = new JSONArray();
            List<Bookmark> bookmarks = BookmarkApplicationService.getInstance().listRecentBookmarks();
            bookmarks.stream().map(DesktopApiV1Dtos::bookmark).forEach(items::put);
            writeJsonResponse(exchange, 200, new JSONObject()
                    .put("items", items)
                    .put("count", items.length())
                    .toString());
            return;
        }
        if ("DELETE".equalsIgnoreCase(method)) {
            String bookmarkId = getParam(exchange, "bookmarkId");
            if (bookmarkId != null && !bookmarkId.isBlank()) {
                if (!BookmarkApplicationService.getInstance().removeRecentBookmark(bookmarkId)) {
                    writeJsonResponse(exchange, 404, "{\"error\":\"Recent item not found\"}");
                    return;
                }
                writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
                return;
            }
            BookmarkApplicationService.getInstance().clearRecentBookmarks();
            writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
            return;
        }
        exchange.getResponseHeaders().set("Allow", "GET,DELETE");
        writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
    }

    private void handleBookmarks(HttpExchange exchange) throws IOException {
        String method = exchange.getRequestMethod();
        if ("GET".equalsIgnoreCase(method)) {
            Integer offset = parseNonNegativeInt(getParam(exchange, "offset"), 0);
            Integer limit = parsePositiveInt(getParam(exchange, "limit"), 100);
            if (offset == null || limit == null || limit > 200) {
                writeJsonResponse(exchange, 400, "{\"error\":\"offset must be non-negative and limit must be 1-200\"}");
                return;
            }
            JSONArray items = new JSONArray();
            List<Bookmark> bookmarks = BookmarkApplicationService.getInstance().listBookmarks(
                    getParam(exchange, "categoryId"), offset, limit + 1);
            boolean hasMore = bookmarks.size() > limit;
            bookmarks.stream().limit(limit).map(DesktopApiV1Dtos::bookmark).forEach(items::put);
            JSONObject response = new JSONObject()
                    .put("items", items)
                    .put("offset", offset)
                    .put("limit", limit)
                    .put("hasMore", hasMore);
            generateJsonResponse(exchange, response.toString());
            return;
        }
        if ("POST".equalsIgnoreCase(method)) {
            JSONObject body;
            try {
                String rawBody = com.uiptv.util.ServerUtils.readRequestBodyText(exchange);
                body = new JSONObject(rawBody);
            } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
                writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
                return;
            } catch (org.json.JSONException _) {
                writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
                return;
            }
            String accountId = body.optString("accountId", "").trim();
            String categoryDbId = body.optString("categoryId", "").trim();
            String channelDbId = body.optString("channelId", "").trim();
            String bookmarkCategoryId = body.optString("bookmarkCategoryId", "").trim();
            if (accountId.isEmpty() || categoryDbId.isEmpty() || channelDbId.isEmpty()) {
                writeJsonResponse(exchange, 400,
                        "{\"error\":\"accountId, categoryId, and channelId are required\"}");
                return;
            }
            com.uiptv.application.BookmarkSaveResult saved =
                    BookmarkApplicationService.getInstance().saveCachedLiveChannel(
                            accountId, categoryDbId, channelDbId, bookmarkCategoryId);
            if (saved == null) {
                writeJsonResponse(exchange, 404,
                        "{\"error\":\"Cached live channel not found for this account and category\"}");
                return;
            }
            writeJsonResponse(exchange, 200, new JSONObject()
                    .put("status", saved.action())
                    .put("bookmarkId", saved.bookmarkId()).toString());
            return;
        }
        if ("PATCH".equalsIgnoreCase(method)) {
            JSONObject body;
            try {
                body = new JSONObject(com.uiptv.util.ServerUtils.readRequestBodyText(exchange));
            } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
                writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
                return;
            } catch (org.json.JSONException _) {
                writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
                return;
            }
            String bookmarkId = body.optString("bookmarkId", "").trim();
            if (bookmarkId.isEmpty() || !body.has("categoryId")) {
                writeJsonResponse(exchange, 400, "{\"error\":\"bookmarkId and categoryId are required\"}");
                return;
            }
            String categoryId = body.optString("categoryId", "").trim();
            if (!BookmarkApplicationService.getInstance().moveBookmarkToCategory(bookmarkId, categoryId)) {
                writeJsonResponse(exchange, 404, "{\"error\":\"Bookmark or category not found\"}");
                return;
            }
            writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
            return;
        }
        if ("DELETE".equalsIgnoreCase(method)) {
            String bookmarkId = getParam(exchange, "bookmarkId");
            if (bookmarkId == null || bookmarkId.isBlank()) {
                writeJsonResponse(exchange, 400, "{\"error\":\"bookmarkId is required\"}");
                return;
            }
            if (BookmarkApplicationService.getInstance().getBookmark(bookmarkId) == null) {
                writeJsonResponse(exchange, 404, "{\"error\":\"Favourite not found\"}");
                return;
            }
            BookmarkApplicationService.getInstance().deleteBookmark(bookmarkId);
            writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
            return;
        }
        exchange.getResponseHeaders().set("Allow", "GET,POST,PATCH,DELETE");
        writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
    }

    private void handleClearData(HttpExchange exchange, boolean watchingHistory) throws IOException {
        if (!"DELETE".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "DELETE");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        if (watchingHistory) {
            com.uiptv.application.ConfigurationApplicationService.getInstance().clearWatchingNowState();
        } else {
            String accountId = getParam(exchange, "accountId");
            var configuration = com.uiptv.service.ConfigurationService.getInstance();
            if (accountId == null) {
                configuration.clearAllCache();
            } else {
                Account account = AccountService.getInstance().getById(accountId);
                if (account == null) {
                    writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
                    return;
                }
                configuration.clearCache(account);
            }
        }
        writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
    }

    private static String searchTerm(String value) {
        return value == null ? "" : value.strip().toLowerCase(java.util.Locale.ROOT);
    }

    private void handleWatchingNow(HttpExchange exchange) throws IOException {
        if ("DELETE".equalsIgnoreCase(exchange.getRequestMethod())) {
            handleRemoveWatchingNow(exchange);
            return;
        }
        if (!"GET".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "GET,DELETE");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        Integer offset = parseNonNegativeInt(getParam(exchange, "offset"), 0);
        Integer limit = parsePositiveInt(getParam(exchange, "limit"), 100);
        if (offset == null || limit == null || limit > 200) {
            writeJsonResponse(exchange, 400, "{\"error\":\"offset must be non-negative and limit must be 1-200\"}");
            return;
        }
        String search = searchTerm(getParam(exchange, "search"));
        List<WatchingNowSeriesRow> series = WatchingNowApplicationService.getInstance().listSeriesRows().stream()
                .filter(row -> searchTerm(row.seriesTitle()).contains(search)).toList();
        List<WatchingNowVodRow> vod = WatchingNowApplicationService.getInstance().listVodRows().stream()
                .filter(row -> searchTerm(row.vodName()).contains(search)).toList();
        JSONArray seriesItems = new JSONArray();
        JSONArray vodItems = new JSONArray();
        series.stream().skip(offset).limit(limit).forEach(row -> seriesItems.put(
                DesktopApiV1Dtos.watchingNowSeries(
                        row, DesktopWatchingNowPlaybackStore.getInstance().register(row))));
        vod.stream().skip(offset).limit(limit).forEach(row -> vodItems.put(
                DesktopApiV1Dtos.watchingNowVod(
                        row, DesktopWatchingNowPlaybackStore.getInstance().register(row))));
        JSONObject response = new JSONObject()
                .put("series", seriesItems)
                .put("vod", vodItems)
                .put("offset", offset)
                .put("limit", limit)
                .put("hasMoreSeries", series.size() > (long) offset + limit)
                .put("hasMoreVod", vod.size() > (long) offset + limit);
        generateJsonResponse(exchange, response.toString());
    }

    private void handleWatchingNowAction(HttpExchange exchange) throws IOException {
        if (!"POST".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject body = readAccountBody(exchange);
        if (body == null) return;
        if (!Set.of("playbackId", "action").containsAll(body.keySet())) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported Watching Now action field\"}");
            return;
        }
        String playbackId = body.optString("playbackId", "").trim();
        String action = body.optString("action", "").trim();
        if (playbackId.isBlank() || !("save".equals(action) || "remove".equals(action))) {
            writeJsonResponse(exchange, 400, "{\"error\":\"playbackId and a valid action are required\"}");
            return;
        }
        DesktopWatchingNowPlaybackStore.Selection selection =
                DesktopWatchingNowPlaybackStore.getInstance().resolve(playbackId);
        if (selection == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching item not found or expired\"}");
            return;
        }
        var service = com.uiptv.application.WatchingNowApplicationService.getInstance();
        Account account = service.getAccount(selection.accountId());
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }
        if ("series".equals(selection.mode())) {
            if ("save".equals(action)) {
                boolean seriesEntry = selection.episodeId().isBlank();
                service.saveSeriesEpisode(new com.uiptv.application.WatchingNowSeriesActionRequest(
                        selection.accountId(), selection.categoryId(), selection.seriesId(),
                        seriesEntry ? selection.seriesId() : selection.episodeId(),
                        seriesEntry ? selection.seriesTitle() : selection.channel() == null
                                ? "" : selection.channel().getName(),
                        selection.season(), Integer.toString(selection.episodeNum()),
                        selection.categoryDbId(), selection.seriesTitle(), selection.seriesPoster(), List.of()
                ), account);
            } else {
                service.removeSeries(selection.accountId(), selection.categoryId(), selection.seriesId());
            }
        } else if ("vod".equals(selection.mode()) && selection.channel() != null) {
            if ("save".equals(action)) {
                service.saveVod(new com.uiptv.application.WatchingNowVodActionRequest(
                        selection.accountId(), selection.categoryId(), selection.channel().getChannelId(),
                        selection.channel().getName(), selection.channel().getCmd(), selection.channel().getLogo()
                ), account);
            } else {
                service.removeVod(selection.accountId(), selection.categoryId(), selection.channel().getChannelId());
            }
        } else {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported Watching Now item\"}");
            return;
        }
        writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
    }

    private void handleWatchingNowEpisodes(HttpExchange exchange) throws IOException {
        boolean reload = "POST".equalsIgnoreCase(exchange.getRequestMethod());
        if (!reload && !"GET".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "GET,POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        String playbackId = getParam(exchange, "playbackId");
        Integer offset = parseNonNegativeInt(getParam(exchange, "offset"), 0);
        Integer limit = parsePositiveInt(getParam(exchange, "limit"), 100);
        if (playbackId == null || playbackId.isBlank() || offset == null || limit == null || limit > 200) {
            writeJsonResponse(exchange, 400,
                    "{\"error\":\"playbackId and bounded pagination are required\"}");
            return;
        }
        DesktopWatchingNowPlaybackStore store = DesktopWatchingNowPlaybackStore.getInstance();
        DesktopWatchingNowPlaybackStore.Selection series = store.resolve(playbackId);
        if (series == null || !"series".equals(series.mode())) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching series not found or expired\"}");
            return;
        }

        com.uiptv.model.Account account = WatchingNowApplicationService.getInstance()
                .getAccount(series.accountId());
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching account not found\"}");
            return;
        }
        account.setAction(com.uiptv.model.Account.AccountAction.series);
        boolean catalogueSelection = series.episodeId().isEmpty();
        if (reload) {
            List<Channel> refreshed = CatalogApplicationService.getInstance().reloadSeriesEpisodes(
                    new com.uiptv.application.CatalogSeriesEpisodesQuery(series.accountId(),
                            catalogueSelection ? series.categoryDbId() : series.categoryId(), series.seriesId()),
                    catalogueSelection);
            JSONArray items = new JSONArray();
            refreshed.forEach(episode -> items.put(DesktopApiV1Dtos.watchingNowEpisode(
                    episode, store.registerEpisode(series, episode))));
            writeJsonResponse(exchange, 200, new JSONObject().put("items", items).put("hasMore", false).toString());
            return;
        }
        List<Channel> episodes = catalogueSelection
                ? CatalogApplicationService.getInstance().listSeriesEpisodes(
                        new com.uiptv.application.CatalogSeriesEpisodesQuery(series.accountId(), series.categoryDbId(), series.seriesId()))
                : WatchingNowApplicationService.getInstance()
                        .listSeriesEpisodes(series.accountId(), series.categoryId(), series.seriesId());
        JSONArray items = new JSONArray();
        episodes.stream().skip(offset).limit(limit).forEach(episode -> items.put(
                DesktopApiV1Dtos.watchingNowEpisode(
                        episode, store.registerEpisode(series, episode))));
        generateJsonResponse(exchange, new JSONObject()
                .put("items", items)
                .put("offset", offset)
                .put("limit", limit)
                .put("nextOffset", offset + items.length())
                .put("hasMore", episodes.size() > (long) offset + limit)
                .toString());
    }

    private void handleBingeWatchSession(HttpExchange exchange) throws IOException {
        if (!"POST".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject body = readAccountBody(exchange);
        if (body == null) return;
        String playbackId = body.optString("playbackId", "").trim();
        String season = body.optString("season", "").trim();
        DesktopWatchingNowPlaybackStore store = DesktopWatchingNowPlaybackStore.getInstance();
        DesktopWatchingNowPlaybackStore.Selection series = store.resolve(playbackId);
        if (series == null || !"series".equals(series.mode()) || series.seriesId().isBlank() || season.isBlank()) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid series and season are required\"}");
            return;
        }
        com.uiptv.model.Account account = WatchingNowApplicationService.getInstance().getAccount(series.accountId());
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching account not found\"}");
            return;
        }
        List<Channel> seasonEpisodes = series.episodeId().isEmpty()
                ? CatalogApplicationService.getInstance().listSeriesEpisodes(
                        new com.uiptv.application.CatalogSeriesEpisodesQuery(
                                series.accountId(), series.categoryDbId(), series.seriesId()))
                : WatchingNowApplicationService.getInstance()
                        .listSeriesEpisodes(series.accountId(), series.categoryId(), series.seriesId());
        if (seasonEpisodes.isEmpty()) {
            writeJsonResponse(exchange, 422, "{\"error\":\"No episodes were found for this season\"}");
            return;
        }
        account.setAction(com.uiptv.model.Account.AccountAction.series);
        com.uiptv.model.SeriesWatchState watchState = com.uiptv.service.SeriesWatchStateService.getInstance()
                .getSeriesLastWatched(series.accountId(), series.categoryId(), series.seriesId());
        String token = com.uiptv.service.BingeWatchService.getInstance().createSession(
                account, series.seriesId(), series.categoryId(), season, seasonEpisodes, watchState);
        if (token == null || token.isBlank()) {
            writeJsonResponse(exchange, 422, "{\"error\":\"Unable to prepare the season playlist\"}");
            return;
        }
        var bingeWatch = com.uiptv.service.BingeWatchService.getInstance();
        var first = bingeWatch.getPlaylistItems(token).getFirst();
        String firstPlaybackId = seasonEpisodes.stream()
                .filter(episode -> first.episodeId().equals(episode.getChannelId()))
                .filter(episode -> first.season().equals(
                        episode.getSeason() == null || episode.getSeason().isBlank()
                                ? "1" : episode.getSeason().replaceFirst("^0+(?!$)", "")))
                .findFirst()
                .map(episode -> store.registerEpisode(series, episode))
                .orElse("");
        writeJsonResponse(exchange, 200, new JSONObject()
                .put("playlistUrl", bingeWatch.buildPlaylistUrl(token))
                .put("firstEpisodePlaybackId", firstPlaybackId)
                .put("firstEpisodeTitle", first.episodeName())
                .put("firstEpisodeNumber", first.episodeNumber())
                .toString());
    }

    private void handleRemoveWatchingNow(HttpExchange exchange) throws IOException {
        String playbackId = getParam(exchange, "playbackId");
        if (playbackId == null || playbackId.isBlank()) {
            writeJsonResponse(exchange, 400, "{\"error\":\"playbackId is required\"}");
            return;
        }
        DesktopWatchingNowPlaybackStore.Selection selection =
                DesktopWatchingNowPlaybackStore.getInstance().resolve(playbackId);
        if (selection == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching item not found or expired\"}");
            return;
        }
        if ("series".equals(selection.mode()) && selection.episodeId().isEmpty()) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching entry not found\"}");
            return;
        }
        if ("series".equals(selection.mode())) {
            WatchingNowApplicationService.getInstance().removeSeries(
                    selection.accountId(), selection.categoryId(), selection.seriesId());
        } else if ("vod".equals(selection.mode()) && selection.channel() != null
                && selection.channel().getChannelId() != null
                && !selection.channel().getChannelId().isBlank()) {
            WatchingNowApplicationService.getInstance().removeVod(
                    selection.accountId(), selection.categoryId(), selection.channel().getChannelId());
        } else {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching item not found or expired\"}");
            return;
        }
        writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
    }

    private void handleWatchingNowDetails(HttpExchange exchange) throws IOException {
        if (!requireGet(exchange)) {
            return;
        }
        String playbackId = getParam(exchange, "playbackId");
        DesktopWatchingNowPlaybackStore.Selection series =
                DesktopWatchingNowPlaybackStore.getInstance().resolve(playbackId);
        if (series == null || !"series".equals(series.mode())) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Watching series not found or expired\"}");
            return;
        }

        try {
            var details = CatalogApplicationService.getInstance().getSeriesDetails(
                    new com.uiptv.application.CatalogSeriesDetailsQuery(
                            series.accountId(), series.categoryId(), series.seriesId(), series.seriesTitle()));
            JSONObject info = details.seasonInfo() == null ? new JSONObject() : details.seasonInfo();
            String name = info.optString("name", "").trim();
            String poster = info.optString("cover", "").trim();
            JSONObject response = new JSONObject()
                    .put("name", name.isEmpty() ? series.seriesTitle() : name)
                    .put("poster", poster.isEmpty() ? series.seriesPoster() : poster)
                    .put("plot", info.optString("plot", ""))
                    .put("rating", info.optString("rating", ""))
                    .put("genre", info.optString("genre", ""))
                    .put("releaseDate", info.optString("releaseDate", ""))
                    .put("episodesMeta", details.episodesMeta() == null ? new JSONArray() : details.episodesMeta())
                    .put("episodesCount", details.episodes() == null ? 0 : details.episodes().length());
            generateJsonResponse(exchange, response.toString());
        } catch (RuntimeException error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Watching series details failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 502, "{\"error\":\"Unable to load series details\"}");
        }
    }

    private void handleAccounts(HttpExchange exchange) throws IOException {
        String method = exchange.getRequestMethod();
        if ("GET".equalsIgnoreCase(method)) {
            JSONArray response = new JSONArray();
            for (AccountResolver.AccountRow account : AccountApplicationService.getInstance().listAccounts()) {
                response.put(DesktopApiV1Dtos.accountSummary(account));
            }
            writeJsonResponse(exchange, 200, response.toString());
            return;
        }
        if (!"POST".equalsIgnoreCase(method)) {
            exchange.getResponseHeaders().set("Allow", "GET,POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject body = readAccountBody(exchange);
        if (body == null) {
            return;
        }
        if (!ACCOUNT_EDIT_FIELDS.containsAll(body.keySet())) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported account field\"}");
            return;
        }
        try {
            Account account = new Account();
            applyAccountFields(account, body);
            AccountService.getInstance().save(account);
            Account savedAccount = AccountService.getInstance().getByName(account.getAccountName());
            if (savedAccount == null) {
                throw new IllegalStateException("Saved account could not be reloaded");
            }
            writeJsonResponse(exchange, 201, DesktopApiV1Dtos.accountDetails(savedAccount).toString());
        } catch (IllegalArgumentException error) {
            writeJsonResponse(exchange, 400, new JSONObject().put("error", error.getMessage()).toString());
        } catch (Exception error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Desktop account creation failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 422, "{\"error\":\"Unable to create account\"}");
        }
    }

    private JSONObject readAccountBody(HttpExchange exchange) throws IOException {
        try {
            return new JSONObject(com.uiptv.util.ServerUtils.readRequestBodyText(exchange));
        } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
            writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
        } catch (org.json.JSONException _) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
        }
        return null;
    }

    private void applyAccountFields(Account account, JSONObject body) {
        String accountName = accountString(body, "accountName", account.getAccountName()).trim();
        String type = accountString(body, "type", account.getType() == null ? "" : account.getType().name())
                .trim();
        if (accountName.isBlank() || type.isBlank()) {
            throw new IllegalArgumentException("accountName and type are required");
        }
        account.setAccountName(accountName);
        account.setType(AccountType.valueOf(type));
        account.setUsername(accountString(body, "username", account.getUsername()));
        account.setPassword(accountString(body, "password", account.getPassword()));
        if (body.has("xtremeCredentials")) {
            if (account.getType() != AccountType.XTREME_API || !(body.opt("xtremeCredentials") instanceof JSONArray credentials)) {
                throw new IllegalArgumentException("xtremeCredentials require an Xtreme account and a JSON array");
            }
            var entries = com.uiptv.util.XtremeCredentialsJson.parse(credentials.toString());
            if (entries.isEmpty() || entries.size() != credentials.length()) {
                throw new IllegalArgumentException("Each Xtreme credential must have a distinct username/password pair");
            }
            var primary = com.uiptv.util.XtremeCredentialsJson.resolveDefault(entries);
            account.setXtremeCredentialsJson(com.uiptv.util.XtremeCredentialsJson.toJson(entries));
            account.setUsername(primary.username());
            account.setPassword(primary.password());
        }
        account.setUrl(accountString(body, "url", account.getUrl()));
        account.setMacAddress(accountString(body, "macAddress", account.getMacAddress()));
        account.setMacAddressList(accountString(body, "macAddressList", account.getMacAddressList()));
        account.setSerialNumber(accountString(body, "serialNumber", account.getSerialNumber()));
        account.setDeviceId1(accountString(body, "deviceId1", account.getDeviceId1()));
        account.setDeviceId2(accountString(body, "deviceId2", account.getDeviceId2()));
        account.setSignature(accountString(body, "signature", account.getSignature()));
        account.setEpg(accountString(body, "epg", account.getEpg()));
        account.setM3u8Path(accountString(body, "m3u8Path", account.getM3u8Path()));
        account.setHttpMethod(accountString(body, "httpMethod", account.getHttpMethod()));
        account.setTimezone(accountString(body, "timezone", account.getTimezone()));
        account.setPinToTop(accountBoolean(body, "pinToTop", account.isPinToTop()));
        account.setCacheEnabled(accountBoolean(body, "cacheEnabled", account.isCacheEnabled()));
        account.setResolveChainAndDeepRedirects(
                accountBoolean(body, "resolveChainAndDeepRedirects", account.isResolveChainAndDeepRedirects()));
        account.setWebPlaybackProxy(accountBoolean(body, "webPlaybackProxy", account.isWebPlaybackProxy()));
        account.setParentalLock(accountBoolean(body, "parentalLock", account.isParentalLock()));
    }

    private void handleRemoveCachedCategories(HttpExchange exchange) throws IOException {
        if (!"POST".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        JSONObject body;
        try {
            body = new JSONObject(com.uiptv.util.ServerUtils.readRequestBodyText(exchange));
        } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
            writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
            return;
        } catch (org.json.JSONException _) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid JSON request body is required\"}");
            return;
        }
        if (!Set.of("accountId", "mode", "categoryIds").containsAll(body.keySet())) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported category removal field\"}");
            return;
        }
        String accountId = body.optString("accountId", "").trim();
        String modeValue = body.optString("mode", "itv").trim();
        JSONArray categoryIds = body.optJSONArray("categoryIds");
        if (accountId.isBlank() || categoryIds == null || categoryIds.length() == 0) {
            writeJsonResponse(exchange, 400,
                    "{\"error\":\"accountId and at least one category ID are required\"}");
            return;
        }
        Account account = AccountService.getInstance().getById(accountId);
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }
        try {
            Account.AccountAction mode = Account.AccountAction.valueOf(modeValue);
            List<String> ids = new java.util.ArrayList<>();
            for (int i = 0; i < categoryIds.length(); i++) {
                Object value = categoryIds.get(i);
                if (!(value instanceof String categoryId) || categoryId.isBlank()) {
                    throw new IllegalArgumentException("Category IDs must be non-empty strings");
                }
                if ("all".equalsIgnoreCase(categoryId.trim())) {
                    throw new IllegalArgumentException("The All category cannot be removed");
                }
                ids.add(categoryId);
            }
            account.setAction(mode);
            com.uiptv.service.CategoryCacheRemovalResult result =
                    CategoryCacheRemovalService.getInstance().removeCachedCategories(account, ids);
            writeJsonResponse(exchange, 200, new JSONObject()
                    .put("mode", result.mode().name())
                    .put("requestedCategoryCount", result.requestedCategoryCount())
                    .put("removedCategoryCount", result.removedCategoryCount())
                    .put("removedItemCount", result.removedItemCount())
                    .toString());
        } catch (IllegalArgumentException error) {
            writeJsonResponse(exchange, 400, new JSONObject().put("error", error.getMessage()).toString());
        } catch (Exception error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Desktop category cache removal failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 422, "{\"error\":\"Unable to remove cached categories\"}");
        }
    }

    private void handleAccount(HttpExchange exchange, String accountId) throws IOException {
        if (accountId.isBlank() || accountId.contains("/")) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid account ID is required\"}");
            return;
        }
        Account account = AccountService.getInstance().getById(accountId);
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }

        String method = exchange.getRequestMethod();
        if ("GET".equalsIgnoreCase(method)) {
            generateJsonResponse(exchange, DesktopApiV1Dtos.accountDetails(account).toString());
            return;
        }
        if ("DELETE".equalsIgnoreCase(method)) {
            AccountService.getInstance().delete(accountId);
            writeJsonResponse(exchange, 200, "{\"status\":\"deleted\"}");
            return;
        }
        if (!"PUT".equalsIgnoreCase(method)) {
            exchange.getResponseHeaders().set("Allow", "GET,PUT,DELETE");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }

        JSONObject body = readAccountBody(exchange);
        if (body == null) {
            return;
        }
        if (!ACCOUNT_EDIT_FIELDS.containsAll(body.keySet())) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported account field\"}");
            return;
        }
        try {
            applyAccountFields(account, body);
            AccountService.getInstance().save(account);
            Account savedAccount = AccountService.getInstance().getByName(account.getAccountName());
            if (savedAccount == null) {
                throw new IllegalStateException("Saved account could not be reloaded");
            }
            writeJsonResponse(exchange, 200, DesktopApiV1Dtos.accountDetails(savedAccount).toString());
        } catch (IllegalArgumentException error) {
            writeJsonResponse(exchange, 400, new JSONObject().put("error", error.getMessage()).toString());
        } catch (Exception error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Desktop account update failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 422, "{\"error\":\"Unable to save account changes\"}");
        }
    }

    private void handleAccountMacVerification(HttpExchange exchange, String accountId) throws IOException {
        if (!"POST".equalsIgnoreCase(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", "POST");
            writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            return;
        }
        if (accountId.isBlank() || accountId.contains("/")) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid account ID is required\"}");
            return;
        }
        JSONObject body = readAccountBody(exchange);
        if (body == null) {
            return;
        }
        if (!Set.of("macAddress").containsAll(body.keySet())) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Unsupported MAC verification field\"}");
            return;
        }
        String macAddress = body.optString("macAddress", "").trim();
        if (macAddress.isBlank() || macAddress.length() > 128) {
            writeJsonResponse(exchange, 400, "{\"error\":\"A valid MAC address is required\"}");
            return;
        }
        Account account = AccountService.getInstance().getById(accountId);
        if (account == null) {
            writeJsonResponse(exchange, 404, "{\"error\":\"Account not found\"}");
            return;
        }
        if (account.getType() != AccountType.STALKER_PORTAL) {
            writeJsonResponse(exchange, 400, "{\"error\":\"MAC verification is only supported for Stalker Portal accounts\"}");
            return;
        }

        try {
            Account verificationAccount = com.uiptv.util.AccountCopyUtil.detachedCopy(account);
            boolean valid = new CacheServiceImpl().verifyMacAddress(verificationAccount, macAddress);
            AccountInfo info = HandshakeService.getInstance().fetchAccountInfo(
                    com.uiptv.util.AccountCopyUtil.copyForMac(verificationAccount, macAddress));
            JSONObject response = new JSONObject()
                    .put("macAddress", macAddress)
                    .put("valid", valid)
                    .put("expiryDate", info == null ? "" : info.getExpireDate())
                    .put("status", info == null || info.getAccountStatus() == null
                            ? "unknown" : info.getAccountStatus().toDisplay());
            writeJsonResponse(exchange, 200, response.toString());
        } catch (Exception error) {
            com.uiptv.util.AppLog.addErrorLog(HttpDesktopApiV1GatewayServer.class,
                    "Desktop Stalker MAC verification failed (" + error.getClass().getSimpleName() + ")");
            writeJsonResponse(exchange, 502, "{\"error\":\"Unable to verify MAC address\"}");
        }
    }

    private String accountString(JSONObject body, String key, String fallback) {
        if (!body.has(key)) {
            return fallback == null ? "" : fallback;
        }
        Object value = body.opt(key);
        if (value == JSONObject.NULL) {
            return "";
        }
        if (value instanceof String text) {
            return text;
        }
        throw new IllegalArgumentException(key + " must be a string");
    }

    private boolean accountBoolean(JSONObject body, String key, boolean fallback) {
        if (!body.has(key)) {
            return fallback;
        }
        Object value = body.opt(key);
        if (value instanceof Boolean result) {
            return result;
        }
        throw new IllegalArgumentException(key + " must be a boolean");
    }
}
