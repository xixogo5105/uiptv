package com.uiptv.service.remotesync;

import com.uiptv.util.HttpUtil;
import org.apache.hc.core5.http.ContentType;
import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.net.URLEncoder;
import java.net.URI;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.Map;
import java.util.Locale;

public class RemoteSyncHttpClient {
    public static final String SESSION_SECRET_HEADER = "X-UIPTV-Remote-Sync-Secret";
    private static final int DEFAULT_CONNECT_TIMEOUT_SECONDS = Integer.getInteger("uiptv.remote.sync.http.connect.timeout.seconds", 10);
    private static final int DEFAULT_CONNECTION_REQUEST_TIMEOUT_SECONDS = Integer.getInteger("uiptv.remote.sync.http.connection.request.timeout.seconds", 10);
    private static final int DEFAULT_RESPONSE_TIMEOUT_SECONDS = Integer.getInteger("uiptv.remote.sync.http.response.timeout.seconds", 120);
    private static final Map<String, String> JSON_HEADERS = Map.of("Content-Type", "application/json");
    private static final HttpUtil.RequestOptions REQUEST_OPTIONS = new HttpUtil.RequestOptions(
            false,
            true,
            DEFAULT_CONNECT_TIMEOUT_SECONDS,
            DEFAULT_CONNECTION_REQUEST_TIMEOUT_SECONDS,
            DEFAULT_RESPONSE_TIMEOUT_SECONDS
    );
    private static final HttpClient KEEPALIVE_HTTP_CLIENT = createKeepAliveHttpClient();

    public void checkHealth(String baseUrl) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        JSONObject json = executeJson(HttpUtil.sendRequest(baseUrl + "/remote-sync/health", null, "GET", null, REQUEST_OPTIONS));
        if (!"ok".equalsIgnoreCase(json.optString("status", ""))) {
            throw new IOException("Remote sync server did not respond with OK status");
        }
    }

    public RemoteSyncSessionState createSession(String baseUrl, RemoteSyncRequest request) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        JSONObject response = executeJson(HttpUtil.sendRequest(
                baseUrl + "/remote-sync/request",
                JSON_HEADERS,
                "POST",
                RemoteSyncJson.toJson(request).toString(),
                REQUEST_OPTIONS
        ));
        return RemoteSyncJson.toSessionState(response);
    }

    public RemoteSyncSessionState getSessionState(String baseUrl, String sessionId, String transferSecret) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        JSONObject response = executeJson(HttpUtil.sendRequest(
                sessionUrl(baseUrl, "/remote-sync/status", sessionId),
                authenticatedHeaders(transferSecret),
                "GET",
                null,
                REQUEST_OPTIONS
        ));
        return RemoteSyncJson.toSessionState(response);
    }

    /** Opens a persistent guest connection; the host sends ping frames and renews its lease on pong. */
    public AutoCloseable openKeepAlive(String baseUrl, String sessionId, String transferSecret) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        String websocketBase = baseUrl.startsWith("https://")
                ? "wss://" + baseUrl.substring("https://".length())
                : "ws://" + baseUrl.substring("http://".length());
        URI uri = URI.create(sessionUrl(websocketBase, "/remote-sync/keepalive", sessionId));
        try {
            WebSocket socket = KEEPALIVE_HTTP_CLIENT.newWebSocketBuilder()
                    .header(SESSION_SECRET_HEADER, transferSecret)
                    .buildAsync(uri, new WebSocket.Listener() {
                        @Override
                        public void onOpen(WebSocket webSocket) {
                            webSocket.request(1);
                        }

                        @Override
                        public CompletableFuture<?> onPing(WebSocket webSocket, java.nio.ByteBuffer message) {
                            webSocket.request(1);
                            return CompletableFuture.completedFuture(null);
                        }
                    }).get(10, TimeUnit.SECONDS);
            return new KeepAlive(socket);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new IOException("Interrupted while opening remote sync keep-alive with the host", ex);
        } catch (Exception ex) {
            Throwable cause = ex.getCause() == null ? ex : ex.getCause();
            throw new IOException("Could not open remote sync keep-alive with the host", cause);
        }
    }

    public static final class KeepAlive implements AutoCloseable {
        private final WebSocket socket;

        private KeepAlive(WebSocket socket) {
            this.socket = socket;
        }

        @Override
        public void close() {
            if (!socket.isOutputClosed()) socket.sendClose(WebSocket.NORMAL_CLOSURE, "Sync finished");
        }
    }

    public RemoteSyncExecutionResult uploadSnapshot(String baseUrl, String sessionId, String transferSecret, Path snapshotPath) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        return RemoteSyncJson.toExecutionResult(executeJson(HttpUtil.sendFileRequest(
                sessionUrl(baseUrl, "/remote-sync/upload", sessionId),
                authenticatedHeaders(transferSecret),
                "PUT",
                snapshotPath,
                ContentType.APPLICATION_OCTET_STREAM,
                REQUEST_OPTIONS
        )));
    }

    public Path downloadSnapshot(String baseUrl, String sessionId, String transferSecret) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        try (HttpUtil.StreamResult response = HttpUtil.openStream(
                sessionUrl(baseUrl, "/remote-sync/download", sessionId),
                authenticatedHeaders(transferSecret),
                "GET",
                null,
                REQUEST_OPTIONS
        )) {
            if (response.statusCode() >= 300) {
                throw new IOException("Remote sync request failed with status " + response.statusCode());
            }
            Path snapshotPath = SecureTempFileSupport.createTempFile("uiptv-remote-download-", ".db");
            try (InputStream body = response.bodyStream()) {
                RemoteSyncSessionService.copyBounded(body, snapshotPath, RemoteSyncSessionService.MAX_TRANSFER_BYTES);
            } catch (IOException ex) {
                Files.deleteIfExists(snapshotPath);
                throw ex;
            }
            return snapshotPath;
        }
    }

    public void completeSession(String baseUrl, String sessionId, String transferSecret, boolean success, String message) throws IOException {
        baseUrl = requireSecureBaseUrl(baseUrl);
        JSONObject json = new JSONObject()
                .put("sessionId", sessionId)
                .put("success", success)
                .put("message", message == null ? "" : message);
        executeJson(HttpUtil.sendRequest(
                baseUrl + "/remote-sync/complete",
                mergeHeaders(JSON_HEADERS, authenticatedHeaders(transferSecret)),
                "POST",
                json.toString(),
                REQUEST_OPTIONS
        ));
    }

    private JSONObject executeJson(HttpUtil.HttpResult response) throws IOException {
        String body = response.body();
        if (response.statusCode() >= 300) {
            throw new IOException(body == null || body.isBlank()
                    ? "Remote sync request failed with status " + response.statusCode()
                    : body);
        }
        return body == null || body.isBlank() ? new JSONObject() : new JSONObject(body);
    }

    private static String sessionUrl(String baseUrl, String path, String sessionId) {
        String encodedSessionId = URLEncoder.encode(sessionId == null ? "" : sessionId, StandardCharsets.UTF_8);
        return baseUrl + path + "?sessionId=" + encodedSessionId;
    }

    private static Map<String, String> authenticatedHeaders(String transferSecret) {
        if (transferSecret == null || transferSecret.isBlank()) {
            throw new IllegalArgumentException("Remote sync transfer secret is required");
        }
        return Map.of(SESSION_SECRET_HEADER, transferSecret);
    }

    private static Map<String, String> mergeHeaders(Map<String, String> first, Map<String, String> second) {
        java.util.HashMap<String, String> merged = new java.util.HashMap<>(first);
        merged.putAll(second);
        return Map.copyOf(merged);
    }

    static String requireSecureBaseUrl(String baseUrl) throws IOException {
        if (baseUrl == null || baseUrl.isBlank()) {
            throw new IOException("Remote sync host is missing");
        }
        final URI uri;
        try {
            uri = URI.create(baseUrl.trim());
        } catch (IllegalArgumentException _) {
            throw new IOException("Remote sync host URL is invalid");
        }
        String scheme = uri.getScheme();
        String host = uri.getHost();
        if (host == null || uri.getRawUserInfo() != null || uri.getRawQuery() != null || uri.getRawFragment() != null
                || uri.getRawPath() != null && !uri.getRawPath().isEmpty() && !"/".equals(uri.getRawPath())) {
            throw new IOException("Remote sync host URL is invalid");
        }
        if ("https".equalsIgnoreCase(scheme)) {
            return trimTrailingSlash(uri.toString());
        }
        if ("http".equalsIgnoreCase(scheme) && isLoopbackHost(host)) {
            return trimTrailingSlash(uri.toString());
        }
        throw new IOException("Remote sync requires HTTPS for non-loopback hosts");
    }

    private static String trimTrailingSlash(String value) {
        int schemeEnd = value.indexOf(':');
        if (schemeEnd > 0) {
            value = value.substring(0, schemeEnd).toLowerCase(Locale.ROOT) + value.substring(schemeEnd);
        }
        return value.endsWith("/") ? value.substring(0, value.length() - 1) : value;
    }

    private static boolean isLoopbackHost(String host) {
        if ("localhost".equalsIgnoreCase(host)) return true;
        String literal = host.startsWith("[") && host.endsWith("]") ? host.substring(1, host.length() - 1) : host;
        if (!literal.matches("[0-9.]+|[0-9A-Fa-f:]+")) return false;
        try {
            return InetAddress.getByName(literal).isLoopbackAddress();
        } catch (UnknownHostException _) {
            return false;
        }
    }

    static boolean isSecureBaseUrl(String baseUrl) {
        try {
            requireSecureBaseUrl(baseUrl);
            return true;
        } catch (IOException _) {
            return false;
        }
    }

    private static HttpClient createKeepAliveHttpClient() {
        // Use the platform trust store and default hostname verification. Remote sync may
        // carry a database snapshot, so an untrusted or mismatched TLS peer must fail closed.
        return HttpClient.newHttpClient();
    }
}
