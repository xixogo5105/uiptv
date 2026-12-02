package com.uiptv.mobile.shared.sync

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.io.IOException
import java.io.File
import java.net.InetSocketAddress
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.URI
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.net.URL
import java.util.Base64
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.SSLSocket
import javax.net.ssl.X509TrustManager

class AndroidRemoteSyncClient : RemoteSyncClient {
    private val trustedCertificateFingerprints = ConcurrentHashMap<String, String>()

    fun setTrustedCertificateFingerprint(baseUrl: String, fingerprint: String?) {
        val endpoint = certificateEndpointKey(validateRemoteSyncBaseUrl(baseUrl))
        normalizeFingerprint(fingerprint.orEmpty()).takeIf { it.isNotEmpty() }?.let {
            trustedCertificateFingerprints[endpoint] = it
        } ?: trustedCertificateFingerprints.remove(endpoint)
    }

    override suspend fun health(baseUrl: String): Boolean = health(baseUrl, "")

    override suspend fun health(baseUrl: String, lanAccessKey: String): Boolean {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val json = withContext(Dispatchers.IO) {
            executeJson("$safeBaseUrl/remote-sync/health", "GET", lanAccessKey = lanAccessKey)
        }
        if (!json.optString("status").equals("ok", ignoreCase = true)) {
            throw IOException("Remote sync server did not respond with OK status.")
        }
        return true
    }

    override suspend fun request(baseUrl: String, request: RemoteSyncRequest): RemoteSyncSessionState =
        request(baseUrl, request, "")

    override suspend fun request(
        baseUrl: String,
        request: RemoteSyncRequest,
        lanAccessKey: String
    ): RemoteSyncSessionState {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val body = JSONObject()
            .put("direction", request.direction.name)
            .put("verificationCode", request.verificationCode)
            .put("requesterName", request.requesterName)
            .put("syncConfiguration", request.options.syncConfiguration)
            .put("syncExternalPlayerPaths", request.options.syncExternalPlayerPaths)
            .put("configurationProfile", request.options.configurationProfile.name)
            .put("archiveTransfer", request.options.archiveTransfer)
            .put("encryptedTransfer", request.options.encryptedTransfer)
            .toString()
        return withContext(Dispatchers.IO) {
            executeJson("$safeBaseUrl/remote-sync/request", "POST", body, lanAccessKey = lanAccessKey).toSessionState()
        }
    }

    override suspend fun status(baseUrl: String, sessionId: String, transferSecret: String): RemoteSyncSessionState =
        withContext(Dispatchers.IO) {
            val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
            executeJson("$safeBaseUrl/remote-sync/status?sessionId=${sessionId.urlQueryValue()}", "GET", sessionSecret = transferSecret).toSessionState()
        }

    override suspend fun download(baseUrl: String, sessionId: String, transferSecret: String): ByteArray =
        withContext(Dispatchers.IO) {
            val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
            executeBytes("$safeBaseUrl/remote-sync/download?sessionId=${sessionId.urlQueryValue()}", "GET", sessionSecret = transferSecret)
        }

    suspend fun downloadToFile(baseUrl: String, sessionId: String, transferSecret: String, destination: File): Long =
        withContext(Dispatchers.IO) {
            val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
            executeToFile("$safeBaseUrl/remote-sync/download?sessionId=${sessionId.urlQueryValue()}", transferSecret, destination)
        }

    override suspend fun complete(baseUrl: String, sessionId: String, transferSecret: String, success: Boolean, message: String) {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val body = JSONObject()
            .put("sessionId", sessionId)
            .put("success", success)
            .put("message", message)
            .toString()
        withContext(Dispatchers.IO) {
            executeJson(buildRemoteSyncCompleteUrl(safeBaseUrl, sessionId), "POST", body, sessionSecret = transferSecret)
        }
    }

    suspend fun openKeepAlive(baseUrl: String, sessionId: String, transferSecret: String): AutoCloseable = withContext(Dispatchers.IO) {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val builder = OkHttpClient.Builder()
        trustedFingerprint(safeBaseUrl)?.let { fingerprint ->
            val trustManager = pinnedTrustManager(fingerprint)
            builder.sslSocketFactory(pinnedSslContext(trustManager).socketFactory, trustManager)
        }
        val client = builder.build()
        val websocketBase = when {
            safeBaseUrl.startsWith("https://", ignoreCase = true) -> "wss://${safeBaseUrl.substringAfter("://")}"
            else -> "ws://${safeBaseUrl.substringAfter("://")}"
        }
        val url = "$websocketBase/remote-sync/keepalive?sessionId=" +
                java.net.URLEncoder.encode(sessionId, Charsets.UTF_8.name())
        val opened = CountDownLatch(1)
        val failure = java.util.concurrent.atomic.AtomicReference<Throwable?>()
        val socket = client.newWebSocket(Request.Builder().url(url).header(REMOTE_SYNC_SESSION_SECRET_HEADER, transferSecret).build(), object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                opened.countDown()
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                failure.set(t)
                opened.countDown()
            }
        })
        if (!opened.await(10, TimeUnit.SECONDS)) {
            socket.cancel()
            client.dispatcher.executorService.shutdownNow()
            throw IOException("Timed out opening remote sync keep-alive with the host.")
        }
        failure.get()?.let { error ->
            client.dispatcher.executorService.shutdownNow()
            throw IOException("Could not open remote sync keep-alive with the host: ${error.message}", error)
        }
        AutoCloseable {
            socket.close(1000, "Sync finished")
            client.dispatcher.executorService.shutdown()
            client.connectionPool.evictAll()
        }
    }

    private fun executeJson(
        url: String,
        method: String,
        body: String? = null,
        sessionSecret: String? = null,
        lanAccessKey: String? = null
    ): JSONObject {
        val response = executeBytes(url, method, body, sessionSecret, lanAccessKey).toString(Charsets.UTF_8)
        return if (response.isBlank()) JSONObject() else JSONObject(response)
    }

    private fun executeBytes(
        url: String,
        method: String,
        body: String? = null,
        sessionSecret: String? = null,
        lanAccessKey: String? = null
    ): ByteArray {
        var connection: HttpURLConnection? = null
        try {
            if (!lanAccessKey.isNullOrBlank() && !URL(url).protocol.equals("https", ignoreCase = true)) {
                throw IOException("LAN access keys are sent only over HTTPS. Enable secure connection for desktop sync.")
            }
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                requestMethod = method
                connectTimeout = 10_000
                readTimeout = 120_000
                if (sessionSecret != null) setRequestProperty(REMOTE_SYNC_SESSION_SECRET_HEADER, sessionSecret)
                if (this is HttpsURLConnection) configurePinnedCertificate(this, url)
                lanAccessKey?.trim()?.takeIf { it.isNotEmpty() }?.let { key ->
                    val credentials = Base64.getEncoder().encodeToString("uiptv:$key".toByteArray(Charsets.UTF_8))
                    setRequestProperty("Authorization", "Basic $credentials")
                }
                if (body != null) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
                }
            }

            val status = connection.responseCode
            val stream = if (status >= 300) connection.errorStream else connection.inputStream
            val bytes = stream?.use { it.readBytes() } ?: ByteArray(0)
            if (status >= 300) {
                val authenticationChallenge = connection.getHeaderField("WWW-Authenticate").orEmpty()
                if (status == HttpURLConnection.HTTP_UNAUTHORIZED &&
                    authenticationChallenge.contains("realm=\"UIPTV LAN\"", ignoreCase = true)
                ) {
                    throw IOException("The desktop server requires a valid LAN access key. Enter it in Desktop sync settings.")
                }
                val message = bytes.toString(Charsets.UTF_8).ifBlank { "Remote sync request failed with status $status." }
                throw IOException(message)
            }
            return bytes
        } catch (ex: UnknownHostException) {
            throw IOException("Cannot resolve desktop sync host ${url.endpointLabel()}. Use localhost with adb reverse, 10.0.2.2 on the emulator, or the desktop LAN IP.", ex)
        } catch (ex: ConnectException) {
            throw IOException("Cannot connect to desktop sync server at ${url.endpointLabel()}. Check that the listener is running and the emulator port mapping is active.", ex)
        } catch (ex: SSLException) {
            throw sslFailure(url, ex)
        } catch (ex: SocketTimeoutException) {
            throw IOException("Timed out connecting to desktop sync server at ${url.endpointLabel()}. Check the host, port, and desktop firewall.", ex)
        } finally {
            connection?.disconnect()
        }
    }

    private fun executeToFile(url: String, sessionSecret: String, destination: File): Long {
        var connection: HttpURLConnection? = null
        try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 120_000
                setRequestProperty(REMOTE_SYNC_SESSION_SECRET_HEADER, sessionSecret)
                if (this is HttpsURLConnection) configurePinnedCertificate(this, url)
            }

            val status = connection.responseCode
            if (status >= 300) {
                val message = connection.errorStream
                    ?.use { it.readBytes().toString(Charsets.UTF_8) }
                    ?.ifBlank { null }
                    ?: "Remote sync request failed with status $status."
                throw IOException(message)
            }

            destination.outputStream().use { output ->
                connection.inputStream.use { input ->
                    return input.copyTo(output, bufferSize = 64 * 1024)
                }
            }
        } catch (ex: UnknownHostException) {
            throw IOException("Cannot resolve desktop sync host ${url.endpointLabel()}. Use localhost with adb reverse, 10.0.2.2 on the emulator, or the desktop LAN IP.", ex)
        } catch (ex: ConnectException) {
            throw IOException("Cannot connect to desktop sync server at ${url.endpointLabel()}. Check that the listener is running and the emulator port mapping is active.", ex)
        } catch (ex: SSLException) {
            throw sslFailure(url, ex)
        } catch (ex: SocketTimeoutException) {
            throw IOException("Timed out connecting to desktop sync server at ${url.endpointLabel()}. Check the host, port, and desktop firewall.", ex)
        } finally {
            connection?.disconnect()
        }
    }

    private fun configurePinnedCertificate(connection: HttpsURLConnection, url: String) {
        val fingerprint = trustedFingerprint(url) ?: return
        val trustManager = pinnedTrustManager(fingerprint)
        connection.sslSocketFactory = pinnedSslContext(trustManager).socketFactory
    }

    private fun trustedFingerprint(url: String): String? =
        trustedCertificateFingerprints[certificateEndpointKey(url)]

    private fun sslFailure(url: String, cause: SSLException): Exception {
        val currentFingerprint = trustedFingerprint(url)
        val offeredFingerprint = runCatching { captureCertificateFingerprint(url) }.getOrNull()
        if (offeredFingerprint != null && normalizeFingerprint(offeredFingerprint) != currentFingerprint) {
            return RemoteSyncCertificateTrustRequiredException(
                baseUrl = url.substringBefore("/remote-sync/"),
                fingerprint = offeredFingerprint,
                certificateChanged = currentFingerprint != null
            )
        }
        return IOException(
            "Could not establish HTTPS with desktop sync server at ${url.endpointLabel()}. Check the desktop HTTPS listener, selected port, and certificate.",
            cause
        )
    }

    private fun captureCertificateFingerprint(url: String): String {
        val endpoint = URL(url)
        require(endpoint.protocol.equals("https", ignoreCase = true))
        val trustManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }
        val socket = pinnedSslContext(trustManager).socketFactory.createSocket() as SSLSocket
        socket.use {
            val port = endpoint.port.takeIf { it > 0 } ?: 443
            val host = endpoint.host.removePrefix("[").removeSuffix("]")
            it.connect(InetSocketAddress(host, port), 10_000)
            it.soTimeout = 10_000
            it.startHandshake()
            val session = it.session
            if (!HttpsURLConnection.getDefaultHostnameVerifier().verify(endpoint.host, session)) {
                throw CertificateException("The certificate does not match the desktop host.")
            }
            val certificate = session.peerCertificates.firstOrNull() as? X509Certificate
                ?: throw CertificateException("The desktop did not present an X.509 certificate.")
            certificate.checkValidity()
            return certificateFingerprint(certificate)
        }
    }

    private fun pinnedTrustManager(fingerprint: String): X509TrustManager = object : X509TrustManager {
        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit

        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
            val certificate = chain?.firstOrNull()
                ?: throw CertificateException("The desktop did not present an X.509 certificate.")
            certificate.checkValidity()
            if (normalizeFingerprint(certificateFingerprint(certificate)) != fingerprint) {
                throw CertificateException("The desktop HTTPS certificate fingerprint changed.")
            }
        }

        override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
    }

    private fun pinnedSslContext(trustManager: X509TrustManager): SSLContext =
        SSLContext.getInstance("TLS").apply { init(null, arrayOf(trustManager), null) }

    private fun certificateFingerprint(certificate: X509Certificate): String =
        MessageDigest.getInstance("SHA-256").digest(certificate.encoded)
            .joinToString(":") { byte -> "%02X".format(byte.toInt() and 0xff) }

    private fun normalizeFingerprint(value: String): String =
        value.filter(Char::isLetterOrDigit).uppercase()

    private fun certificateEndpointKey(value: String): String {
        val endpoint = URL(value)
        val port = endpoint.port.takeIf { it > 0 } ?: endpoint.defaultPort
        return "${endpoint.protocol.lowercase()}://${endpoint.host.lowercase()}:$port"
    }

    private fun JSONObject.toSessionState(): RemoteSyncSessionState =
        RemoteSyncSessionState(
            sessionId = optString("sessionId"),
            direction = optEnum("direction", RemoteSyncDirection.IMPORT_FROM_REMOTE),
            status = optEnum("status", RemoteSyncStatus.FAILED),
            verificationCode = "",
            requesterName = optString("requesterName"),
            requesterAddress = optString("requesterAddress"),
            options = RemoteSyncOptions(
                syncConfiguration = optBoolean("syncConfiguration", false),
                syncExternalPlayerPaths = optBoolean("syncExternalPlayerPaths", false),
                configurationProfile = optEnum("configurationProfile", ConfigurationSyncProfile.DESKTOP_FULL),
                archiveTransfer = optBoolean("archiveTransfer", false),
                encryptedTransfer = optBoolean("encryptedTransfer", false)
            ),
            message = optString("message")
        )

    private inline fun <reified T : Enum<T>> JSONObject.optEnum(name: String, defaultValue: T): T =
        optString(name)
            .takeIf { it.isNotBlank() }
            ?.let { runCatching { enumValueOf<T>(it) }.getOrNull() }
            ?: defaultValue

    private fun String.urlQueryValue(): String =
        java.net.URLEncoder.encode(this, Charsets.UTF_8.name())

    private fun String.endpointLabel(): String =
        runCatching {
            val parsed = URL(this)
            val port = parsed.port.takeIf { it > 0 } ?: parsed.defaultPort
            "${parsed.host}:$port"
        }.getOrElse { this }

}

internal fun buildRemoteSyncCompleteUrl(baseUrl: String, sessionId: String): String {
    val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
    val encodedSessionId = java.net.URLEncoder.encode(sessionId, Charsets.UTF_8.name())
    return "$safeBaseUrl/remote-sync/complete?sessionId=$encodedSessionId"
}

internal fun validateRemoteSyncBaseUrl(baseUrl: String): String {
    val input = baseUrl.trim().trimEnd('/')
    val uri = runCatching { URI(input) }.getOrElse { throw IOException("Remote sync host URL is invalid.") }
    if (uri.host.isNullOrBlank() || uri.userInfo != null || uri.rawQuery != null || uri.rawFragment != null
        || !uri.rawPath.isNullOrEmpty() && uri.rawPath != "/") {
        throw IOException("Remote sync host URL is invalid.")
    }
    if (uri.scheme.equals("https", ignoreCase = true)) return uri.scheme.lowercase() + ":" + input.substringAfter(':')
    val host = uri.host.removePrefix("[").removeSuffix("]")
    val isLoopback = host.equals("localhost", ignoreCase = true)
            || host.matches(Regex("[0-9.]+|[0-9A-Fa-f:]+")) && runCatching { java.net.InetAddress.getByName(host).isLoopbackAddress }.getOrDefault(false)
    if (uri.scheme.equals("http", ignoreCase = true) && isLoopback) return uri.scheme.lowercase() + ":" + input.substringAfter(':')
    throw IOException("Remote sync requires HTTPS for non-loopback hosts.")
}
