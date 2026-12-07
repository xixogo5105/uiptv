package com.uiptv.util;

import static org.mockito.Mockito.mockStatic;
import com.uiptv.service.ConfigurationService;
import com.uiptv.model.Configuration;
import com.uiptv.server.UIptvServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.MockedStatic;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class ServerUrlUtilTest {
    private MockedStatic<LanAccessSettings> mockedLanSettings;
    private LanAccessSettings lanSettings;

    @BeforeEach
    void resetFakeServer() {
        UIptvServer.reset();
        lanSettings = mock(LanAccessSettings.class);
        when(lanSettings.isEnabled()).thenReturn(false);
        mockedLanSettings = mockStatic(LanAccessSettings.class);
        mockedLanSettings.when(LanAccessSettings::getInstance).thenReturn(lanSettings);
    }

    @AfterEach
    void closeLanAccessSettingsMock() {
        mockedLanSettings.close();
    }

    @Test
    void testGetLocalServerUrl_Default() {
        try (MockedStatic<ConfigurationService> mockedService = mockStatic(ConfigurationService.class)) {
            ConfigurationService service = mock(ConfigurationService.class);
            Configuration config = new Configuration();
            when(service.read()).thenReturn(config);
            mockedService.when(ConfigurationService::getInstance).thenReturn(service);

            assertEquals("http://" + ServerUrlUtil.getPublishedServerHost() + ":8888", ServerUrlUtil.getLocalServerUrl());
            assertEquals("http://127.0.0.1:8888", ServerUrlUtil.getLoopbackServerUrl());
            assertEquals("https://" + ServerUrlUtil.getPublishedServerHost() + ":8443", ServerUrlUtil.getLocalSecureServerUrl());
            assertEquals("https://127.0.0.1:8443", ServerUrlUtil.getLoopbackSecureServerUrl());
            assertFalse(ServerUrlUtil.isHttpsServerEnabled());
            assertFalse(ServerUrlUtil.getLocalServerUrl().contains("0.0.0.0"));
            assertFalse(ServerUrlUtil.getServerBindAddresses().contains("0.0.0.0"));
        }
    }

    @Test
    void testGetLocalServerUrl_CustomPort() {
        try (MockedStatic<ConfigurationService> mockedService = mockStatic(ConfigurationService.class)) {
            ConfigurationService service = mock(ConfigurationService.class);
            Configuration config = new Configuration();
            config.setServerPort("9090");
            when(service.read()).thenReturn(config);
            mockedService.when(ConfigurationService::getInstance).thenReturn(service);

            assertEquals("http://" + ServerUrlUtil.getPublishedServerHost() + ":9090", ServerUrlUtil.getLocalServerUrl());
            assertEquals("http://127.0.0.1:9090", ServerUrlUtil.getLoopbackServerUrl());
            assertEquals("https://" + ServerUrlUtil.getPublishedServerHost() + ":8443", ServerUrlUtil.getLocalSecureServerUrl());
            assertEquals("https://127.0.0.1:8443", ServerUrlUtil.getLoopbackSecureServerUrl());
        }
    }

    @Test
    void secureServerUrl_usesConfiguredHttpsPortWhenEnabled() {
        try (MockedStatic<ConfigurationService> mockedService = mockStatic(ConfigurationService.class)) {
            ConfigurationService service = mock(ConfigurationService.class);
            Configuration config = new Configuration();
            config.setHttpsServerEnabled(true);
            config.setHttpsServerPort("9443");
            when(service.read()).thenReturn(config);
            mockedService.when(ConfigurationService::getInstance).thenReturn(service);

            assertTrue(ServerUrlUtil.isHttpsServerEnabled());
            assertEquals("https://" + ServerUrlUtil.getPublishedServerHost() + ":9443", ServerUrlUtil.getLocalSecureServerUrl());
            assertEquals("https://127.0.0.1:9443", ServerUrlUtil.getLoopbackSecureServerUrl());
        }
    }

    @Test
    void getLocalServerUrl_fallsBackWhenConfigurationFails() {
        try (MockedStatic<ConfigurationService> mockedService = mockStatic(ConfigurationService.class)) {
            ConfigurationService service = mock(ConfigurationService.class);
            when(service.read()).thenThrow(new IllegalStateException("db unavailable"));
            mockedService.when(ConfigurationService::getInstance).thenReturn(service);

            assertEquals("http://" + ServerUrlUtil.getPublishedServerHost() + ":8888", ServerUrlUtil.getLocalServerUrl());
            assertEquals("http://127.0.0.1:8888", ServerUrlUtil.getLoopbackServerUrl());
            assertEquals("https://" + ServerUrlUtil.getPublishedServerHost() + ":8443", ServerUrlUtil.getLocalSecureServerUrl());
            assertEquals("https://127.0.0.1:8443", ServerUrlUtil.getLoopbackSecureServerUrl());
        }
    }

    @Test
    void serverBindAddresses_includePublishedHostAndLoopbackOnly() {
        assertEquals("127.0.0.1", ServerUrlUtil.getPublishedServerHost());
        assertEquals(java.util.List.of("127.0.0.1"), ServerUrlUtil.getServerBindAddresses());
        assertTrue(ServerUrlUtil.getServerBindAddresses().contains(ServerUrlUtil.getPublishedServerHost()));
        assertTrue(ServerUrlUtil.isLocalServerHost(ServerUrlUtil.getPublishedServerHost()));
        assertFalse(ServerUrlUtil.isLocalServerHost("203.0.113.10"));
        assertFalse(ServerUrlUtil.getServerBindAddresses().contains("0.0.0.0"));
    }

    @Test
    void httpBindRemainsLoopbackWhenLanAccessIsEnabled() {
        when(lanSettings.isEnabled()).thenReturn(true);

        assertEquals(java.util.List.of("127.0.0.1"), ServerUrlUtil.getHttpServerBindAddresses());
        assertTrue(ServerUrlUtil.getServerBindAddresses().contains("127.0.0.1"));
        assertTrue(ServerUrlUtil.getServerBindAddresses().stream().allMatch(address -> {
            try {
                java.net.InetAddress parsed = java.net.InetAddress.getByName(address);
                return parsed.isLoopbackAddress() || parsed.isSiteLocalAddress();
            } catch (java.net.UnknownHostException error) {
                return false;
            }
        }));
    }

    @Test
    void httpBindUsesLanAddressesOnlyWhenInsecureHttpIsExplicitlyEnabled() {
        assertEquals(java.util.List.of("127.0.0.1"), ServerUrlUtil.getHttpServerBindAddresses());

        when(lanSettings.isInsecureHttpEnabled()).thenReturn(true);

        assertEquals(java.util.List.of("127.0.0.1"), ServerUrlUtil.getServerBindAddresses());
        assertTrue(ServerUrlUtil.getServerBindAddresses().contains("127.0.0.1"));
        assertTrue(ServerUrlUtil.getHttpServerBindAddresses().stream().allMatch(address -> {
            try {
                java.net.InetAddress parsed = java.net.InetAddress.getByName(address);
                return parsed.isLoopbackAddress() || parsed.isSiteLocalAddress();
            } catch (java.net.UnknownHostException error) {
                return false;
            }
        }));
    }

    @Test
    void serverReflectionFacade_invokesRuntimeModule() throws Exception {
        assertFalse(ServerUrlUtil.isServerRunning());

        ServerUrlUtil.installServerShutdownHook();
        ServerUrlUtil.startServer();
        ServerUrlUtil.startServerChecked();

        assertTrue(UIptvServer.running);
        assertTrue(ServerUrlUtil.isServerRunning());
        assertTrue(ServerUrlUtil.ensureServerStarted());
        UIptvServer.ensureStartedResult = false;
        assertFalse(ServerUrlUtil.ensureServerStarted());
        UIptvServer.ensureStartedResult = true;
        assertTrue(ServerUrlUtil.ensureServerForWebPlayback());

        ServerUrlUtil.stopServer();

        assertFalse(UIptvServer.running);
        assertEquals(2, UIptvServer.startCalls);
        assertEquals(3, UIptvServer.ensureStartedCalls);
        assertEquals(1, UIptvServer.stopCalls);
    }

    @Test
    void serverReflectionFacade_wrapsCheckedStartFailures() {
        UIptvServer.startFailure = new IOException("bind failed");

        UncheckedIOException thrown = assertThrows(UncheckedIOException.class, ServerUrlUtil::startServer);

        assertEquals("Unable to start local web server", thrown.getMessage());
        assertEquals("bind failed", thrown.getCause().getMessage());
        assertThrows(IOException.class, ServerUrlUtil::startServerChecked);
    }

    @Test
    void serverReflectionFacade_handlesEnsureFailureAndUncheckedRuntimeFailure() {
        UIptvServer.ensureFailure = new IOException("port busy");

        assertFalse(ServerUrlUtil.ensureServerForWebPlayback());
        assertThrows(IOException.class, ServerUrlUtil::ensureServerStarted);

        UIptvServer.ensureFailure = null;
        UIptvServer.runtimeFailure = new IllegalStateException("bad state");
        IllegalStateException thrown = assertThrows(IllegalStateException.class, ServerUrlUtil::ensureServerStarted);
        assertEquals("bad state", thrown.getMessage());
        assertFalse(ServerUrlUtil.isServerRunning());
        ServerUrlUtil.stopServer();
    }

    @Test
    void serverReflectionFacade_wrapsUnexpectedInvocationCauses() {
        UIptvServer.errorFailure = new AssertionError("boom");

        IOException checked = assertThrows(IOException.class, ServerUrlUtil::startServerChecked);
        assertEquals("Unable to invoke local web server method 'start'", checked.getMessage());
        assertInstanceOf(AssertionError.class, checked.getCause());

        IllegalStateException unchecked = assertThrows(IllegalStateException.class,
                () -> invokePrivate("invokeServerBooleanUnchecked", "isRunning"));
        assertEquals("Unable to invoke local web server method 'isRunning'", unchecked.getMessage());
    }

    private Object invokePrivate(String methodName, String argument) throws Exception {
        Method method = ServerUrlUtil.class.getDeclaredMethod(methodName, String.class);
        method.setAccessible(true);
        try {
            return method.invoke(null, argument);
        } catch (InvocationTargetException e) {
            Throwable cause = e.getCause();
            if (cause instanceof Exception exception) {
                throw exception;
            }
            throw e;
        }
    }
}
