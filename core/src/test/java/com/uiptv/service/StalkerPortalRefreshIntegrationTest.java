package com.uiptv.service;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import com.uiptv.db.AccountDb;
import com.uiptv.db.CategoryDb;
import com.uiptv.db.ChannelDb;
import com.uiptv.db.DatabaseAccessException;
import com.uiptv.db.SQLConnection;
import com.uiptv.db.SeriesCategoryDb;
import com.uiptv.db.VodCategoryDb;
import com.uiptv.db.VodChannelDb;
import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.Channel;
import com.uiptv.util.I18n;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.concurrent.atomic.AtomicBoolean;

import static com.uiptv.model.Account.AccountAction.itv;
import static com.uiptv.model.Account.AccountAction.series;
import static com.uiptv.model.Account.AccountAction.vod;
import static org.junit.jupiter.api.Assertions.*;

class StalkerPortalRefreshIntegrationTest extends DbBackedTest {
    private static final String TOKEN = "{\"js\":{\"token\":\"fixture-token\"}}";
    private static final String PROFILE = "{\"js\":{\"status\":0}}";
    private static final String GENRES = "{\"js\":[{\"id\":\"10\",\"title\":\"News\",\"alias\":\"news\"}]}";

    @Test
    void savedWorkingEndpointKeepsItsHandshakeSequence() throws Exception {
        try (Portal portal = new Portal(request -> {
            if (!request.path().equals("/portal.php")) return Response.missing();
            return switch (request.action()) {
                case "handshake" -> Response.ok(TOKEN);
                case "get_profile" -> Response.ok(PROFILE);
                case "get_main_info" -> Response.ok("{\"js\":{}}");
                default -> Response.missing();
            };
        })) {
            Account account = account(portal, "/c", "/portal.php");
            HandshakeService.getInstance().connect(account);
            assertTrue(account.isConnected());
            assertEquals(List.of("handshake", "get_profile", "get_main_info"), portal.actions());
        }
    }

    @Test
    void discoversSiblingPortalPhpForNestedLandingPageAndWorksWithoutBearer() throws Exception {
        try (Portal portal = new Portal(request -> {
            if (!request.path().equals("/tenant/portal.php")) return Response.missing();
            return switch (request.action()) {
                case "get_genres" -> Response.ok("{\"js\":{\"data\":[{\"id\":10,\"title\":\"News\"}]}}");
                case "get_all_channels" -> Response.ok(page(1, 1, 100, "fresh"));
                case "get_categories" -> Response.ok(GENRES);
                default -> Response.missing();
            };
        })) {
            Account account = account(portal, "/tenant/c/", "/old.php");
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertTrue(account.isTokenlessStalkerSession());
            assertNull(account.getToken());
            assertTrue(AccountService.getInstance().getById(account.getDbId()).isTokenlessStalkerSession());
            assertEquals(portal.url("/tenant/portal.php"), AccountDb.get().getAccountById(account.getDbId()).getServerPortalUrl());
            assertEquals(List.of("fresh"), liveIds(account));
            assertTrue(portal.requests.stream().filter(r -> r.path().equals("/tenant/portal.php"))
                    .allMatch(r -> r.authorization() == null));
        }
    }

    @Test
    void exactPastedPhpEndpointIsFirstCompatibilityCandidateAndIsPersistedAfterVerification() throws Exception {
        try (Portal portal = new Portal(request -> request.path().equals("/tenant/custom.php")
                && request.action().equals("get_genres") ? Response.ok(GENRES) : Response.missing())) {
            Account account = account(portal, "/tenant/custom.php/", "/stale.php");
            HandshakeService.getInstance().connect(account);
            assertEquals(List.of("/stale.php", "/tenant/custom.php"), portal.requests.stream().map(Request::path).toList());
            assertEquals(portal.url("/tenant/custom.php"), account.getServerPortalUrl());
        }
    }

    @Test
    void unverifiedCandidatesCannotReplaceSavedEndpointOrCache() throws Exception {
        try (Portal portal = new Portal(request -> switch (request.action()) {
            case "handshake" -> request.path().equals("/stale.php") ? Response.ok("<html>gone</html>") : Response.ok(TOKEN);
            case "get_profile" -> Response.ok(PROFILE);
            case "get_genres" -> Response.ok("{\"js\":{\"error\":\"Unknown action\"}}");
            default -> Response.missing();
        })) {
            Account account = account(portal, "/c", "/stale.php");
            seedLive(account);
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertFalse(account.isConnected());
            assertEquals(portal.url("/stale.php"), AccountDb.get().getAccountById(account.getDbId()).getServerPortalUrl());
            assertEquals(List.of("old"), liveIds(account));
        }
    }

    @Test
    void verifiedLoginAddsOnlyOneAuthenticationExchange() throws Exception {
        AtomicBoolean authenticated = new AtomicBoolean();
        try (Portal portal = new Portal(request -> switch (request.action()) {
            case "handshake" -> Response.ok(TOKEN);
            case "get_profile" -> Response.ok(authenticated.get() ? PROFILE : "{\"js\":{\"status\":\"2\"}}");
            case "do_auth" -> {
                boolean accepted = "fixture-user".equals(request.params().get("login"))
                        && "fixture-pass".equals(request.params().get("password"))
                        && "Bearer fixture-token".equals(request.authorization());
                authenticated.set(accepted);
                yield Response.ok("{\"js\":" + accepted + "}");
            }
            case "get_genres" -> Response.ok(authenticated.get() ? GENRES : "Authorization failed.");
            case "get_main_info" -> Response.ok("{\"js\":{}}");
            default -> Response.missing();
        })) {
            Account account = account(portal, "/c", "/portal.php");
            account.setUsername("fixture-user");
            account.setPassword("fixture-pass");
            HandshakeService.getInstance().connect(account);
            assertTrue(account.isConnected());
            assertEquals(List.of("handshake", "get_profile", "do_auth", "get_profile", "get_genres", "get_main_info"),
                    portal.actions());
        }
    }

    @Test
    void sameHostRedirectCanRepairEndpointToCanonicalLoader() throws Exception {
        try (Portal portal = new Portal(request -> switch (request.path()) {
            case "/tenant/portal.php" -> new Response(307, "", "/tenant/server/load.php");
            case "/tenant/server/load.php" -> switch (request.action()) {
                case "handshake" -> Response.ok(TOKEN);
                case "get_profile" -> Response.ok(PROFILE);
                case "get_genres" -> request.authorization() == null ? new Response(401, "Authorization failed.")
                        : Response.ok(GENRES);
                case "get_main_info" -> Response.ok("{\"js\":{}}");
                default -> Response.missing();
            };
            default -> Response.missing();
        })) {
            Account account = account(portal, "/tenant/c/index.html", "/stale.php");
            HandshakeService.getInstance().connect(account);
            assertTrue(account.isConnected());
            assertEquals(portal.url("/tenant/server/load.php"), AccountDb.get().getAccountById(account.getDbId()).getServerPortalUrl());
        }
    }

    @Test
    void simultaneousCallersShareOneHandshakeAndProfile() throws Exception {
        CountDownLatch handshakeStarted = new CountDownLatch(1);
        CountDownLatch releaseHandshake = new CountDownLatch(1);
        try (Portal portal = new Portal(request -> {
            if (request.action().equals("handshake")) {
                handshakeStarted.countDown();
                try {
                    if (!releaseHandshake.await(5, TimeUnit.SECONDS)) return Response.missing();
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    return Response.missing();
                }
            }
            return catalogue(request, false, true);
        }); var executor = Executors.newFixedThreadPool(2)) {
            Account first = account(portal, "/c", "/portal.php");
            Account second = AccountDb.get().getAccountById(first.getDbId());
            var firstCall = executor.submit(() -> HandshakeService.getInstance().connect(first));
            AtomicReference<Thread> waitingThread = new AtomicReference<>();
            try {
                assertTrue(handshakeStarted.await(5, TimeUnit.SECONDS));
                var secondCall = executor.submit(() -> {
                    waitingThread.set(Thread.currentThread());
                    HandshakeService.getInstance().connect(second);
                });
                long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
                while ((waitingThread.get() == null || waitingThread.get().getState() != Thread.State.TIMED_WAITING)
                        && System.nanoTime() < deadline) {
                    Thread.sleep(5);
                }
                assertNotNull(waitingThread.get());
                assertEquals(Thread.State.TIMED_WAITING, waitingThread.get().getState());
                releaseHandshake.countDown();
                firstCall.get(5, TimeUnit.SECONDS);
                secondCall.get(5, TimeUnit.SECONDS);
            } finally {
                releaseHandshake.countDown();
            }
            assertEquals(first.getToken(), second.getToken());
            assertNotNull(second.getToken());
            assertEquals(List.of("handshake", "get_profile", "get_main_info"), portal.actions());
        }
    }

    @Test
    void refreshRepairsEndpointOnceWhenCatalogueRejectsAnOtherwiseValidSession() throws Exception {
        AtomicInteger firstEndpointHandshakes = new AtomicInteger();
        try (Portal portal = new Portal(request -> {
            if (request.path().equals("/old.php")) {
                if (request.action().equals("handshake")) firstEndpointHandshakes.incrementAndGet();
                if (request.action().equals("get_genres")) return new Response(401, "Authorization failed.");
                return catalogue(request, false, true);
            }
            return request.path().equals("/portal.php") ? catalogue(request, false, true) : Response.missing();
        })) {
            Account account = account(portal, "/c", "/old.php");
            seedLive(account);
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertEquals(2, firstEndpointHandshakes.get());
            assertEquals(portal.url("/portal.php"), account.getServerPortalUrl());
            assertEquals(List.of("fresh-1", "fresh-2", "fresh-3"), liveIds(account));
        }
    }

    @Test
    void plainTextRejectionInBulkStreamRefreshesSessionOnlyOnce() throws Exception {
        AtomicInteger handshakes = new AtomicInteger();
        try (Portal portal = new Portal(request -> {
            if (request.action().equals("handshake")) handshakes.incrementAndGet();
            if (request.action().equals("get_all_channels") && handshakes.get() == 1) {
                return Response.ok("Authorization failed.");
            }
            return catalogue(request, false, true);
        })) {
            Account account = account(portal, "/c", "/portal.php");
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertEquals(2, handshakes.get());
            assertEquals(List.of("fresh-1", "fresh-2", "fresh-3"), liveIds(account));
        }
    }

    @Test
    void explicitLoginRequirementWithoutCredentialsStopsProbing() throws Exception {
        try (Portal portal = new Portal(request -> request.action().equals("handshake") ? Response.ok(TOKEN)
                : new Response(403, "{\"js\":{\"status\":2}}"))) {
            Account account = account(portal, "/c", "/portal.php");
            HandshakeService.getInstance().connect(account);
            assertFalse(account.isConnected());
            assertEquals(List.of("handshake", "get_profile"), portal.actions());
            assertEquals(I18n.tr("reloadStalkerLoginRequired"), account.getStalkerConnectionFailure());
        }
    }

    @Test
    void terminalPortalRefusalStopsProbingAndKeepsCache() throws Exception {
        try (Portal portal = new Portal(request -> request.action().equals("handshake") ? Response.ok(TOKEN)
                : new Response(403, "{\"js\":{\"status\":1,\"msg\":\"Device conflict\"}}"))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            List<String> logs = new ArrayList<>();
            new CacheServiceImpl().reloadCache(account, logs::add);
            assertEquals(List.of("handshake", "get_profile"), portal.actions());
            assertTrue(logs.contains(I18n.tr("reloadStalkerDeviceConflict")));
            assertEquals(List.of("old"), liveIds(account));
        }
    }

    @Test
    void completeBulkPaginationPublishesEveryChannelWithOneHandshake() throws Exception {
        try (Portal portal = new Portal(request -> catalogue(request, false, true))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertEquals(List.of("fresh-1", "fresh-2", "fresh-3"), liveIds(account));
            assertEquals(1, portal.actions().stream().filter("handshake"::equals).count());
            assertEquals(3, portal.actions().stream().filter("get_all_channels"::equals).count());
            assertEquals(2, portal.actions().stream().filter("get_categories"::equals).count());
        }
    }

    @Test
    void incompleteBulkAndFailedCategoryFallbackKeepOldChannels() throws Exception {
        try (Portal portal = new Portal(request -> catalogue(request, true, false))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            assertThrows(IllegalStateException.class, () -> new CacheServiceImpl().reloadCache(account, _ -> {}));
            assertEquals(List.of("old"), liveIds(account));
            assertTrue(portal.actions().contains("get_ordered_list"));
        }
    }

    @Test
    void databaseFailureRestoresOldLiveRowsAndKeepsMediaCaches() throws Exception {
        try (Portal portal = new Portal(request -> catalogue(request, false, false))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            seedMedia(account);
            try (var connection = SQLConnection.connect(); var statement = connection.createStatement()) {
                statement.execute("""
                        CREATE TRIGGER fail_fixture_insert BEFORE INSERT ON Channel
                        WHEN NEW.channelId = 'fresh-2'
                        BEGIN SELECT RAISE(ABORT, 'fixture write failure'); END
                        """);
            }
            assertThrows(DatabaseAccessException.class, () -> new CacheServiceImpl().reloadCache(account, _ -> {}));
            assertEquals(List.of("old"), liveIds(account));
            assertMediaPreserved(account);
        }
    }

    @Test
    void successfulLiveRefreshPreservesMediaItemsAndUnavailableSeriesCategories() throws Exception {
        try (Portal portal = new Portal(request -> catalogue(request, false, false))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            seedMedia(account);
            new CacheServiceImpl().reloadCache(account, _ -> {});
            assertEquals(List.of("fresh-1", "fresh-2", "fresh-3"), liveIds(account));
            assertMediaPreserved(account);
            account.setAction(vod);
            assertEquals("News", VodCategoryDb.get().getCategories(account).getFirst().getTitle());
        }
    }

    private static Response catalogue(Request request, boolean brokenPage, boolean seriesAvailable) {
        return switch (request.action()) {
            case "handshake" -> Response.ok(TOKEN);
            case "get_profile" -> Response.ok(PROFILE);
            case "get_main_info" -> Response.ok("{\"js\":{}}");
            case "get_genres" -> Response.ok(GENRES);
            case "get_all_channels" -> {
                int pageNumber = Integer.parseInt(request.params().getOrDefault("p", "1"));
                int row = brokenPage ? 1 : pageNumber;
                yield Response.ok(page(pageNumber, 3, 1, "fresh-" + row));
            }
            case "get_categories" -> "series".equals(request.params().get("type")) && !seriesAvailable
                    ? Response.missing() : Response.ok(GENRES);
            default -> Response.missing();
        };
    }

    @Test
    void shortFirstPageCannotReplaceWorkingCatalogue() throws Exception {
        try (Portal portal = new Portal(request -> "get_all_channels".equals(request.action())
                ? Response.ok(page(1, 3, 2, "partial")) : catalogue(request, true, false))) {
            Account account = account(portal, "/c", "/portal.php");
            seedLive(account);
            assertThrows(IllegalStateException.class, () -> new CacheServiceImpl().reloadCache(account, _ -> {}));
            assertEquals(List.of("old"), liveIds(account));
            assertTrue(portal.actions().contains("get_ordered_list"));
        }
    }

    private static String page(int number, int total, int size, String id) {
        JSONObject channel = new JSONObject().put("id", id).put("name", id).put("number", "1")
                .put("tv_genre_id", "10").put("cmd", "http://example.invalid/stream")
                .put("cmd_1", "").put("cmd_2", "").put("cmd_3", "").put("logo", "");
        return new JSONObject().put("js", new JSONObject().put("data", new JSONArray().put(channel))
                .put("cur_page", number).put("total_items", total).put("max_page_items", size)).toString();
    }

    private static Account account(Portal portal, String url, String savedEndpoint) {
        Account account = new Account();
        account.setAccountName("Loopback Stalker");
        account.setUrl(portal.url(url));
        account.setServerPortalUrl(portal.url(savedEndpoint));
        account.setMacAddress("00:1A:79:00:00:01");
        AccountDb.get().save(account);
        return AccountDb.get().getAccountByName(account.getAccountName());
    }

    private static void seedLive(Account account) {
        CategoryDb.get().saveAll(List.of(new Category("old", "Previous", "", false, 0)), account);
        String localId = CategoryDb.get().getCategories(account).getFirst().getDbId();
        ChannelDb.get().saveAll(List.of(channel("old")), localId, account);
    }

    private static void seedMedia(Account account) {
        account.setAction(vod);
        VodCategoryDb.get().saveAll(List.of(new Category("10", "Previous VOD", "", false, 0)), account);
        VodChannelDb.get().saveAll(List.of(channel("movie")), "10", account);
        account.setAction(series);
        SeriesCategoryDb.get().saveAll(List.of(new Category("series", "Previous Series", "", false, 0)), account);
        account.setAction(itv);
    }

    private static void assertMediaPreserved(Account account) {
        account.setAction(vod);
        assertEquals("movie", VodChannelDb.get().getChannels(account, "10").getFirst().getChannelId());
        account.setAction(series);
        assertEquals("Previous Series", SeriesCategoryDb.get().getCategories(account).getFirst().getTitle());
        account.setAction(itv);
    }

    private static Channel channel(String id) {
        Channel channel = new Channel();
        channel.setChannelId(id);
        channel.setName(id);
        return channel;
    }

    private static List<String> liveIds(Account account) {
        return ChannelDb.get().getCachedLiveChannels(account.getDbId()).stream().map(Channel::getChannelId).sorted().toList();
    }

    private record Request(String path, Map<String, String> params, String authorization) {
        String action() {
            return params.getOrDefault("action", "");
        }
    }

    private record Response(int status, String body, String location) {
        Response(int status, String body) { this(status, body, null); }

        static Response missing() { return new Response(404, ""); }
        static Response ok(String body) { return new Response(200, body); }
    }

    private static final class Portal implements AutoCloseable {
        final List<Request> requests = new CopyOnWriteArrayList<>();
        private final HttpServer server;

        Portal(java.util.function.Function<Request, Response> handler) throws IOException {
            server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", exchange -> {
                try (exchange) {
                    Request request = request(exchange);
                    requests.add(request);
                    Response response = handler.apply(request);
                    if (response.location() != null) exchange.getResponseHeaders().set("Location", response.location());
                    byte[] bytes = response.body().getBytes(StandardCharsets.UTF_8);
                    exchange.sendResponseHeaders(response.status(), bytes.length);
                    exchange.getResponseBody().write(bytes);
                }
            });
            server.start();
        }

        private static Request request(HttpExchange exchange) {
            Map<String, String> params = new HashMap<>();
            String query = exchange.getRequestURI().getRawQuery();
            if (query != null) {
                for (String entry : query.split("&")) {
                    String[] pair = entry.split("=", 2);
                    if (pair.length == 2) params.put(pair[0], URLDecoder.decode(pair[1], StandardCharsets.UTF_8));
                }
            }
            return new Request(exchange.getRequestURI().getPath(), params, exchange.getRequestHeaders().getFirst("Authorization"));
        }

        String url(String path) {
            return "http://127.0.0.1:" + server.getAddress().getPort() + path;
        }

        List<String> actions() {
            return requests.stream().map(Request::action).toList();
        }

        @Override
        public void close() {
            server.stop(0);
        }
    }
}
