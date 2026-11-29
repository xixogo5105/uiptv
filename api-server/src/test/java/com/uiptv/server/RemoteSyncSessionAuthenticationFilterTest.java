package com.uiptv.server;

import com.uiptv.service.remotesync.RemoteSyncHttpClient;
import com.uiptv.service.remotesync.RemoteSyncSessionService;
import jakarta.servlet.FilterChain;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.junit.jupiter.api.Test;
import org.mockito.MockedStatic;

import static org.mockito.Mockito.*;

class RemoteSyncSessionAuthenticationFilterTest {
    @Test
    void rejectsMissingOrInvalidSessionSecret() throws Exception {
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        RemoteSyncSessionService sessions = mock(RemoteSyncSessionService.class);
        when(sessions.isSessionSecretValid("session-id", null)).thenReturn(false);

        try (MockedStatic<RemoteSyncSessionService> singleton = mockStatic(RemoteSyncSessionService.class)) {
            singleton.when(RemoteSyncSessionService::getInstance).thenReturn(sessions);
            RemoteSyncSessionAuthenticationFilter filter = new RemoteSyncSessionAuthenticationFilter();
            for (String path : new String[]{"/remote-sync/status", "/remote-sync/upload", "/remote-sync/download",
                    "/remote-sync/complete", "/remote-sync/keepalive"}) {
                filter.doFilter(request(path, null), response, chain);
            }
        }

        verify(response, times(5)).sendError(HttpServletResponse.SC_UNAUTHORIZED);
        verify(response, times(5)).setHeader("Cache-Control", "no-store");
        verifyNoInteractions(chain);
    }

    @Test
    void acceptsSessionSecretInHeaderAndDoesNotRequireItForHealth() throws Exception {
        HttpServletRequest request = request("/remote-sync/status", "transfer-secret");
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        RemoteSyncSessionService sessions = mock(RemoteSyncSessionService.class);
        when(sessions.isSessionSecretValid("session-id", "transfer-secret")).thenReturn(true);

        try (MockedStatic<RemoteSyncSessionService> singleton = mockStatic(RemoteSyncSessionService.class)) {
            singleton.when(RemoteSyncSessionService::getInstance).thenReturn(sessions);
            RemoteSyncSessionAuthenticationFilter filter = new RemoteSyncSessionAuthenticationFilter();
            filter.doFilter(request, response, chain);

            HttpServletRequest healthRequest = request("/remote-sync/health", null);
            filter.doFilter(healthRequest, response, chain);
        }

        verify(chain, times(2)).doFilter(any(), any());
        verify(sessions).isSessionSecretValid("session-id", "transfer-secret");
        verify(response, times(2)).setHeader("Cache-Control", "no-store");
    }

    private static HttpServletRequest request(String path, String secret) {
        HttpServletRequest request = mock(HttpServletRequest.class);
        when(request.getRequestURI()).thenReturn(path);
        when(request.getContextPath()).thenReturn("");
        when(request.getParameter("sessionId")).thenReturn("session-id");
        when(request.getHeader(RemoteSyncHttpClient.SESSION_SECRET_HEADER)).thenReturn(secret);
        return request;
    }
}
