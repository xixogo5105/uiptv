package com.uiptv.server.api.json;

import static org.mockito.Mockito.any;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.eq;
import static org.mockito.Mockito.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.nullable;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import com.sun.net.httpserver.Headers;
import com.sun.net.httpserver.HttpContext;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpPrincipal;
import com.uiptv.db.ChannelDb;
import com.uiptv.db.VodChannelDb;
import com.uiptv.model.Account;
import com.uiptv.model.Channel;
import com.uiptv.model.PlayerResponse;
import com.uiptv.service.AccountService;
import com.uiptv.service.ConfigurationService;
import com.uiptv.service.PlayerService;
import com.uiptv.testsupport.DbBackedTest;
import com.uiptv.util.AccountType;
import com.uiptv.util.AppLog;
import com.uiptv.util.ServerUrlUtil;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.MockedStatic;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.Method;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class HttpPlayerJsonServerTest extends DbBackedTest {

    @BeforeEach
    void disableGlobalProxyUnlessTheTestEnablesIt() {
        ConfigurationService configurationService = ConfigurationService.getInstance();
        com.uiptv.model.Configuration configuration = configurationService.read();
        configuration.setWebPlaybackProxyEnabled(false);
        configurationService.save(configuration);
    }

    @Test
    void webPlayerResponseIncludesBackendMediaClassification() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();
        Class<?> resolvedType = Class.forName("com.uiptv.server.api.json.HttpPlayerJsonServer$ResolvedWebPlayback");
        var constructor = resolvedType.getDeclaredConstructors()[0];
        constructor.setAccessible(true);
        Object resolved = constructor.newInstance(new PlayerResponse("http://provider/play/movie.php?id=1"), "", "", List.of());
        PlaybackMediaInspector.MediaInfo mediaInfo = new PlaybackMediaInspector.MediaInfo("mpegts", "mpegts", "h264", "aac", 0L);

        String json = invoke(handler, "buildJsonResponse",
                new Class[]{resolvedType, PlaybackMediaInspector.MediaInfo.class}, resolved, mediaInfo);

        assertTrue(json.contains("\"mediaInfo\""));
        assertTrue(json.contains("\"strategy\":\"mpegts\""));
        assertTrue(json.contains("\"videoCodec\":\"h264\""));
        assertTrue(json.contains("\"audioCodec\":\"aac\""));
    }

    @Test
    void mediaInspectionRunsForUnresolvedLiveEntriesAndPreservesKnownFormatRoutes() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();
        PlayerResponse response = new PlayerResponse("http://provider/play/movie.php?id=1");
        assertTrue((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, response, "vod", ""));
        assertTrue((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, response, "series", ""));

        PlayerResponse unresolvedLive = new PlayerResponse("http://provider/live/channel-token");
        assertTrue((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, unresolvedLive, "itv", ""));

        PlayerResponse knownHlsLive = new PlayerResponse("http://provider/live/channel.m3u8");
        assertFalse((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, knownHlsLive, "itv", ""));
        PlayerResponse knownDashLive = new PlayerResponse("http://provider/live/channel.mpd");
        assertFalse((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, knownDashLive, "itv", ""));

        PlayerResponse explicitManifestLive = new PlayerResponse("http://provider/live/channel-token");
        explicitManifestLive.setManifestType("m3u8");
        assertFalse((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, explicitManifestLive, "itv", ""));
        assertFalse((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, response, "other", ""));
        assertFalse((Boolean) invoke(handler, "shouldInspectMedia",
                new Class[]{PlayerResponse.class, String.class, String.class}, response, "vod", "http://user-supplied/stream"));
    }

    @Test
    void handle_directPlayback_mergesRequestFields_andReturnsJson() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();

        Account account = new Account("web", "user", "pass", "http://demo", null, null, null, null, null, null,
                AccountType.M3U8_URL, null, "http://demo/list.m3u8", false);
        account.setDbId("acc-1");

        Channel dbChannel = new Channel();
        dbChannel.setChannelId("ch-1");

        PlayerResponse response = new PlayerResponse("http://stream.test/live.m3u8");
        response.setDrmType("widevine");
        response.setDrmLicenseUrl("http://license");
        response.setClearKeysJson("{\"kid\":\"key\"}");
        response.setInputstreamaddon("inputstream.adaptive");
        response.setManifestType("hls");

        AccountService accountService = mock(AccountService.class);
        ChannelDb channelDb = mock(ChannelDb.class);
        PlayerService playerService = mock(PlayerService.class);

        try (MockedStatic<AccountService> accountServiceStatic = mockStatic(AccountService.class);
             MockedStatic<ChannelDb> channelDbStatic = mockStatic(ChannelDb.class);
             MockedStatic<PlayerService> playerServiceStatic = mockStatic(PlayerService.class)) {
            accountServiceStatic.when(AccountService::getInstance).thenReturn(accountService);
            channelDbStatic.when(ChannelDb::get).thenReturn(channelDb);
            playerServiceStatic.when(PlayerService::getInstance).thenReturn(playerService);

            when(accountService.getById("acc-1")).thenReturn(account);
            when(channelDb.getChannelById("ch-1", "cat-1")).thenReturn(dbChannel);
            when(playerService.get(eq(account), any(Channel.class), eq("series-7"), isNull(), eq("")))
                    .thenReturn(response);

            StubHttpExchange exchange = new StubHttpExchange(
                    "/player?accountId=acc-1&categoryId=cat-1&channelId=ch-1&seriesId=series-7&mode=itv&name=Web%20Channel"
                            + "&logo=http://img/logo.png&cmd=http://cmd/stream&drmType=widevine"
                            + "&drmLicenseUrl=http://license&inputstreamaddon=inputstream.adaptive&manifestType=hls",
                    "GET"
            );
            handler.handle(exchange);

            ArgumentCaptor<Channel> channelCaptor = ArgumentCaptor.forClass(Channel.class);
            verify(playerService).get(eq(account), channelCaptor.capture(), eq("series-7"), isNull(), eq(""));

            Channel merged = channelCaptor.getValue();
            assertEquals("Web Channel", merged.getName());
            assertEquals("http://img/logo.png", merged.getLogo());
            assertEquals("http://cmd/stream", merged.getCmd());
            assertEquals("widevine", merged.getDrmType());
            assertEquals("http://license", merged.getDrmLicenseUrl());
            assertEquals("inputstream.adaptive", merged.getInputstreamaddon());
            assertEquals("hls", merged.getManifestType());

            assertEquals(200, exchange.getResponseCode());
            assertTrue(exchange.getResponseBodyText().contains("\"url\":\"http://stream.test/live.m3u8\""));
            assertTrue(exchange.getResponseBodyText().contains("\"drm\""));
            assertTrue(exchange.getResponseBodyText().contains("\"type\":\"widevine\""));
        }
    }

    @Test
    void webPlaybackProcessing_proxiesWhenGlobalOrAccountSwitchIsEnabled() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();
        ConfigurationService configurationService = ConfigurationService.getInstance();
        com.uiptv.model.Configuration configuration = configurationService.read();
        configuration.setWebPlaybackProxyEnabled(true);
        configurationService.save(configuration);

        Account account = new Account();
        PlayerResponse globalEnabled = new PlayerResponse("https://host/live/play/tokenized/9412");
        globalEnabled.setAccount(account);

        try (MockedStatic<ServerUrlUtil> serverUrlStatic = mockStatic(ServerUrlUtil.class)) {
            serverUrlStatic.when(ServerUrlUtil::getLocalServerUrl).thenReturn("http://127.0.0.1:9090");

            invoke(handler, "applyWebPlaybackProcessing", new Class[]{PlayerResponse.class, String.class}, globalEnabled, "itv");
            assertTrue(globalEnabled.getUrl().startsWith("http://127.0.0.1:9090/proxy-stream?src="));

            configuration = configurationService.read();
            configuration.setWebPlaybackProxyEnabled(false);
            configurationService.save(configuration);
            account.setWebPlaybackProxy(true);
            PlayerResponse accountEnabled = new PlayerResponse("https://host/play/movie.php?id=1");
            accountEnabled.setAccount(account);
            invoke(handler, "applyWebPlaybackProcessing", new Class[]{PlayerResponse.class, String.class}, accountEnabled, "series");
            assertTrue(accountEnabled.getUrl().startsWith("http://127.0.0.1:9090/proxy-stream?src="));

            account.setWebPlaybackProxy(false);
            PlayerResponse disabled = new PlayerResponse("https://host/live/play/tokenized/9412");
            disabled.setAccount(account);
            invoke(handler, "applyWebPlaybackProcessing", new Class[]{PlayerResponse.class, String.class}, disabled, "itv");
            assertEquals("https://host/live/play/tokenized/9412", disabled.getUrl());

            PlayerResponse alreadyProxied = new PlayerResponse(
                    "http://127.0.0.1:9090/proxy-stream?src=https%3A%2F%2Fhost%2Flive%2Findex.m3u8");
            alreadyProxied.setAccount(account);
            invoke(handler, "applyWebPlaybackProcessing", new Class[]{PlayerResponse.class, String.class}, alreadyProxied, "itv");
            assertEquals("https://host/live/index.m3u8", alreadyProxied.getUrl());
        }

        assertEquals("", invoke(handler, "sanitizeParam", new Class[]{String.class}, (String) null));
        assertEquals("", invoke(handler, "sanitizeParam", new Class[]{String.class}, " undefined "));
        assertEquals("value", invoke(handler, "sanitizeParam", new Class[]{String.class}, " value "));
    }

    @Test
    void strategyHintOnlyMarksUrlsThatAreAlreadyProxied() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();
        Account account = new Account();
        account.setWebPlaybackProxy(true);
        PlayerResponse response = new PlayerResponse("http://host/live/play/12345");
        response.setAccount(account);

        assertEquals("http://host/live/play/12345", response.getUrl());
        assertEquals("NATIVE", invoke(handler, "determineStrategyHint",
                new Class[]{PlayerResponse.class}, response));
    }

    @Test
    void handle_clientDisconnectWhileWritingResponse_isIgnored() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();
        List<String> logs = new ArrayList<>();
        Consumer<String> listener = logs::add;

        AppLog.registerListener(listener);
        try (BrokenPipeHttpExchange exchange = new BrokenPipeHttpExchange(
                "/player?mode=itv&url=http://stream.test/live.m3u8",
                "GET"
        )) {
            handler.handle(exchange);

            assertEquals(200, exchange.getResponseCode());
            assertTrue(logs.stream().noneMatch(log -> log.contains("HttpPlayerJsonServer failed")));
        } finally {
            AppLog.unregisterListener(listener);
        }
    }

    @Test
    void handle_directVodPlayback_usesVodChannelLookup_whenRequestCategoryDiffers() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();

        Account account = new Account("stalker", "user", "pass", "http://demo", null, null, null, null, null, null,
                AccountType.STALKER_PORTAL, null, null, false);
        account.setDbId("acc-1525");

        Channel vodChannel = new Channel();
        vodChannel.setChannelId("9412");
        vodChannel.setName("Shehzada - 2023");
        vodChannel.setCmd("ffmpeg http://provider/live/play/token/9412");

        PlayerResponse response = new PlayerResponse("http://provider/live/play/token/9412");

        AccountService accountService = mock(AccountService.class);
        ChannelDb channelDb = mock(ChannelDb.class);
        VodChannelDb vodChannelDb = mock(VodChannelDb.class);
        PlayerService playerService = mock(PlayerService.class);

        try (MockedStatic<AccountService> accountServiceStatic = mockStatic(AccountService.class);
             MockedStatic<ChannelDb> channelDbStatic = mockStatic(ChannelDb.class);
             MockedStatic<VodChannelDb> vodChannelDbStatic = mockStatic(VodChannelDb.class);
             MockedStatic<PlayerService> playerServiceStatic = mockStatic(PlayerService.class)) {
            accountServiceStatic.when(AccountService::getInstance).thenReturn(accountService);
            channelDbStatic.when(ChannelDb::get).thenReturn(channelDb);
            vodChannelDbStatic.when(VodChannelDb::get).thenReturn(vodChannelDb);
            playerServiceStatic.when(PlayerService::getInstance).thenReturn(playerService);

            when(accountService.getById("acc-1525")).thenReturn(account);
            when(channelDb.getChannelById("9412", "359")).thenReturn(null);
            when(vodChannelDb.getChannelByChannelId("9412", "359", "acc-1525")).thenReturn(null);
            when(vodChannelDb.getChannelByChannelIdAndAccount("9412", "acc-1525")).thenReturn(vodChannel);
            doReturn(response)
                    .when(playerService)
                    .get(nullable(Account.class), nullable(Channel.class), nullable(String.class), nullable(String.class), nullable(String.class));

            StubHttpExchange exchange = new StubHttpExchange(
                    "/player?accountId=acc-1525&categoryId=359&channelId=9412&mode=vod&name=Shehzada%20-%202023&cmd=eyJ0eXBlIjoibW92aWUiLCJzdHJlYW1faWQiOiI5NDEyIn0",
                    "GET"
            );
            handler.handle(exchange);

            ArgumentCaptor<Account> accountCaptor = ArgumentCaptor.forClass(Account.class);
            ArgumentCaptor<Channel> channelCaptor = ArgumentCaptor.forClass(Channel.class);
            verify(playerService).get(
                    accountCaptor.capture(),
                    channelCaptor.capture(),
                    nullable(String.class),
                    nullable(String.class),
                    nullable(String.class)
            );
            assertEquals(Account.AccountAction.itv, account.getAction());
            assertEquals(Account.AccountAction.vod, accountCaptor.getValue().getAction());
            assertEquals("acc-1525", accountCaptor.getValue().getDbId());
            assertEquals("ffmpeg http://provider/live/play/token/9412", channelCaptor.getValue().getCmd());
            assertEquals(200, exchange.getResponseCode());
            assertTrue(exchange.getResponseBodyText().contains("\"url\":\"http://provider/live/play/token/9412\""));
        }
    }

    @Test
    void privateHelpers_coverStrategyDrmClientDisconnectAndUrlPredicates() throws Exception {
        HttpPlayerJsonServer handler = new HttpPlayerJsonServer();

        assertEquals("series", invoke(handler, "resolveRequestedMode",
                new Class[]{HttpExchange.class, String.class}, new StubHttpExchange("/player/series", "GET"), ""));
        assertEquals("vod", invoke(handler, "resolveRequestedMode",
                new Class[]{HttpExchange.class, String.class}, new StubHttpExchange("/player/vod", "GET"), ""));
        assertEquals("itv", invoke(handler, "resolveRequestedMode",
                new Class[]{HttpExchange.class, String.class}, new StubHttpExchange("/player/live", "GET"), ""));
        assertEquals("custom", invoke(handler, "resolveRequestedMode",
                new Class[]{HttpExchange.class, String.class}, new StubHttpExchange("/player/live", "GET"), "custom"));

        PlayerResponse drm = new PlayerResponse("http://stream.test/movie.mpd");
        drm.setDrmType("widevine");
        drm.setClearKeysJson("{\"kid\":\"key\"}");
        drm.setManifestType("dash");
        assertEquals("SHAKA", invoke(handler, "determineStrategyHint", new Class[]{PlayerResponse.class}, drm));
        assertTrue((Boolean) invoke(handler, "hasDrmMetadata", new Class[]{PlayerResponse.class}, drm));

        PlayerResponse proxied = new PlayerResponse("http://127.0.0.1:9090/proxy-stream?src=x");
        assertEquals("NATIVE_PROXY", invoke(handler, "determineStrategyHint", new Class[]{PlayerResponse.class}, proxied));
        assertEquals("NATIVE", invoke(handler, "determineStrategyHint", new Class[]{PlayerResponse.class}, new PlayerResponse("http://stream.test/movie.mp4")));

        Account stalker = new Account();
        stalker.setType(com.uiptv.util.AccountType.STALKER_PORTAL);
        PlayerResponse stalkerVod = new PlayerResponse("http://portal.test/play/movie.php?type=movie&id=1");
        stalkerVod.setAccount(stalker);
        assertEquals("NATIVE", invoke(handler, "determineStrategyHint", new Class[]{PlayerResponse.class}, stalkerVod));
        stalker.setWebPlaybackProxy(true);
        assertEquals("NATIVE", invoke(handler, "determineStrategyHint", new Class[]{PlayerResponse.class}, stalkerVod),
                "The proxy hint is based on the API's already-proxied URL");

        assertNotNull(invoke(handler, "parseClearKeysJson", new Class[]{String.class}, "{\"kid\":\"key\"}"));
        assertNull(invoke(handler, "parseClearKeysJson", new Class[]{String.class}, "{bad"));
        assertTrue((Boolean) invoke(handler, "isClientDisconnect", new Class[]{Throwable.class}, new IOException("connection reset by peer")));
        assertFalse((Boolean) invoke(handler, "isClientDisconnect", new Class[]{Throwable.class}, new IllegalStateException("other")));

    }

    @SuppressWarnings("unchecked")
    private <T> T invoke(Object target, String methodName, Class<?>[] parameterTypes, Object... args) throws Exception {
        Method method = target.getClass().getDeclaredMethod(methodName, parameterTypes);
        method.setAccessible(true);
        return (T) method.invoke(target, args);
    }

    private static class StubHttpExchange extends HttpExchange implements AutoCloseable {
        private final URI requestUri;
        private final String method;
        private final Headers requestHeaders = new Headers();
        private final Headers responseHeaders = new Headers();
        private final ByteArrayOutputStream responseBody = new ByteArrayOutputStream();
        private int responseCode = -1;

        StubHttpExchange(String uri, String method) {
            this.requestUri = URI.create(uri);
            this.method = method;
        }

        String getResponseBodyText() {
            return responseBody.toString(StandardCharsets.UTF_8);
        }

        @Override
        public Headers getRequestHeaders() {
            return requestHeaders;
        }

        @Override
        public Headers getResponseHeaders() {
            return responseHeaders;
        }

        @Override
        public URI getRequestURI() {
            return requestUri;
        }

        @Override
        public String getRequestMethod() {
            return method;
        }

        @Override
        public HttpContext getHttpContext() {
            return null;
        }

        @Override
        public void close() {
            // No-op for the in-memory exchange test double.
        }

        @Override
        public InputStream getRequestBody() {
            return new ByteArrayInputStream(new byte[0]);
        }

        @Override
        public OutputStream getResponseBody() {
            return responseBody;
        }

        @Override
        public void sendResponseHeaders(int rCode, long responseLength) {
            this.responseCode = rCode;
        }

        @Override
        public InetSocketAddress getRemoteAddress() {
            return null;
        }

        @Override
        public int getResponseCode() {
            return responseCode;
        }

        @Override
        public InetSocketAddress getLocalAddress() {
            return null;
        }

        @Override
        public String getProtocol() {
            return "HTTP/1.1";
        }

        @Override
        public Object getAttribute(String name) {
            return null;
        }

        @Override
        public void setAttribute(String name, Object value) {
            // No-op for the in-memory exchange test double.
        }

        @Override
        public void setStreams(InputStream i, OutputStream o) {
            // No-op for the in-memory exchange test double.
        }

        @Override
        public HttpPrincipal getPrincipal() {
            return null;
        }
    }

    private static final class BrokenPipeHttpExchange extends StubHttpExchange {
        private BrokenPipeHttpExchange(String uri, String method) {
            super(uri, method);
        }

        @Override
        public OutputStream getResponseBody() {
            return new OutputStream() {
                @Override
                public void write(int b) throws IOException {
                    throw new IOException("Broken pipe");
                }

                @Override
                public void write(byte[] b, int off, int len) throws IOException {
                    throw new IOException("Broken pipe");
                }
            };
        }
    }
}
