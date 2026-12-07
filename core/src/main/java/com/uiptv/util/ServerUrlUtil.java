package com.uiptv.util;

import com.uiptv.db.DatabaseAccessException;
import com.uiptv.model.Configuration;
import com.uiptv.service.ConfigurationService;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;

public class ServerUrlUtil {
    public static final String DEFAULT_HTTP_SERVER_PORT = "8888";
    public static final String DEFAULT_HTTPS_SERVER_PORT = "8443";
    private static final String SERVER_RUNTIME_CLASS = "com.uiptv.server.UIptvServer";
    private static final String LOOPBACK_BROWSER_HOST = "127.0.0.1";

    private ServerUrlUtil() {
    }

    public static String getLocalServerUrl() {
        return "http://" + getPublishedServerHost() + ":" + getConfiguredServerPort();
    }

    public static String getLocalSecureServerUrl() {
        return "https://" + getPublishedServerHost() + ":" + getConfiguredHttpsServerPort();
    }

    /**
     * Browsers treat loopback HTTP as a secure context, which is required for EME/DRM playback.
     */
    public static String getLoopbackServerUrl() {
        return "http://" + LOOPBACK_BROWSER_HOST + ":" + getConfiguredServerPort();
    }

    public static String getLoopbackSecureServerUrl() {
        return "https://" + LOOPBACK_BROWSER_HOST + ":" + getConfiguredHttpsServerPort();
    }

    public static List<String> getLanSecureServerUrls() {
        String port = getConfiguredHttpsServerPort();
        return getServerBindAddresses().stream()
                .filter(address -> !LOOPBACK_BROWSER_HOST.equals(address))
                .map(address -> "https://" + address + ":" + port)
                .toList();
    }

    public static String getConfiguredServerPort() {
        return configuredPort(DEFAULT_HTTP_SERVER_PORT, false);
    }

    public static String getConfiguredHttpsServerPort() {
        return configuredPort(DEFAULT_HTTPS_SERVER_PORT, true);
    }

    public static boolean isHttpsServerEnabled() {
        if (LanAccessSettings.getInstance().isEnabled()) {
            return true;
        }
        try {
            Configuration configuration = readConfiguration();
            return configuration != null && configuration.isHttpsServerEnabled();
        } catch (DatabaseAccessException | IllegalStateException _) {
            return false;
        }
    }

    private static String configuredPort(String defaultPort, boolean https) {
        String port = defaultPort;
        try {
            Configuration config = readConfiguration();
            if (config != null) {
                String configured = https ? config.getHttpsServerPort() : config.getServerPort();
                if (configured != null && !configured.trim().isEmpty()) {
                    port = configured.trim();
                }
            }
        } catch (DatabaseAccessException | IllegalStateException _) {
            // Fall back to the default local server port when configuration cannot be read.
        }
        return port;
    }

    private static Configuration readConfiguration() {
        ConfigurationService service = ConfigurationService.getInstance();
        return service == null ? null : service.read();
    }

    public static String getPublishedServerHost() {
        return LOOPBACK_BROWSER_HOST;
    }

    /** HTTPS bind addresses; LAN addresses are added only when LAN HTTPS is enabled. */
    public static List<String> getServerBindAddresses() {
        if (!LanAccessSettings.getInstance().isEnabled()) {
            return List.of(LOOPBACK_BROWSER_HOST);
        }
        return getLoopbackAndLanBindAddresses();
    }

    /** Addresses accepted by Host validation for either explicitly enabled LAN listener. */
    public static List<String> getAllowedLocalServerHosts() {
        if (LanAccessSettings.getInstance().isInsecureHttpEnabled()) {
            return getLoopbackAndLanBindAddresses();
        }
        return getServerBindAddresses();
    }

    private static List<String> getLoopbackAndLanBindAddresses() {
        List<String> addresses = new ArrayList<>();
        addresses.add(LOOPBACK_BROWSER_HOST);
        try {
            Enumeration<NetworkInterface> interfaces = NetworkInterface.getNetworkInterfaces();
            while (interfaces != null && interfaces.hasMoreElements()) {
                NetworkInterface networkInterface = interfaces.nextElement();
                if (!networkInterface.isUp() || networkInterface.isLoopback() || networkInterface.isVirtual()) {
                    continue;
                }
                Enumeration<InetAddress> interfaceAddresses = networkInterface.getInetAddresses();
                while (interfaceAddresses.hasMoreElements()) {
                    InetAddress address = interfaceAddresses.nextElement();
                    if (address instanceof Inet4Address && address.isSiteLocalAddress()
                            && !address.isLoopbackAddress() && !address.isLinkLocalAddress()) {
                        String host = address.getHostAddress();
                        if (!addresses.contains(host)) {
                            addresses.add(host);
                        }
                    }
                }
            }
        } catch (IOException _) {
            // Keep the loopback listener available if interface enumeration fails.
        }
        return List.copyOf(addresses);
    }

    /** Cleartext HTTP stays loopback-only unless its explicit insecure LAN option is enabled. */
    public static List<String> getHttpServerBindAddresses() {
        if (!LanAccessSettings.getInstance().isInsecureHttpEnabled()) {
            return List.of(LOOPBACK_BROWSER_HOST);
        }
        return getLoopbackAndLanBindAddresses();
    }

    public static boolean isLanAccessEnabled() {
        return LanAccessSettings.getInstance().isEnabled();
    }

    public static String getHttpsCertificateFingerprint() throws IOException {
        try {
            Object result = resolveServerMethod("getHttpsCertificateFingerprint").invoke(null);
            if (result instanceof String fingerprint && !fingerprint.isBlank()) {
                return fingerprint;
            }
            throw new IOException("The local HTTPS certificate fingerprint is unavailable.");
        } catch (InvocationTargetException error) {
            Throwable cause = error.getTargetException();
            if (cause instanceof IOException ioException) {
                throw ioException;
            }
            throw new IOException("Unable to read the local HTTPS certificate fingerprint", cause);
        } catch (ReflectiveOperationException error) {
            throw new IOException("Unable to access the local HTTPS certificate fingerprint", error);
        }
    }

    public static boolean isLocalServerHost(String host) {
        if (host == null || host.trim().isEmpty()) {
            return false;
        }
        String normalized = host.trim().toLowerCase(Locale.ROOT);
        for (String bindAddress : getAllowedLocalServerHosts()) {
            if (bindAddress.equalsIgnoreCase(normalized)) {
                return true;
            }
        }
        InetAddress loopback = InetAddress.getLoopbackAddress();
        if (loopback.getHostName().equalsIgnoreCase(normalized)
                || loopback.getHostAddress().equalsIgnoreCase(normalized)) {
            return true;
        }
        return isLiteralLoopbackAddress(normalized);
    }

    private static boolean isLiteralLoopbackAddress(String host) {
        if (!host.contains(":")) {
            return false;
        }
        try {
            return InetAddress.getByName(host).isLoopbackAddress();
        } catch (Exception _) {
            return false;
        }
    }

    public static void installServerShutdownHook() {
        Runtime.getRuntime().addShutdownHook(new Thread(ServerUrlUtil::stopServer));
    }

    public static void startServer() {
        try {
            startServerChecked();
        } catch (IOException e) {
            throw new UncheckedIOException("Unable to start local web server", e);
        }
    }

    public static void startServerChecked() throws IOException {
        invokeServerVoid("start");
    }

    public static boolean ensureServerStarted() throws IOException {
        return invokeServerBoolean("ensureStarted");
    }

    public static boolean isServerRunning() {
        try {
            return invokeServerBooleanUnchecked("isRunning");
        } catch (IllegalStateException _) {
            return false;
        }
    }

    public static void stopServer() {
        try {
            invokeServerVoidUnchecked("stop");
        } catch (IllegalStateException _) {
            // The API server module may be absent in headless/core-only contexts.
        }
    }

    public static boolean ensureServerForWebPlayback() {
        try {
            ensureServerStarted();
            return true;
        } catch (IOException e) {
            AppLog.addErrorLog(ServerUrlUtil.class, "Unable to start local web server for playback: " + e.getMessage());
            return false;
        }
    }

    private static boolean invokeServerBoolean(String methodName) throws IOException {
        try {
            Method method = resolveServerMethod(methodName);
            Object result = method.invoke(null);
            return result instanceof Boolean booleanResult && booleanResult;
        } catch (InvocationTargetException e) {
            throw rethrowServerInvocation(e, methodName);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Local web server module is not available", e);
        }
    }

    private static boolean invokeServerBooleanUnchecked(String methodName) {
        try {
            Method method = resolveServerMethod(methodName);
            Object result = method.invoke(null);
            return result instanceof Boolean booleanResult && booleanResult;
        } catch (InvocationTargetException e) {
            throw new IllegalStateException("Unable to invoke local web server method '" + methodName + "'", e.getTargetException());
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Local web server module is not available", e);
        }
    }

    private static void invokeServerVoid(String methodName) throws IOException {
        try {
            resolveServerMethod(methodName).invoke(null);
        } catch (InvocationTargetException e) {
            throw rethrowServerInvocation(e, methodName);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Local web server module is not available", e);
        }
    }

    private static void invokeServerVoidUnchecked(String methodName) {
        try {
            resolveServerMethod(methodName).invoke(null);
        } catch (InvocationTargetException e) {
            throw new IllegalStateException("Unable to invoke local web server method '" + methodName + "'", e.getTargetException());
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Local web server module is not available", e);
        }
    }

    private static Method resolveServerMethod(String methodName) throws ReflectiveOperationException {
        Class<?> serverClass = Class.forName(SERVER_RUNTIME_CLASS);
        return serverClass.getMethod(methodName);
    }

    private static IOException rethrowServerInvocation(InvocationTargetException e, String methodName) throws IOException {
        Throwable cause = e.getTargetException();
        if (cause instanceof IOException ioException) {
            throw ioException;
        }
        if (cause instanceof RuntimeException runtimeException) {
            throw runtimeException;
        }
        throw new IOException("Unable to invoke local web server method '" + methodName + "'", cause);
    }
}
