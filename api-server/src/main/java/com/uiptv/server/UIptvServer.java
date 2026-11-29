package com.uiptv.server;

import com.uiptv.server.api.json.*;
import com.uiptv.server.html.HttpSpaHtmlServer;
import jakarta.servlet.Filter;
import org.eclipse.jetty.server.HttpConfiguration;
import org.eclipse.jetty.server.HttpConnectionFactory;
import org.eclipse.jetty.server.SecureRequestCustomizer;
import org.eclipse.jetty.server.Server;
import org.eclipse.jetty.server.ServerConnector;
import org.eclipse.jetty.server.SslConnectionFactory;
import org.eclipse.jetty.ee9.servlet.FilterHolder;
import org.eclipse.jetty.ee9.servlet.ServletContextHandler;
import org.eclipse.jetty.ee9.servlet.ServletHolder;
import org.eclipse.jetty.util.ssl.SslContextFactory;
import org.eclipse.jetty.util.thread.QueuedThreadPool;
import org.eclipse.jetty.ee9.websocket.server.config.JettyWebSocketServletContainerInitializer;

import com.sun.net.httpserver.HttpHandler;
import java.io.IOException;
import java.net.BindException;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Set;

import static com.uiptv.util.AppLog.addInfoLog;
import static com.uiptv.util.AppLog.addWarningLog;
import static com.uiptv.util.ServerUrlUtil.*;

public class UIptvServer {
    private static final int MIN_HTTP_WORKERS = 20;
    private static final SecureRandom SECURE_RANDOM = new SecureRandom();
    private static Server httpServer;
    private static ServerConnector desktopApiConnector;
    private static int desktopApiPort;
    private static final String DESKTOP_API_TOKEN = createDesktopApiToken();

    private UIptvServer() {
    }

    private static String createDesktopApiToken() {
        byte[] bytes = new byte[32];
        SECURE_RANDOM.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    public static String getDesktopApiToken() {
        return DESKTOP_API_TOKEN;
    }

    public static String getDesktopApiLoopbackUrl() {
        if (desktopApiPort > 0) {
            return "http://127.0.0.1:" + desktopApiPort;
        }
        return "http://127.0.0.1:" + getConfiguredServerPort();
    }

    public static int getDesktopApiPort() {
        return desktopApiPort;
    }

    private static void initialiseServer(boolean includePublicListeners) throws IOException {
        stop();
        String httpPort = getHttpPort();
        int port = Integer.parseInt(httpPort);
        boolean httpsEnabled = isHttpsServerEnabled();
        String httpsPort = getHttpsPort();
        int securePort = Integer.parseInt(httpsPort);
        if (includePublicListeners && httpsEnabled && securePort == port) {
            throw new IOException("HTTPS server port must be different from HTTP server port.");
        }
        int workerThreads = Math.max(MIN_HTTP_WORKERS, Runtime.getRuntime().availableProcessors() * 4);
        int ioThreads = Math.max(2, Runtime.getRuntime().availableProcessors());

        QueuedThreadPool threadPool = new QueuedThreadPool();
        threadPool.setMinThreads(ioThreads);
        threadPool.setMaxThreads(workerThreads);
        httpServer = new Server(threadPool);
        // Do not let an abandoned browser stream or long-lived SSE request make
        // desktop shutdown wait indefinitely. Jetty still gets a short grace
        // period to close active connections cleanly.
        httpServer.setStopTimeout(1_000L);

        HttpConfiguration httpConfig = new HttpConfiguration();
        httpConfig.setSendServerVersion(false);
        httpConfig.setRequestHeaderSize(8192);
        httpConfig.setResponseHeaderSize(8192);

        List<String> httpBindAddresses = getHttpServerBindAddresses();
        if (includePublicListeners) {
            for (String bindAddress : httpBindAddresses) {
                ServerConnector httpConnector = new ServerConnector(httpServer,
                        new HttpConnectionFactory(httpConfig));
                httpConnector.setHost(bindAddress);
                httpConnector.setPort(port);
                httpServer.addConnector(httpConnector);
            }
        }

        // Desktop API traffic has a dedicated loopback-only connector on an
        // ephemeral port. LAN web routes continue to use the configured port.
        desktopApiConnector = new ServerConnector(httpServer,
                new HttpConnectionFactory(httpConfig));
        desktopApiConnector.setHost("127.0.0.1");
        desktopApiConnector.setPort(0);
        httpServer.addConnector(desktopApiConnector);

        if (includePublicListeners && httpsEnabled) {
            List<String> httpsBindAddresses = getServerBindAddresses();
            var sslContext = LocalHttpsCertificateStore.sslContext(httpsBindAddresses);
            HttpConfiguration httpsConfig = new HttpConfiguration(httpConfig);
            httpsConfig.addCustomizer(new SecureRequestCustomizer());
            SslContextFactory.Server sslContextFactory = new SslContextFactory.Server();
            sslContextFactory.setSslContext(sslContext);
            
            for (String bindAddress : httpsBindAddresses) {
                ServerConnector httpsConnector = new ServerConnector(httpServer,
                        new SslConnectionFactory(sslContextFactory, "http/1.1"),
                        new HttpConnectionFactory(httpsConfig));
                httpsConnector.setHost(bindAddress);
                httpsConnector.setPort(securePort);
                httpServer.addConnector(httpsConnector);
            }
        }

        ServletContextHandler context = new ServletContextHandler(ServletContextHandler.SESSIONS);
        context.setContextPath("/");
        JettyWebSocketServletContainerInitializer.configure(context, null);
        configureServer(context);
        httpServer.setHandler(context);
    }

    private static void configureServer(ServletContextHandler context) {
        Filter loggingFilter = new WebRequestActivityLoggingFilter();
        context.addFilter(new FilterHolder(loggingFilter), "/*", null);
        context.addFilter(new FilterHolder(new LocalRequestOriginFilter()), "/*", null);
        context.addFilter(new FilterHolder(new DesktopApiSecurityFilter(DESKTOP_API_TOKEN)),
                "/api/v1/*", null);
        context.addFilter(new FilterHolder(new LanAccessAuthenticationFilter()), "/*", null);
        context.addFilter(new FilterHolder(new RemoteSyncSessionAuthenticationFilter()), "/remote-sync/*", null);

        // SPA routes
        addServlet(context, "/", new HttpSpaHtmlServer());
        addServlet(context, "/index.html", new HttpSpaHtmlServer());
        addServlet(context, "/drm.html", new HttpSpaHtmlServer());

        // PWA routes
        addServlet(context, "/manifest.json", new HttpManifestServer());
        addServlet(context, "/epg-labels.json", new HttpManifestServer());
        addServlet(context, "/sw.js", new HttpJavascriptServer());

        // Assets
        addServlet(context, "/icon.ico", new HttpIconServer());
        addServlet(context, "/icon.png", new HttpIconServer());
        addServlet(context, "/icon-192.png", new HttpIconServer());
        addServlet(context, "/icon-512.png", new HttpIconServer());
        addServlet(context, "/icon-maskable-512.png", new HttpIconServer());

        // Static file servers
        addServlet(context, "/javascript/*", new HttpJavascriptServer());
        addServlet(context, "/js/*", new HttpJavascriptServer());
        addServlet(context, "/css/*", new HttpCssServer());
        addServlet(context, "/images/*", new HttpImageServer());

        // Local stream proxy for web playback.
        addServlet(context, "/proxy-stream/*", new HttpProxyStreamServer());
        addServlet(context, "/bingewatch.m3u8", new HttpBingeWatchPlaylistServer());
        addServlet(context, "/bingwatch/*", new HttpBingeWatchEntryServer());

        // API JSON servers
        addServlet(context, "/api/v1/*", new HttpDesktopApiV1GatewayServer());
        addServlet(context, "/accounts", new HttpAccountJsonServer());
        addServlet(context, "/categories", new HttpCategoryJsonServer());
        addServlet(context, "/channels", new HttpChannelJsonServer());
        addServlet(context, "/seriesEpisodes", new HttpSeriesEpisodesJsonServer());
        addServlet(context, "/seriesDetails", new HttpSeriesDetailsJsonServer());
        addServlet(context, "/bingeWatchSession", new HttpBingeWatchSessionJsonServer());
        addServlet(context, "/watchingNow", new HttpWatchingNowJsonServer());
        addServlet(context, "/liveGuide", new HttpLiveGuideJsonServer());
        addServlet(context, "/playerEpg", new HttpPlayerEpgJsonServer());
        addServlet(context, "/watchingNowSeriesEpisodes", new HttpWatchingNowSeriesEpisodesJsonServer());
        addServlet(context, "/watchingNowSeriesAction", new HttpWatchingNowSeriesActionServer());
        addServlet(context, "/watchingNowVod", new HttpWatchingNowVodJsonServer());
        addServlet(context, "/watchingNowVodAction", new HttpWatchingNowVodActionServer());
        addServlet(context, "/vodDetails", new HttpVodDetailsJsonServer());
        // Single player gateway: /player is canonical, legacy /player/* paths are handled by prefix routing.
        addServlet(context, "/player/*", new HttpPlayerGatewayServer());
        addServlet(context, "/bookmarks", new HttpBookmarksJsonServer());
        addServlet(context, "/config", new HttpConfigJsonServer());
        addServlet(context, "/remote-sync/health", new HttpRemoteSyncHealthServer());
        addServlet(context, "/remote-sync/request", new HttpRemoteSyncRequestServer());
        addServlet(context, "/remote-sync/status", new HttpRemoteSyncStatusServer());
        context.addServlet(new ServletHolder(new com.uiptv.server.api.json.RemoteSyncKeepAliveWebSocket()),
                "/remote-sync/keepalive");
        addServlet(context, "/remote-sync/upload", new HttpRemoteSyncUploadServer());
        addServlet(context, "/remote-sync/download", new HttpRemoteSyncDownloadServer());
        addServlet(context, "/remote-sync/complete", new HttpRemoteSyncCompleteServer());
        addServlet(context, "/playlist.m3u8", new HttpM3u8PlayListServer());
        addServlet(context, "/bookmarkEntry.ts", new HttpM3u8BookmarkEntry());
        addServlet(context, "/bookmarks.m3u8", new HttpM3u8BookmarkPlayListServer());
        addServlet(context, "/iptv.m3u8", new HttpIptvM3u8Server());
        addServlet(context, "/iptv.m3u", new HttpIptvM3u8Server());

        // Fallback for SPA
        addServlet(context, "/*", new HttpSpaHtmlServer());
    }

    private static void addServlet(ServletContextHandler context, String pathSpec, HttpHandler handler) {
        context.addServlet(new ServletHolder(new JettyHttpHandlerAdapter(handler)), pathSpec);
    }

    private static String getHttpPort() {
        return getConfiguredServerPort();
    }

    private static String getHttpsPort() {
        return getConfiguredHttpsServerPort();
    }

    public static void enableFlutterRemoteSyncApprovals() {
        HttpDesktopRemoteSyncServer.getInstance().enableFlutterApprovals();
    }

    public static synchronized void start() throws IOException {
        initialiseAndStartServer();
    }

    public static synchronized boolean ensureStarted() throws IOException {
        if (isRunning()) {
            return false;
        }
        initialiseAndStartServer();
        return true;
    }

    private static void initialiseAndStartServer() throws IOException {
        initialiseServer(true);
        boolean publicListenersStarted = true;
        try {
            httpServer.start();
        } catch (Exception e) {
            if (!isAddressAlreadyInUse(e)) {
                throw new IOException("Failed to start server", e);
            }
            addWarningLog(UIptvServer.class,
                    "Configured HTTP/HTTPS port is already in use; starting the desktop API without public listeners.");
            publicListenersStarted = false;
            initialiseServer(false);
            try {
                httpServer.start();
            } catch (Exception fallbackError) {
                fallbackError.addSuppressed(e);
                stop();
                throw new IOException("Failed to start desktop API server", fallbackError);
            }
        }
        refreshDesktopApiPort();
        addServerStartedLog(publicListenersStarted);
    }

    private static boolean isAddressAlreadyInUse(Throwable failure) {
        Set<Throwable> visited = Collections.newSetFromMap(new IdentityHashMap<>());
        return isAddressAlreadyInUse(failure, visited);
    }

    private static boolean isAddressAlreadyInUse(Throwable failure, Set<Throwable> visited) {
        if (failure == null || !visited.add(failure)) {
            return false;
        }
        if (failure instanceof BindException) {
            return true;
        }
        if (isAddressAlreadyInUse(failure.getCause(), visited)) {
            return true;
        }
        for (Throwable suppressed : failure.getSuppressed()) {
            if (isAddressAlreadyInUse(suppressed, visited)) {
                return true;
            }
        }
        return false;
    }

    private static void refreshDesktopApiPort() {
        if (desktopApiConnector != null) {
            desktopApiPort = desktopApiConnector.getLocalPort();
        }
    }

    public static synchronized void stop() {
        if (httpServer != null) {
            try {
                httpServer.stop();
            } catch (Exception e) {
                addInfoLog(UIptvServer.class, "Error stopping server: " + e.getMessage());
            }
            httpServer = null;
            desktopApiConnector = null;
            desktopApiPort = 0;
            addInfoLog(UIptvServer.class, "Server Stopped");
        }
    }

    public static synchronized boolean isRunning() {
        return httpServer != null && httpServer.isRunning();
    }

    public static String getHttpsCertificateFingerprint() throws IOException {
        return LocalHttpsCertificateStore.fingerprint(getServerBindAddresses());
    }

    private static void addServerStartedLog(boolean publicListenersStarted) {
        if (!publicListenersStarted) {
            addInfoLog(UIptvServer.class,
                    "Desktop API started on loopback port " + desktopApiPort
                            + "; configured public HTTP/HTTPS listeners are unavailable.");
            return;
        }
        String message = "Server Started on HTTP port " + getHttpPort();
        if (isHttpsServerEnabled()) {
            message += " and HTTPS port " + getHttpsPort();
        }
        addInfoLog(UIptvServer.class, message);
    }
}
