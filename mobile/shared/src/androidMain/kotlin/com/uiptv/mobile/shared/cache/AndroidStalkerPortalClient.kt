package com.uiptv.mobile.shared.cache

import com.uiptv.mobile.shared.accounts.MobileAccount
import com.uiptv.mobile.shared.i18n.MobileMessages
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutionException
import java.util.concurrent.FutureTask

internal data class AndroidStalkerSession(
    val portalUrl: String,
    val token: String,
    val media: Boolean,
    val verifiedFallback: Boolean = false,
    val profileConfirmed: Boolean = false
)

internal class AndroidStalkerRefusal(key: String) : IOException(MobileMessages.text(key))
internal class AndroidStalkerSessionRejected : IOException("Stalker authorization failed.")
internal class AndroidStalkerHttpFailure(val status: Int) : IOException("Stalker request failed with status $status.")

internal object AndroidStalkerPortalClient {
    private val pending = ConcurrentHashMap<MobileAccount, FutureTask<AndroidStalkerSession>>()

    fun connect(
        account: MobileAccount, media: Boolean = false, timeoutMillis: Int = 60_000, verifyCatalogue: Boolean = false
    ): AndroidStalkerSession {
        val task = FutureTask { openSession(account, media, timeoutMillis, verifyCatalogue) }
        val existing = pending.putIfAbsent(account, task)
        try {
            if (existing == null) task.run()
            return (existing ?: task).get()
        } catch (error: ExecutionException) {
            throw error.cause ?: error
        } finally {
            if (existing == null) pending.remove(account, task)
        }
    }

    private fun openSession(account: MobileAccount, media: Boolean, timeout: Int, verifyCatalogue: Boolean): AndroidStalkerSession {
        val source = account.serverPortalUrl.ifBlank { account.url }
        val savedPhp = normalizedUri(account.serverPortalUrl)?.takeIf { it.rawPath.endsWith(".php", true) }
        val primary = savedPhp?.toString() ?: legacyEndpoint(source)
        val legacy = handshaken(account, primary, media, timeout, compatibility = false)
        if (legacy != null && !verifyCatalogue && (legacy.profileConfirmed || legacy.verifiedFallback)) return legacy
        if (legacy != null && catalogue(account, legacy, media, minOf(timeout, 5_000)) != null) return legacy

        val probeTimeout = minOf(timeout, 5_000)
        for (candidate in candidates(account.url.ifBlank { source }, primary)) {
            val unauthenticated = AndroidStalkerSession(candidate, "", media, verifiedFallback = true)
            val genres = catalogue(account, unauthenticated, media, probeTimeout)
            if (genres != null) return unauthenticated.copy(portalUrl = genres.endpoint)
            val session = handshaken(account, candidate, media, probeTimeout, compatibility = true) ?: continue
            val confirmed = catalogue(account, session, media, probeTimeout)
            if (confirmed != null) return session.copy(portalUrl = confirmed.endpoint, verifiedFallback = true)
        }
        if (legacy != null && !verifyCatalogue) return legacy
        throw IOException(MobileMessages.text("reloadHandshakeFailed"))
    }

    private fun handshaken(
        account: MobileAccount, endpoint: String, media: Boolean, timeout: Int, compatibility: Boolean
    ): AndroidStalkerSession? {
        val initial = AndroidStalkerSession(endpoint, "", media, verifiedFallback = compatibility)
        val handshake = probe(account, initial, handshakeParams, media, timeout) ?: return null
        refusal(handshake.body, allowLogin = false)
        if (handshake.status != 200) return null
        val json = portalObject(handshake.body) ?: return null
        val token = (json.optJSONObject("js") ?: json).optString("token")
        if (token.isBlank() || token.equals("null", true)) return null

        val session = initial.copy(portalUrl = handshake.endpoint, token = token)
        val profileParams = getProfileParams(account, media)
        val profile = probe(account, session, profileParams, media, timeout)
        if (profile != null && refusal(profile.body, allowLogin = true)) {
            val loggedIn = login(account, session, profileParams, media, timeout)
            val confirmed = catalogue(account, loggedIn, media, minOf(timeout, 5_000)) ?: return null
            return loggedIn.copy(portalUrl = confirmed.endpoint, verifiedFallback = true)
        }
        if (profile != null && (profile.status in listOf(401, 403) || isAuthorizationFailure(profile.body))) return null
        val profileRoot = profile?.body?.let(::portalObject)
        val profileData = profileRoot?.optJSONObject("js") ?: profileRoot?.takeUnless { it.has("js") }
        if (profile?.status == 200 && profileData?.isNull("error") == true) {
            return session.copy(portalUrl = profile.endpoint, profileConfirmed = true)
        }
        return if (compatibility) null else session
    }

    private fun login(
        account: MobileAccount, session: AndroidStalkerSession, profileParams: Map<String, String>,
        media: Boolean, timeout: Int
    ): AndroidStalkerSession {
        if (account.username.isBlank() || account.password.isBlank()) throw AndroidStalkerRefusal("reloadStalkerLoginRequired")
        val original = normalizedUri(account.url.ifBlank { account.serverPortalUrl })
        val endpoint = normalizedUri(session.portalUrl)
        if (original == null || endpoint == null || !safeRedirect(original, endpoint)) {
            throw AndroidStalkerRefusal("reloadStalkerLoginRejected")
        }

        val safeSession = session.copy(verifiedFallback = true)
        val params = buildMap {
            putAll(mapOf("type" to "stb", "action" to "do_auth", "login" to account.username.trim(), "password" to account.password))
            if (account.deviceId1.isNotBlank()) put("device_id", account.deviceId1)
            if (account.deviceId2.isNotBlank()) put("device_id2", account.deviceId2)
        }
        val response = probe(account, safeSession, params, media, minOf(timeout, 5_000))
        if (response != null) refusal(response.body, allowLogin = false)
        if (response?.status != 200 || portalObject(response.body)?.opt("js") != true) {
            throw AndroidStalkerRefusal("reloadStalkerLoginRejected")
        }
        val profileSession = safeSession.copy(portalUrl = response.endpoint)
        val profile = probe(account, profileSession, profileParams, media, minOf(timeout, 5_000))
        if (profile?.status != 200 || refusal(profile.body, allowLogin = true)
            || portalObject(profile.body)?.optJSONObject("js") == null
        ) throw AndroidStalkerRefusal("reloadStalkerLoginRejected")
        return profileSession.copy(portalUrl = profile.endpoint)
    }

    private fun refusal(body: String, allowLogin: Boolean): Boolean {
        val root = portalObject(body)
        val profile = root?.optJSONObject("js") ?: root
        val message = if (profile == null) body.trim() else
            listOf("msg", "block_msg", "error", "message").joinToString(" ") { profile.optString(it) }
        val lower = message.lowercase()
        when {
            "device conflict" in lower || "device_id mismatch" in lower || "device id mismatch" in lower ->
                throw AndroidStalkerRefusal("reloadStalkerDeviceConflict")
            "wrong password" in lower || "invalid credentials" in lower || "login rejected" in lower ->
                throw AndroidStalkerRefusal("reloadStalkerLoginRejected")
            profile?.optInt("status") == 1 || profile?.optString("blocked")?.lowercase() in setOf("1", "true", "yes")
                    || "account blocked" in lower || "account is blocked" in lower ->
                throw AndroidStalkerRefusal("reloadStalkerAccountBlocked")
            profile?.optInt("status") == 2 || "login required" in lower ->
                if (allowLogin) return true else throw AndroidStalkerRefusal("reloadStalkerLoginRequired")
        }
        return false
    }

    private fun catalogue(account: MobileAccount, session: AndroidStalkerSession, media: Boolean, timeout: Int): Response? {
        val result = probe(account, session, genresParams, media, timeout) ?: return null
        if (refusal(result.body, allowLogin = true) || result.status != 200) return null
        val root = portalObject(result.body) ?: return null
        val rows = catalogueRows(root) ?: return null
        for (index in 0 until rows.length()) {
            val row = rows.optJSONObject(index) ?: return null
            if (row.optString("id").isBlank() || row.optString("title").ifBlank { row.optString("alias") }.isBlank()) return null
        }
        return result
    }

    fun catalogueRows(root: JSONObject): JSONArray? {
        if (!root.isNull("error")) return null
        return when (val js = root.opt("js")) {
            is JSONArray -> js
            is JSONObject -> js.optJSONArray("data").takeIf { js.isNull("error") }
            else -> null
        }
    }

    private fun probe(account: MobileAccount, session: AndroidStalkerSession, params: Map<String, String>,
                      media: Boolean, timeout: Int): Response? =
        try {
            request(account, session, params, media, 2 * 1024 * 1024, timeout)
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        } catch (_: IllegalStateException) {
            null
        }

    fun read(account: MobileAccount, session: AndroidStalkerSession, params: Map<String, String>,
             maxBytes: Int = MAX_CACHE_HTTP_BODY_BYTES, timeoutMillis: Int = 60_000): String {
        val response = request(account, session, params, session.media, maxBytes, timeoutMillis)
        if (response.status == 401 || isAuthorizationFailure(response.body)
            || (response.status == 403 && params["type"] == "itv")
        ) throw AndroidStalkerSessionRejected()
        if (response.status >= 300) throw AndroidStalkerHttpFailure(response.status)
        return response.body
    }

    private fun request(account: MobileAccount, session: AndroidStalkerSession, params: Map<String, String>,
                        media: Boolean, maxBytes: Int, timeout: Int): Response {
        val payload = (params + ("JsHttpRequest" to "${System.currentTimeMillis()}-xml")).entries.joinToString("&") {
            "${URLEncoder.encode(it.key, "UTF-8")}=${URLEncoder.encode(it.value, "UTF-8")}"
        }
        val method = account.httpMethod.ifBlank { "GET" }.trim().uppercase()
        val post = method == "POST"
        var endpoint = URI(session.portalUrl)
        for (redirect in 0..3) {
            val url = if (post) endpoint.toString() else "$endpoint?$payload"
            val connection = URL(url).openConnection() as HttpURLConnection
            try {
                connection.apply {
                    instanceFollowRedirects = !session.verifiedFallback
                    connectTimeout = minOf(15_000, timeout)
                    readTimeout = timeout
                    requestMethod = method
                    val agent = if (media) "MAG250" else "MAG200"
                    setRequestProperty("User-Agent", "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) $agent stbapp ver: 2 rev: 250 Safari/533.3")
                    setRequestProperty("X-User-Agent", "Model: MAG250; Link: WiFi")
                    setRequestProperty("Referer", account.url.ifBlank { endpoint.toString() })
                    setRequestProperty("Accept", "*/*")
                    setRequestProperty("Pragma", "no-cache")
                    setRequestProperty("Cookie", "mac=${account.macAddress}; stb_lang=en; timezone=${account.timezone.ifBlank { "Europe/London" }};")
                    if (session.token.isNotBlank()) setRequestProperty("Authorization", "Bearer ${session.token}")
                    if (post) {
                        doOutput = true
                        setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                        outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                    }
                }
                val status = connection.responseCode
                if (session.verifiedFallback && status in setOf(301, 302, 303, 307, 308)) {
                    val next = connection.getHeaderField("Location")?.let { normalizedUri(endpoint.resolve(it).toString()) }
                    if (next == null || !safeRedirect(endpoint, next)) throw IOException("Stalker redirect rejected.")
                    endpoint = next
                    continue
                }
                if (connection.contentLengthLong > maxBytes) {
                    throw IOException("Stalker response exceeds the cache size limit.")
                }
                val stream = if (status >= 300) connection.errorStream else connection.inputStream
                return Response(status, stream?.use { it.readUtf8Limited("Stalker request", maxBytes) }.orEmpty(), endpoint.toString())
            } finally {
                connection.disconnect()
            }
        }
        throw IOException("Too many Stalker redirects.")
    }

    private fun legacyEndpoint(source: String): String {
        val value = source.trim().let { if ("://" in it) it else "http://$it" }
        return if (value.endsWith("portal.php", true) || value.endsWith("load.php", true)) value
               else value.trimEnd('/') + "/portal.php"
    }

    private fun candidates(source: String, legacy: String): Set<String> {
        val input = normalizedUri(source) ?: return emptySet()
        val path = input.rawPath
        val explicit = path.endsWith(".php", true)
        val base = if (explicit) path.replace(Regex("(?i)/(?:server/load|[^/]+)\\.php$"), "")
                   else path.replace(Regex("(?i)/c(?:/index\\.html?)?$"), "")
        return buildSet {
            if (explicit) add(input.toString())
            add(withPath(input, "$base/portal.php"))
            add(withPath(input, "$base/server/load.php"))
            if (!base.endsWith("/stalker_portal", true)) add(withPath(input, "$base/stalker_portal/server/load.php"))
            normalizedUri(legacy)?.takeIf { safeRedirect(input, it) }?.let { add(it.toString()) }
        }
    }

    private fun normalizedUri(source: String): URI? = runCatching {
        val value = source.trim().let { if ("://" in it) it else "http://$it" }
        val uri = URI(value)
        if (uri.host == null || uri.userInfo != null || uri.scheme.lowercase() !in setOf("http", "https")) null
        else URI(withPath(uri, uri.rawPath.trimEnd('/')))
    }.getOrNull()

    private fun withPath(uri: URI, path: String) = "${uri.scheme}://${uri.rawAuthority}$path"

    private fun safeRedirect(from: URI, to: URI) =
        from.host.equals(to.host, true) && (!from.scheme.equals("https", true) || to.scheme.equals("https", true))

    private fun portalObject(body: String): JSONObject? = runCatching { JSONObject(body) }.getOrNull()

    private fun isAuthorizationFailure(body: String) = body.trim().equals("Authorization failed.", true)

    private data class Response(val status: Int, val body: String, val endpoint: String)

    private val handshakeParams = mapOf("type" to "stb", "action" to "handshake", "token" to "")
    private val genresParams = mapOf("type" to "itv", "action" to "get_genres")

    private fun getProfileParams(account: MobileAccount, media: Boolean): Map<String, String> {
        val serial = account.serialNumber.ifBlank { randomId(media).take(32).uppercase() }
        val device1 = account.deviceId1.ifBlank { randomId(media) }
        val device2 = account.deviceId2.ifBlank { device1 }
        val signature = account.signature.ifBlank { randomId(media) }
        return mapOf(
            "type" to "stb",
            "action" to "get_profile",
            "hd" to "1",
            "ver" to "ImageDescription: 0.2.18-r23-250; ImageDate: Wed Aug 29 10:49:53 EEST 2018; PORTAL version: 5.6.9; API Version: JS API version: 343; STB API version: 146; Player Engine version: 0x58c",
            "num_banks" to "2",
            "sn" to serial,
            "stb_type" to "MAG250",
            "client_type" to "STB",
            "image_version" to "218",
            "video_out" to "hdmi",
            "device_id" to device1,
            "device_id2" to device2,
            "signature" to signature,
            "auth_second_step" to "1",
            "hw_version" to "1.7-BD-00",
            "not_valid_token" to "0",
            "metrics" to "{\"mac\":\"${account.macAddress}\",\"sn\":\"$serial\",\"type\":\"STB\",\"model\":\"MAG250\",\"uid\":\"\",\"random\":\"${randomId(media)}\"}",
            "hw_version_2" to randomId(media),
            "api_signature" to "262",
            "prehash" to ""
        ) - if (media) setOf("prehash") else emptySet()
    }

    private fun randomId(media: Boolean): String =
        (UUID.randomUUID().toString() + (if (media) "" else UUID.randomUUID().toString())).replace("-", "")

}

/** Compatibility path for the Android player after its existing resolver fails. */
fun readAndroidStalkerPlaybackFallback(account: MobileAccount, params: Map<String, String>): String {
    val session = AndroidStalkerPortalClient.connect(account, media = true, verifyCatalogue = true)
    return AndroidStalkerPortalClient.read(account, session, params)
}
