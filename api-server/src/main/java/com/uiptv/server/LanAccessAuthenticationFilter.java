package com.uiptv.server;

import com.uiptv.util.LanAccessSettings;
import jakarta.servlet.Filter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.ServletRequest;
import jakarta.servlet.ServletResponse;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;

/** Requires the shared LAN pairing key for non-loopback requests that bootstrap a session or use the LAN API. */
final class LanAccessAuthenticationFilter implements Filter {
    private static final String BASIC_REALM = "UIPTV LAN";
    private static final Set<String> REMOTE_SYNC_BOOTSTRAP_PATHS = Set.of(
            "/remote-sync/health",
            "/remote-sync/request"
    );
    private static final int MAX_FAILED_ATTEMPTS = 5;
    private static final long FAILURE_WINDOW_MILLIS = TimeUnit.MINUTES.toMillis(5);
    private static final ConcurrentHashMap<String, FailureWindow> FAILURES = new ConcurrentHashMap<>();

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        HttpServletRequest httpRequest = (HttpServletRequest) request;
        HttpServletResponse httpResponse = (HttpServletResponse) response;
        if (isLoopback(httpRequest.getRemoteAddr())) {
            chain.doFilter(request, response);
            return;
        }
        LanAccessSettings settings = LanAccessSettings.getInstance();
        if (!httpRequest.isSecure()) {
            if (settings.isInsecureHttpEnabled()) {
                // The user explicitly accepted unencrypted, unauthenticated LAN access.
                chain.doFilter(request, response);
            } else {
                httpResponse.sendError(HttpServletResponse.SC_FORBIDDEN);
            }
            return;
        }
        if (!settings.isEnabled()) {
            httpResponse.sendError(HttpServletResponse.SC_FORBIDDEN);
            return;
        }

        String path = httpRequest.getRequestURI().substring(httpRequest.getContextPath().length());
        if (path.startsWith("/remote-sync/") && !REMOTE_SYNC_BOOTSTRAP_PATHS.contains(path)) {
            // After bootstrap, remote sync uses a high-entropy session secret, expiry and host approval workflow.
            chain.doFilter(request, response);
            return;
        }
        if (!LanAccessSettings.getInstance().isAccessKeyRequired()) {
            chain.doFilter(request, response);
            return;
        }

        String clientAddress = httpRequest.getRemoteAddr();
        if (isAuthorized(httpRequest.getHeader("Authorization"))) {
            FAILURES.remove(clientAddress);
            chain.doFilter(request, response);
            return;
        }

        FailureWindow window = FAILURES.compute(clientAddress, (key, current) ->
                current == null || current.isExpired() ? new FailureWindow() : current.recordFailure());
        httpResponse.setHeader("Cache-Control", "no-store");
        if (window.attempts() > MAX_FAILED_ATTEMPTS) {
            httpResponse.setHeader("Retry-After", String.valueOf(TimeUnit.MILLISECONDS.toSeconds(FAILURE_WINDOW_MILLIS)));
            httpResponse.sendError(429);
            return;
        }
        httpResponse.setHeader("WWW-Authenticate", "Basic realm=\"" + BASIC_REALM + "\", charset=\"UTF-8\"");
        httpResponse.sendError(HttpServletResponse.SC_UNAUTHORIZED);
    }

    private static boolean isAuthorized(String authorization) {
        if (authorization == null || !authorization.regionMatches(true, 0, "Basic ", 0, 6)) {
            return false;
        }
        try {
            String credentials = new String(Base64.getDecoder().decode(authorization.substring(6).trim()), StandardCharsets.UTF_8);
            int separator = credentials.indexOf(':');
            if (separator < 0 || !"uiptv".equalsIgnoreCase(credentials.substring(0, separator))) {
                return false;
            }
            return LanAccessSettings.getInstance().isAuthorized(credentials.substring(separator + 1));
        } catch (IllegalArgumentException error) {
            return false;
        }
    }

    private static boolean isLoopback(String address) {
        if (address == null || address.isBlank()) return false;
        try {
            return InetAddress.getByName(address).isLoopbackAddress();
        } catch (IOException _) {
            return false;
        }
    }

    private record FailureWindow(long startedAt, int attempts) {
        private FailureWindow() {
            this(System.currentTimeMillis(), 1);
        }

        private FailureWindow recordFailure() {
            return new FailureWindow(startedAt, attempts + 1);
        }

        private boolean isExpired() {
            return System.currentTimeMillis() - startedAt >= FAILURE_WINDOW_MILLIS;
        }
    }
}
