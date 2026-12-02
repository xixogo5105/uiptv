package com.uiptv.mobile.shared.sync

import com.sun.net.httpserver.HttpServer
import kotlinx.coroutines.runBlocking
import java.io.IOException
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicReference
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AndroidRemoteSyncClientTest {
    @Test
    fun blankLanKeyDoesNotSendAuthorizationHeader() = runBlocking {
        val authorization = AtomicReference<String?>(null)
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/remote-sync/health") { exchange ->
            authorization.set(exchange.requestHeaders.getFirst("Authorization"))
            exchange.sendResponseHeaders(401, -1)
            exchange.close()
        }
        server.start()

        try {
            val error = assertFailsWith<IOException> {
                AndroidRemoteSyncClient().health("http://127.0.0.1:${server.address.port}", "")
            }

            assertEquals("Remote sync request failed with status 401.", error.message)
            assertEquals(null, authorization.get())
        } finally {
            server.stop(0)
        }
    }

    @Test
    fun reportsLanKeyErrorOnlyWhenDesktopIssuesLanAuthenticationChallenge() = runBlocking {
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/remote-sync/health") { exchange ->
            exchange.responseHeaders.add("WWW-Authenticate", "Basic realm=\"UIPTV LAN\", charset=\"UTF-8\"")
            exchange.sendResponseHeaders(401, -1)
            exchange.close()
        }
        server.start()

        try {
            val error = assertFailsWith<IOException> {
                AndroidRemoteSyncClient().health("http://127.0.0.1:${server.address.port}", "")
            }

            assertEquals(
                "The desktop server requires a valid LAN access key. Enter it in Desktop sync settings.",
                error.message
            )
        } finally {
            server.stop(0)
        }
    }

    @Test
    fun doesNotReportSessionAuthenticationFailureAsLanKeyFailure() = runBlocking {
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/remote-sync/status") { exchange ->
            exchange.sendResponseHeaders(401, -1)
            exchange.close()
        }
        server.start()

        try {
            val error = assertFailsWith<IOException> {
                AndroidRemoteSyncClient().status(
                    "http://127.0.0.1:${server.address.port}",
                    "session-id",
                    "transfer-secret"
                )
            }

            assertEquals("Remote sync request failed with status 401.", error.message)
        } finally {
            server.stop(0)
        }
    }

    @Test
    fun completeUrlIncludesSessionIdForServerAuthentication() {
        assertEquals(
            "http://127.0.0.1:8080/remote-sync/complete?sessionId=sync-session-42",
            buildRemoteSyncCompleteUrl("http://127.0.0.1:8080", "sync-session-42")
        )
    }
}
