package com.uiptv.server;

import com.uiptv.util.LanAccessSettings;
import jakarta.servlet.FilterChain;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.junit.jupiter.api.Test;
import org.mockito.MockedStatic;

import java.nio.charset.StandardCharsets;
import java.util.Base64;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class LanAccessAuthenticationFilterTest {
    @Test
    void allowsLoopbackRequestsWithoutLanCredentials() throws Exception {
        HttpServletRequest request = request("127.0.0.1", true, "/accounts", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);

        new LanAccessAuthenticationFilter().doFilter(request, response, chain);

        verify(chain).doFilter(request, response);
        verify(response, never()).sendError(org.mockito.ArgumentMatchers.anyInt());
    }

    @Test
    void rejectsCleartextLanRequestsEvenWhenLanAccessIsEnabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        HttpServletRequest request = request("192.168.1.50", false, "/accounts", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(response).sendError(HttpServletResponse.SC_FORBIDDEN);
            verify(chain, never()).doFilter(request, response);
        }
    }

    @Test
    void permitsUnauthenticatedCleartextLanRequestsOnlyWhenTheExplicitHttpOptionIsEnabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        when(settings.isInsecureHttpEnabled()).thenReturn(true);
        HttpServletRequest request = request("192.168.1.56", false, "/iptv.m3u8", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
            verify(response, never()).sendError(org.mockito.ArgumentMatchers.anyInt());
        }
    }

    @Test
    void requiresThePairingKeyForSecureLanRequests() throws Exception {
        LanAccessSettings settings = enabledSettings();
        when(settings.isAuthorized("correct-key")).thenReturn(true);
        HttpServletRequest request = request("192.168.1.51", true, "/accounts", basic("uiptv:correct-key"));
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
        }
    }

    @Test
    void allowsSecureLanRequestsWithoutPairingWhenKeyProtectionIsDisabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        when(settings.isAccessKeyRequired()).thenReturn(false);
        HttpServletRequest request = request("192.168.1.55", true, "/accounts", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
            verify(response, never()).sendError(org.mockito.ArgumentMatchers.anyInt());
        }
    }

    @Test
    void challengesForMissingOrInvalidLanKey() throws Exception {
        LanAccessSettings settings = enabledSettings();
        HttpServletRequest request = request("192.168.1.52", true, "/accounts", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(response).setHeader("WWW-Authenticate", "Basic realm=\"UIPTV LAN\", charset=\"UTF-8\"");
            verify(response).sendError(HttpServletResponse.SC_UNAUTHORIZED);
            verify(chain, never()).doFilter(request, response);
        }
    }

    @Test
    void rateLimitsRepeatedInvalidPairingKeys() throws Exception {
        LanAccessSettings settings = enabledSettings();
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);
            LanAccessAuthenticationFilter filter = new LanAccessAuthenticationFilter();

            for (int attempt = 0; attempt < 5; attempt++) {
                HttpServletRequest request = request("192.168.1.54", true, "/accounts", null);
                HttpServletResponse response = mock(HttpServletResponse.class);
                filter.doFilter(request, response, mock(FilterChain.class));
                verify(response).sendError(HttpServletResponse.SC_UNAUTHORIZED);
            }

            HttpServletResponse blockedResponse = mock(HttpServletResponse.class);
            filter.doFilter(request("192.168.1.54", true, "/accounts", null), blockedResponse, mock(FilterChain.class));

            verify(blockedResponse).setHeader("Retry-After", "300");
            verify(blockedResponse).sendError(429);
        }
    }

    @Test
    void requiresTheLanKeyForRemoteSyncBootstrapWhenKeyProtectionIsEnabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        HttpServletRequest request = request("192.168.1.53", true, "/remote-sync/request", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(response).setHeader("WWW-Authenticate", "Basic realm=\"UIPTV LAN\", charset=\"UTF-8\"");
            verify(response).sendError(HttpServletResponse.SC_UNAUTHORIZED);
            verify(chain, never()).doFilter(request, response);
        }
    }

    @Test
    void acceptsTheLanKeyForRemoteSyncBootstrapWhenKeyProtectionIsEnabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        when(settings.isAuthorized("correct-key")).thenReturn(true);
        HttpServletRequest request = request(
                "192.168.1.53", true, "/remote-sync/request", basic("uiptv:correct-key"));
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
            verify(response, never()).sendError(org.mockito.ArgumentMatchers.anyInt());
        }
    }

    @Test
    void allowsRemoteSyncBootstrapWithoutTheLanKeyWhenKeyProtectionIsDisabled() throws Exception {
        LanAccessSettings settings = enabledSettings();
        when(settings.isAccessKeyRequired()).thenReturn(false);
        HttpServletRequest request = request("192.168.1.53", true, "/remote-sync/health", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
            verify(response, never()).sendError(org.mockito.ArgumentMatchers.anyInt());
        }
    }

    @Test
    void leavesEstablishedRemoteSyncSessionsToTheirSessionSecretFilter() throws Exception {
        LanAccessSettings settings = enabledSettings();
        HttpServletRequest request = request("192.168.1.53", true, "/remote-sync/status", null);
        HttpServletResponse response = mock(HttpServletResponse.class);
        FilterChain chain = mock(FilterChain.class);
        try (MockedStatic<LanAccessSettings> mocked = mockStatic(LanAccessSettings.class)) {
            mocked.when(LanAccessSettings::getInstance).thenReturn(settings);

            new LanAccessAuthenticationFilter().doFilter(request, response, chain);

            verify(chain).doFilter(request, response);
        }
    }

    private static LanAccessSettings enabledSettings() {
        LanAccessSettings settings = mock(LanAccessSettings.class);
        when(settings.isEnabled()).thenReturn(true);
        when(settings.isAccessKeyRequired()).thenReturn(true);
        return settings;
    }

    private static HttpServletRequest request(String remoteAddress, boolean secure, String path, String authorization) {
        HttpServletRequest request = mock(HttpServletRequest.class);
        when(request.getRemoteAddr()).thenReturn(remoteAddress);
        when(request.isSecure()).thenReturn(secure);
        when(request.getRequestURI()).thenReturn(path);
        when(request.getContextPath()).thenReturn("");
        when(request.getHeader("Authorization")).thenReturn(authorization);
        return request;
    }

    private static String basic(String credentials) {
        return "Basic " + Base64.getEncoder().encodeToString(credentials.getBytes(StandardCharsets.UTF_8));
    }
}
