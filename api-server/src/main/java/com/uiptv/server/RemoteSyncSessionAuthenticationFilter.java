package com.uiptv.server;

import com.uiptv.service.remotesync.RemoteSyncHttpClient;
import com.uiptv.service.remotesync.RemoteSyncSessionService;
import jakarta.servlet.Filter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.ServletRequest;
import jakarta.servlet.ServletResponse;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.util.Set;

/** Applies one shared session-capability check to every remote-sync operation after pairing. */
final class RemoteSyncSessionAuthenticationFilter implements Filter {
    private static final Set<String> PROTECTED_PATHS = Set.of(
            "/remote-sync/status",
            "/remote-sync/upload",
            "/remote-sync/download",
            "/remote-sync/complete",
            "/remote-sync/keepalive"
    );

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        HttpServletRequest httpRequest = (HttpServletRequest) request;
        HttpServletResponse httpResponse = (HttpServletResponse) response;
        String path = httpRequest.getRequestURI().substring(httpRequest.getContextPath().length());
        if (path.startsWith("/remote-sync/")) {
            httpResponse.setHeader("Cache-Control", "no-store");
        }
        if (!PROTECTED_PATHS.contains(path)) {
            chain.doFilter(request, response);
            return;
        }

        String sessionId = httpRequest.getParameter("sessionId");
        String transferSecret = httpRequest.getHeader(RemoteSyncHttpClient.SESSION_SECRET_HEADER);
        if (!RemoteSyncSessionService.getInstance().isSessionSecretValid(sessionId, transferSecret)) {
            httpResponse.sendError(HttpServletResponse.SC_UNAUTHORIZED);
            return;
        }
        chain.doFilter(request, response);
    }
}
