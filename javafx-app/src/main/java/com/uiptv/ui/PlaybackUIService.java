package com.uiptv.ui;

import com.uiptv.model.Account;
import com.uiptv.model.AccountMediaContext;
import com.uiptv.model.Channel;
import com.uiptv.model.Configuration;
import com.uiptv.model.PlayerResponse;
import com.uiptv.player.ExternalMpvPlayer;
import com.uiptv.player.PlayerChannelNavigation;
import com.uiptv.application.PlaybackResolutionException;
import com.uiptv.service.ConfigurationService;
import com.uiptv.service.HandshakeService;
import com.uiptv.service.PlayerService;
import com.uiptv.ui.util.UiServerUrlUtil;
import com.uiptv.util.AccountType;
import com.uiptv.util.AppLog;
import com.uiptv.util.ExternalPlayerCommand;
import com.uiptv.util.I18n;
import com.uiptv.util.PlayerPathDisplayName;
import com.uiptv.util.ServerUrlUtil;
import javafx.scene.Node;
import javafx.scene.Cursor;
import org.json.JSONObject;

import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;

import static com.uiptv.player.MediaPlayerFactory.getPlayer;
import static com.uiptv.player.MediaPlayerFactory.getPlayerType;
import static com.uiptv.player.api.VideoPlayerInterface.PlayerType.DUMMY;
import static com.uiptv.util.StringUtils.isBlank;
import static com.uiptv.widget.UIptvAlert.showConfirmationAlert;
import static com.uiptv.widget.UIptvAlert.showErrorAlert;
import static javafx.application.Platform.runLater;

public final class PlaybackUIService {
    static final String WEB_BROWSER_PLAYER_PATH = "__web_browser_player__";
    static final String EMBEDDED_PLAYER_PATH = "__embedded_player__";
    private static final String PLAYLIST_RESOLUTION_FAILURE = "Playback failed: unable to resolve playlist URL.";
    private static final String EMBEDDED_PLAYER = "embedded player";
    private static final String DEFAULT_MODE = "series";
    /** Prevent out-of-order URL resolution from repeatedly resetting the embedded player. */
    private static final AtomicLong PLAYBACK_REQUEST_SEQUENCE = new AtomicLong();
    private static final ExecutorService PLAYBACK_EXECUTOR = Executors.newVirtualThreadPerTaskExecutor();
    private static final ExternalMpvPlayer EXTERNAL_MPV = new ExternalMpvPlayer();
    private static final MpvNowPlayingPanel MPV_PANEL = new MpvNowPlayingPanel();
    private static final AtomicReference<Future<?>> currentPlaybackResolution = new AtomicReference<>();
    private static final AtomicReference<Node> currentPlaybackSource = new AtomicReference<>();
    private static final AtomicLong MPV_SELECTION_SEQUENCE = new AtomicLong();

    private PlaybackUIService() {
    }

    static void shutdownExternalMpv() {
        MPV_SELECTION_SEQUENCE.incrementAndGet();
        MPV_PANEL.shutdown();
        EXTERNAL_MPV.shutdown();
    }

    public static void connectToRunningMpvOnStartup(Configuration configuration) {
        if (!shouldAttachRunningMpv(configuration)) return;
        long selectionSequence = MPV_SELECTION_SEQUENCE.get();
        AtomicReference<MpvNowPlayingPanel.Selection> selection = new AtomicReference<>();
        EXTERNAL_MPV.attachToExistingMpv((controls, initialStatus) -> runLater(() -> {
            if (selectionSequence != MPV_SELECTION_SEQUENCE.get()) return;
            MpvNowPlayingPanel.Selection attached = MPV_PANEL.beginAttachedSession();
            selection.set(attached);
            MPV_PANEL.connect(attached, controls);
            MPV_PANEL.status(attached, initialStatus);
        }), status -> {
            if (selectionSequence != MPV_SELECTION_SEQUENCE.get()) return;
            MpvNowPlayingPanel.Selection attached = selection.get();
            if (attached != null) MPV_PANEL.status(attached, status);
        });
    }

    static boolean shouldAttachRunningMpv(Configuration configuration) {
        return configuration != null && configuration.isMpvJsonIpcEnabled();
    }

    public static Node createExternalMpvControls() {
        return MPV_PANEL.createControls();
    }

    /** Invalidates late provider responses as well as interrupting cancellable HTTP work. */
    public static void cancelPendingPlayback() {
        PLAYBACK_REQUEST_SEQUENCE.incrementAndGet();
        Node source = currentPlaybackSource.getAndSet(null);
        if (source != null) source.setCursor(null);
        Future<?> pending = currentPlaybackResolution.getAndSet(null);
        if (pending != null) pending.cancel(true);
    }

    public static List<PlayerOption> getConfiguredPlayerOptions() {
        return getConfiguredPlayerOptions(ConfigurationService.getInstance().read());
    }

    static List<PlayerOption> getConfiguredPlayerOptions(Configuration configuration) {
        String player1 = configuration == null ? "" : configuration.getPlayerPath1();
        String player2 = configuration == null ? "" : configuration.getPlayerPath2();
        String player3 = configuration == null ? "" : configuration.getPlayerPath3();
        return List.of(
                new PlayerOption(I18n.tr("autoEmbeddedPlayer"), EMBEDDED_PLAYER_PATH),
                new PlayerOption(I18n.tr("configDefaultWebBrowserPlayer"), WEB_BROWSER_PLAYER_PATH),
                new PlayerOption(PlayerPathDisplayName.withPlayerName(I18n.tr("autoPlayer1"), player1), player1),
                new PlayerOption(PlayerPathDisplayName.withPlayerName(I18n.tr("autoPlayer2"), player2), player2),
                new PlayerOption(PlayerPathDisplayName.withPlayerName(I18n.tr("autoPlayer3"), player3), player3)
        );
    }

    public static void play(Node source, PlaybackRequest request) {
        Account playbackAccount = request == null ? null : request.accountForPlayback();
        if (!validPlaybackRequest(source, request, playbackAccount)) {
            return;
        }
        cancelPendingPlayback();
        if (ExternalPlayerCommand.isMpv(request.playerPath)) {
            EXTERNAL_MPV.suspendRecovery();
        }
        long requestSequence = PLAYBACK_REQUEST_SEQUENCE.incrementAndGet();
        currentPlaybackSource.set(source);
        Configuration configuration = ConfigurationService.getInstance().read();
        PlaybackModeContext context = buildPlaybackModeContext(configuration, request, playbackAccount);
        updateNavigationQueue(request, isEmbeddedPlayback(request, context));
        source.setCursor(Cursor.WAIT);
        if (handleImmediatePlayback(context, request, playbackAccount)) {
            source.setCursor(null);
            return;
        }
        Future<?> resolution = submitPlaybackResolution(source, request, playbackAccount, context, requestSequence);
        currentPlaybackResolution.set(resolution);
    }

    private static boolean validPlaybackRequest(Node source, PlaybackRequest request, Account playbackAccount) {
        return source != null && request != null && playbackAccount != null && request.channel != null;
    }

    private static boolean handleImmediatePlayback(PlaybackModeContext context, PlaybackRequest request,
                                                    Account playbackAccount) {
        return handleBrowserPlayback(context, request, playbackAccount)
                || handleDrmBrowserFallback(context, request, playbackAccount);
    }

    private static Future<?> submitPlaybackResolution(Node source, PlaybackRequest request, Account playbackAccount,
                                                      PlaybackModeContext context, long requestSequence) {
        java.util.concurrent.CompletionStage<Void> ready = prepareEmbeddedPlayer(request, playbackAccount, context);
        return PLAYBACK_EXECUTOR.submit(() -> resolvePlayback(source, request, playbackAccount, context, requestSequence, ready));
    }

    private static void resolvePlayback(Node source, PlaybackRequest request, Account playbackAccount,
                                        PlaybackModeContext context, long requestSequence,
                                        java.util.concurrent.CompletionStage<Void> ready) {
        try {
            resolveAndLaunch(request, playbackAccount, context, requestSequence, ready);
        } catch (InterruptedException _) {
            Thread.currentThread().interrupt();
        } catch (PlaybackResolutionException _) {
            showResolutionFailure(request, context, requestSequence, null);
        } catch (java.util.concurrent.ExecutionException | IOException error) {
            showResolutionFailure(request, context, requestSequence, error);
        } finally {
            clearPlaybackState(source, requestSequence);
        }
    }

    private static void resolveAndLaunch(PlaybackRequest request, Account playbackAccount,
                                         PlaybackModeContext context, long requestSequence,
                                         java.util.concurrent.CompletionStage<Void> ready)
            throws InterruptedException, java.util.concurrent.ExecutionException, IOException {
        if (!isPlaybackCurrent(requestSequence)) return;
        ready.toCompletableFuture().get();
        if (!isPlaybackCurrent(requestSequence)) return;
        PlayerResponse response = resolvePlayerResponse(request, playbackAccount);
        if (!isPlaybackCurrent(requestSequence)) return;
        response.setFromChannel(request.channel, playbackAccount);
        runLater(() -> launchIfCurrent(context, request, response, requestSequence));
    }

    private static boolean isPlaybackCurrent(long requestSequence) {
        return !Thread.currentThread().isInterrupted() && requestSequence == PLAYBACK_REQUEST_SEQUENCE.get();
    }

    private static void launchIfCurrent(PlaybackModeContext context, PlaybackRequest request,
                                        PlayerResponse response, long requestSequence) {
        if (requestSequence == PLAYBACK_REQUEST_SEQUENCE.get()) {
            launchResolvedPlayback(context, request, response, requestSequence);
        }
    }

    private static java.util.concurrent.CompletionStage<Void> prepareEmbeddedPlayer(PlaybackRequest request,
                                                                                     Account playbackAccount,
                                                                                     PlaybackModeContext context) {
        if (!isEmbeddedPlayback(request, context)) return java.util.concurrent.CompletableFuture.completedFuture(null);
        var player = Objects.requireNonNull(getPlayer(), EMBEDDED_PLAYER);
        player.stopForReload();
        java.util.concurrent.CompletionStage<Void> ready = player.playbackReady();
        player.updateChannelInfo(request.channel, playbackAccount);
        player.showLoading();
        return ready;
    }

    private static boolean isEmbeddedPlayback(PlaybackRequest request, PlaybackModeContext context) {
        return context.playerPathIsEmbedded() || (isBlank(request.playerPath) && context.useEmbeddedPlayerConfig());
    }

    static void updateNavigationQueue(PlaybackRequest request, boolean embeddedPlayback) {
        if (embeddedPlayback || ExternalPlayerCommand.isMpv(request.playerPath)) {
            if (!PlayerChannelNavigation.isNavigationInProgress()) {
                PlayerChannelNavigation.setQueue(request.navigationQueue);
            }
        } else {
            PlayerChannelNavigation.clear();
        }
    }

    private static void showResolutionFailure(PlaybackRequest request, PlaybackModeContext context,
                                               long requestSequence, Exception error) {
        runLater(() -> {
            if (requestSequence != PLAYBACK_REQUEST_SEQUENCE.get()) return;
            if (isEmbeddedPlayback(request, context)) getPlayer().showPlaybackError();
            else if (ExternalPlayerCommand.isMpv(request.playerPath)) {
                String reason = error == null ? "provider returned no playback URL" : error.getClass().getSimpleName();
                AppLog.addWarningLog(PlaybackUIService.class, "External MPV playback URL resolution failed: " + reason);
            } else {
                showErrorAlert(request.errorPrefix + (error == null ? "" : error.getMessage()));
            }
        });
    }

    private static void clearPlaybackState(Node source, long requestSequence) {
        runLater(() -> {
            if (requestSequence == PLAYBACK_REQUEST_SEQUENCE.get() || currentPlaybackResolution.get() == null) {
                source.setCursor(null);
                if (requestSequence == PLAYBACK_REQUEST_SEQUENCE.get()) {
                    currentPlaybackSource.compareAndSet(source, null);
                    currentPlaybackResolution.set(null);
                }
            }
        });
    }

    public static void playDirectUrl(String playerPath, String url, String errorPrefix) {
        playDirectUrl(playerPath, url, errorPrefix, (AccountMediaContext) null, null);
    }

    public static void playDirectUrl(String playerPath, String url, String errorPrefix, Account account, Channel channel) {
        playDirectUrl(playerPath, url, errorPrefix, AccountMediaContext.from(account), channel);
    }

    public static void playDirectUrl(String playerPath, String url, String errorPrefix, AccountMediaContext mediaContext, Channel channel) {
        if (isBlank(url)) {
            showErrorAlert(isBlank(errorPrefix) ? PLAYLIST_RESOLUTION_FAILURE : errorPrefix + "unable to resolve playlist URL.");
            return;
        }
        Account playbackAccount = mediaContext == null ? null : mediaContext.toAccount();
        PlayerResponse response = new PlayerResponse(url);
        if (channel != null) {
            response.setFromChannel(channel, playbackAccount);
        }
        if (isEmbeddedPlayerPath(playerPath)) {
            cancelPendingPlayback();
            playEmbedded(response, true);
            return;
        }
        if (isBrowserPlayerPath(playerPath)) {
            if (!UiServerUrlUtil.ensureServerForWebPlayback()) {
                showErrorAlert(isBlank(errorPrefix) ? PLAYLIST_RESOLUTION_FAILURE : errorPrefix + "unable to start local web player.");
                return;
            }
            String browserUrl = buildBrowserDirectPlaybackUrl(url, playbackAccount, channel);
            UiServerUrlUtil.openInBrowser(browserUrl);
            return;
        }
        if (isBlank(playerPath)) {
            showErrorAlert(I18n.tr("autoNoDefaultPlayerConfigured"));
            return;
        }
        if (ExternalPlayerCommand.isMpv(playerPath)) {
            cancelPendingPlayback();
            long sequence = PLAYBACK_REQUEST_SEQUENCE.get();
            playExternalMpv(playerPath, url, playbackAccount, channel, null, () -> url, sequence);
        } else {
            com.uiptv.util.Platform.executeCommand(playerPath, url);
        }
    }

    private static PlaybackModeContext buildPlaybackModeContext(Configuration configuration, PlaybackRequest request, Account playbackAccount) {
        boolean useEmbeddedPlayerConfig = configuration != null && configuration.isEmbeddedPlayer();
        boolean browserIsDefaultConfig = configuration != null
                && WEB_BROWSER_PLAYER_PATH.equalsIgnoreCase(String.valueOf(configuration.getDefaultPlayerPath()).trim());
        boolean playerPathIsEmbedded = isEmbeddedPlayerPath(request.playerPath);
        boolean playerPathIsBrowser = WEB_BROWSER_PLAYER_PATH.equalsIgnoreCase(String.valueOf(request.playerPath).trim());
        String mode = playbackAccount.getAction() == null ? "itv" : playbackAccount.getAction().name();
        return new PlaybackModeContext(useEmbeddedPlayerConfig, browserIsDefaultConfig, playerPathIsEmbedded, playerPathIsBrowser, mode);
    }

    private static boolean handleBrowserPlayback(PlaybackModeContext context, PlaybackRequest request, Account playbackAccount) {
        if (!context.playerPathIsBrowser()) {
            return false;
        }
        return openBrowserPlayback(context.mode(), I18n.tr("autoUnableToStartLocalWebServerForBrowserPlayback"), request, playbackAccount);
    }

    private static boolean handleDrmBrowserFallback(PlaybackModeContext context, PlaybackRequest request, Account playbackAccount) {
        if (!request.allowDrmBrowserFallback || !PlayerService.getInstance().isDrmProtected(request.channel)) {
            return false;
        }
        if (!context.browserIsDefaultConfig()) {
            String localServerUrl = ServerUrlUtil.getLoopbackServerUrl();
            boolean confirmed = showConfirmationAlert(I18n.tr("autoDrmBrowserOnlyConfirm", localServerUrl));
            if (!confirmed) {
                return true;
            }
        }
        return openBrowserPlayback(context.mode(), I18n.tr("autoUnableToStartLocalWebServerForDRMPlayback"), request, playbackAccount);
    }

    private static boolean openBrowserPlayback(String mode, String startupFailureMessage, PlaybackRequest request, Account playbackAccount) {
        if (!UiServerUrlUtil.ensureServerForWebPlayback()) {
            showErrorAlert(startupFailureMessage);
            return true;
        }
        if (request == null || playbackAccount == null) {
            return false;
        }
        String browserUrl = PlayerService.getInstance()
                .buildDrmBrowserPlaybackUrl(
                        playbackAccount,
                        request.channel,
                        request.categoryId,
                        mode,
                        request.seriesId,
                        request.seriesCategoryId
                );
        UiServerUrlUtil.openInBrowser(browserUrl);
        return true;
    }

    private static PlayerResponse resolvePlayerResponse(PlaybackRequest request, Account playbackAccount) throws IOException {
        String channelId = isBlank(request.channelId) ? request.channel.getChannelId() : request.channelId;
        if (isBlank(request.seriesId)) {
            return PlayerService.getInstance().get(playbackAccount, request.channel, channelId);
        }
        return PlayerService.getInstance().get(playbackAccount, request.channel, channelId, request.seriesId, request.seriesCategoryId);
    }

    private static void launchResolvedPlayback(PlaybackModeContext context, PlaybackRequest request,
                                               PlayerResponse response, long requestSequence) {
        if (context.playerPathIsEmbedded()) {
            playPreparedEmbedded(response);
            return;
        }
        if (isBlank(request.playerPath)) {
            if (context.useEmbeddedPlayerConfig()) {
                playPreparedEmbedded(response);
            } else {
                showErrorAlert(I18n.tr("autoNoDefaultPlayerConfigured"));
            }
            return;
        }
        if (ExternalPlayerCommand.isMpv(request.playerPath)) {
            Account account = request.accountForPlayback();
            playExternalMpv(request.playerPath, response.getUrl(), account, request.channel, request.navigationQueue,
                    () -> resolveMpvRecoveryUrl(request), requestSequence);
        } else {
            com.uiptv.util.Platform.executeCommand(request.playerPath, response.getUrl());
        }
    }

    static String resolveMpvRecoveryUrl(PlaybackRequest request) throws IOException {
        Account account = request.accountForPlayback();
        if (account.getType() == AccountType.STALKER_PORTAL) {
            HandshakeService.getInstance().hardTokenRefresh(account);
            if (!account.isConnected() || Thread.currentThread().isInterrupted()) {
                throw new IOException("Stalker playback token could not be refreshed");
            }
        }
        PlayerResponse response = resolvePlayerResponse(request, account);
        return response == null ? null : response.getUrl();
    }

    private static void playExternalMpv(String playerPath, String url, Account account, Channel channel,
                                        PlayerChannelNavigation.Queue queue, ExternalMpvPlayer.RefreshUrl refresh,
                                        long sequence) {
        MPV_SELECTION_SEQUENCE.incrementAndGet();
        Configuration configuration = ConfigurationService.getInstance().read();
        if (configuration != null && !configuration.isMpvJsonIpcEnabled()) {
            EXTERNAL_MPV.detach();
            MPV_PANEL.shutdown();
            com.uiptv.util.Platform.executeCommand(playerPath, url);
            return;
        }
        boolean live = account != null && !Account.NOT_LIVE_TV_CHANNELS.contains(account.getAction());
        var selection = MPV_PANEL.begin(account, channel, live, queue);
        var controls = EXTERNAL_MPV.play(playerPath, url, live, refresh,
                status -> MPV_PANEL.status(selection, status),
                () -> logMpvWarningIfCurrent(sequence,
                        "External MPV could not start playback (unsupported format or network error)."),
                () -> logMpvWarningIfCurrent(sequence,
                        "External MPV playback ended after a stream or connection failure."));
        MPV_PANEL.connect(selection, controls);
    }

    static void logMpvWarningIfCurrent(long sequence, String message) {
        if (sequence == PLAYBACK_REQUEST_SEQUENCE.get()) {
            AppLog.addWarningLog(PlaybackUIService.class, message);
        }
    }

    private static void playEmbedded(PlayerResponse response, boolean enabled) {
        if (!enabled) {
            showErrorAlert(I18n.tr("autoEmbeddedPlayerNotEnabled"));
            return;
        }
        var player = Objects.requireNonNull(getPlayer(), EMBEDDED_PLAYER);
        if (getPlayerType() == DUMMY) {
            showErrorAlert(I18n.tr("autoEmbeddedPlayerUnavailable"));
            return;
        }
        player.stopForReload();
        player.play(response);
    }

    private static void playPreparedEmbedded(PlayerResponse response) {
        // play() already prepared a fresh session before URL resolution.
        // A second teardown here races startup and needlessly ages the new token.
        if (getPlayerType() == DUMMY) {
            showErrorAlert(I18n.tr("autoEmbeddedPlayerUnavailable"));
            return;
        }
        Objects.requireNonNull(getPlayer(), EMBEDDED_PLAYER).play(response);
    }

    static boolean isEmbeddedPlayerPath(String playerPath) {
        if (isBlank(playerPath)) {
            return false;
        }
        String normalized = playerPath.trim().toLowerCase();
        if (EMBEDDED_PLAYER_PATH.equalsIgnoreCase(normalized)) {
            return true;
        }
        return normalized.contains("embedded");
    }

    private static boolean isBrowserPlayerPath(String playerPath) {
        return WEB_BROWSER_PLAYER_PATH.equalsIgnoreCase(normalizePlayerPath(playerPath));
    }

    private static String normalizePlayerPath(String playerPath) {
        return playerPath == null ? "" : playerPath.trim();
    }

    private static String buildBrowserDirectPlaybackUrl(String url, Account account, Channel channel) {
        JSONObject payload = new JSONObject();
        String mode = determineMode(account);
        payload.put("mode", mode);
        payload.put("directUrl", url == null ? "" : url);
        payload.put("accountId", account == null ? "" : safe(account.getDbId()));
        payload.put("categoryId", channel == null ? "" : safe(channel.getCategoryId()));

        JSONObject channelJson = buildChannelJson(channel);
        payload.put("channel", channelJson);

        String bingeWatchToken = extractBingeWatchToken(url);
        if (!isBlank(bingeWatchToken)) {
            payload.put("bingeWatchToken", bingeWatchToken);
        }

        String encoded = Base64.getUrlEncoder()
                .withoutPadding()
                .encodeToString(payload.toString().getBytes(StandardCharsets.UTF_8));
        return ServerUrlUtil.getLoopbackServerUrl()
                + "/index.html?launch="
                + URLEncoder.encode(encoded, StandardCharsets.UTF_8)
                + "&playerOnly=1"
                + "&v=" + PlayerService.WEB_PLAYER_VERSION;
    }

    private static String extractBingeWatchToken(String url) {
        if (isBlank(url) || !url.contains("/bingewatch.m3u8")) {
            return "";
        }
        try {
            String token = HttpUtilLike.getQueryParam(url, "token");
            return token == null ? "" : token.trim();
        } catch (Exception _) {
            return "";
        }
    }

    private static String safe(String value) {
        if (value == null) {
            return "";
        }
        String normalized = value.trim();
        if ("null".equalsIgnoreCase(normalized) || "undefined".equalsIgnoreCase(normalized)) {
            return "";
        }
        return normalized;
    }

    private static String determineMode(Account account) {
        if (account == null || account.getAction() == null) {
            return DEFAULT_MODE;
        }
        String mode = safe(account.getAction().name()).toLowerCase();
        if ("itv".equals(mode) || "vod".equals(mode) || DEFAULT_MODE.equals(mode)) {
            return mode;
        }
        return DEFAULT_MODE;
    }

    private static JSONObject buildChannelJson(Channel channel) {
        JSONObject channelJson = new JSONObject();
        if (channel != null) {
            channelJson.put("dbId", safe(channel.getDbId()));
            channelJson.put("channelId", safe(channel.getChannelId()));
            channelJson.put("name", safe(channel.getName()));
            channelJson.put("logo", safe(channel.getLogo()));
            channelJson.put("cmd", safe(channel.getCmd()));
            channelJson.put("cmd_1", safe(channel.getCmd_1()));
            channelJson.put("cmd_2", safe(channel.getCmd_2()));
            channelJson.put("cmd_3", safe(channel.getCmd_3()));
            channelJson.put("drmType", safe(channel.getDrmType()));
            channelJson.put("drmLicenseUrl", safe(channel.getDrmLicenseUrl()));
            channelJson.put("clearKeysJson", safe(channel.getClearKeysJson()));
            channelJson.put("inputstreamaddon", safe(channel.getInputstreamaddon()));
            channelJson.put("manifestType", safe(channel.getManifestType()));
            channelJson.put("extraJson", safe(channel.getExtraJson()));
            channelJson.put("season", safe(channel.getSeason()));
            channelJson.put("episodeNum", safe(channel.getEpisodeNum()));
        }
        return channelJson;
    }

    private static final class HttpUtilLike {
        private static String getQueryParam(String url, String key) {
            if (isBlank(url) || isBlank(key)) {
                return "";
            }
            try {
                URI uri = URI.create(url.trim());
                String query = uri.getRawQuery();
                if (query == null || query.isBlank()) {
                    return "";
                }
                for (String part : query.split("&")) {
                    int idx = part.indexOf('=');
                    if (idx <= 0) {
                        continue;
                    }
                    String name = java.net.URLDecoder.decode(part.substring(0, idx), StandardCharsets.UTF_8);
                    if (key.equals(name)) {
                        return java.net.URLDecoder.decode(part.substring(idx + 1), StandardCharsets.UTF_8);
                    }
                }
            } catch (Exception _) {
                // Return empty if URL is malformed or decoding fails.
            }
            return "";
        }
    }

    public static final class PlaybackRequest {
        private final AccountMediaContext mediaContext;
        private final Channel channel;
        private final String playerPath;
        private String categoryId = "";
        private String channelId = "";
        private String seriesId = "";
        private String seriesCategoryId = "";
        private PlayerChannelNavigation.Queue navigationQueue;
        private boolean allowDrmBrowserFallback = true;
        private String errorPrefix = "Playback failed: ";

        public PlaybackRequest(Account account, Channel channel, String playerPath) {
            this(AccountMediaContext.from(account), channel, playerPath);
        }

        public PlaybackRequest(AccountMediaContext mediaContext, Channel channel, String playerPath) {
            this.mediaContext = mediaContext;
            this.channel = channel;
            this.playerPath = playerPath;
        }

        Account accountForPlayback() {
            return mediaContext == null ? null : mediaContext.toAccount();
        }

        public PlaybackRequest categoryId(String categoryId) {
            this.categoryId = categoryId == null ? "" : categoryId;
            return this;
        }

        public PlaybackRequest channelId(String channelId) {
            this.channelId = channelId == null ? "" : channelId;
            return this;
        }

        public PlaybackRequest series(String seriesId, String seriesCategoryId) {
            this.seriesId = seriesId == null ? "" : seriesId;
            this.seriesCategoryId = seriesCategoryId == null ? "" : seriesCategoryId;
            return this;
        }

        public PlaybackRequest navigationQueue(PlayerChannelNavigation.Queue navigationQueue) {
            this.navigationQueue = navigationQueue;
            return this;
        }

        public PlaybackRequest allowDrmBrowserFallback(boolean allowDrmBrowserFallback) {
            this.allowDrmBrowserFallback = allowDrmBrowserFallback;
            return this;
        }

        public PlaybackRequest errorPrefix(String errorPrefix) {
            this.errorPrefix = isBlank(errorPrefix) ? "Playback failed: " : errorPrefix;
            return this;
        }
    }

    public record PlayerOption(String label, String playerPath) {
    }

    private record PlaybackModeContext(
            boolean useEmbeddedPlayerConfig,
            boolean browserIsDefaultConfig,
            boolean playerPathIsEmbedded,
            boolean playerPathIsBrowser,
            String mode
    ) {
    }
}
