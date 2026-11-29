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
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.URI
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException

class AndroidRemoteSyncClient : RemoteSyncClient {
    override suspend fun health(baseUrl: String): Boolean {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val json = withContext(Dispatchers.IO) { executeJson("$safeBaseUrl/remote-sync/health", "GET") }
        if (!json.optString("status").equals("ok", ignoreCase = true)) {
            throw IOException("Remote sync server did not respond with OK status.")
        }
        return true
    }

    override suspend fun request(baseUrl: String, request: RemoteSyncRequest): RemoteSyncSessionState {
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
            executeJson("$safeBaseUrl/remote-sync/request", "POST", body).toSessionState()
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
            executeJson("$safeBaseUrl/remote-sync/complete", "POST", body, transferSecret)
        }
    }

    suspend fun openKeepAlive(baseUrl: String, sessionId: String, transferSecret: String): AutoCloseable = withContext(Dispatchers.IO) {
        val safeBaseUrl = validateRemoteSyncBaseUrl(baseUrl)
        val client = OkHttpClient.Builder().build()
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

    private fun executeJson(url: String, method: String, body: String? = null, sessionSecret: String? = null): JSONObject {
        val response = executeBytes(url, method, body, sessionSecret).toString(Charsets.UTF_8)
        return if (response.isBlank()) JSONObject() else JSONObject(response)
    }

    private fun executeBytes(url: String, method: String, body: String? = null, sessionSecret: String? = null): ByteArray {
        var connection: HttpURLConnection? = null
        try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                requestMethod = method
                connectTimeout = 10_000
                readTimeout = 120_000
                if (sessionSecret != null) setRequestProperty(REMOTE_SYNC_SESSION_SECRET_HEADER, sessionSecret)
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
                val message = bytes.toString(Charsets.UTF_8).ifBlank { "Remote sync request failed with status $status." }
                throw IOException(message)
            }
            return bytes
        } catch (ex: UnknownHostException) {
            throw IOException("Cannot resolve desktop sync host ${url.endpointLabel()}. Use localhost with adb reverse, 10.0.2.2 on the emulator, or the desktop LAN IP.", ex)
        } catch (ex: ConnectException) {
            throw IOException("Cannot connect to desktop sync server at ${url.endpointLabel()}. Check that the listener is running and the emulator port mapping is active.", ex)
        } catch (ex: SSLException) {
            throw IOException("Could not establish HTTPS with desktop sync server at ${url.endpointLabel()}. Check that the desktop HTTPS listener is enabled and the HTTPS port is selected.", ex)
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
            throw IOException("Could not establish HTTPS with desktop sync server at ${url.endpointLabel()}. Check that the desktop HTTPS listener is enabled and the HTTPS port is selected.", ex)
        } catch (ex: SocketTimeoutException) {
            throw IOException("Timed out connecting to desktop sync server at ${url.endpointLabel()}. Check the host, port, and desktop firewall.", ex)
        } finally {
            connection?.disconnect()
        }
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
