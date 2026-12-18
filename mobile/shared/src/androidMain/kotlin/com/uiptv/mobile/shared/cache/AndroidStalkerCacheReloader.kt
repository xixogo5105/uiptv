package com.uiptv.mobile.shared.cache

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import com.uiptv.mobile.shared.accounts.AccountCacheSummary
import com.uiptv.mobile.shared.accounts.AndroidSQLiteAccountRepository
import com.uiptv.mobile.shared.accounts.MobileAccount
import com.uiptv.mobile.shared.accounts.MobileAccountType
import com.uiptv.mobile.shared.db.AndroidUiptvDatabaseHelper
import com.uiptv.mobile.shared.i18n.MobileMessages
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONException
import org.json.JSONObject

class AndroidStalkerCacheReloader(
    private val databaseHelper: AndroidUiptvDatabaseHelper
) {
    internal fun fetchLiveCategories(account: MobileAccount): List<AndroidPortalCategory> {
        var lastFailure = "Unable to load Stalker categories."
        for (mac in account.stalkerMacCandidates()) {
            val candidate = account.withStalkerMac(mac)
            try {
                val categories = fetchCategories(candidate, connect(candidate))
                if (categories.isNotEmpty()) {
                    return buildList {
                        add(AndroidPortalCategory("all", "All"))
                        addAll(categories.map { AndroidPortalCategory(it.id, it.title) })
                    }
                }
                lastFailure = "No Stalker categories found."
            } catch (error: AndroidStalkerRefusal) {
                throw error
            } catch (error: Exception) {
                lastFailure = error.message ?: lastFailure
            }
        }
        error(lastFailure)
    }

    internal fun fetchLiveChannels(account: MobileAccount, categoryId: String): List<AndroidPortalChannel> {
        var lastFailure = "Unable to load Stalker channels."
        for (mac in account.stalkerMacCandidates()) {
            val candidate = account.withStalkerMac(mac)
            try {
                val session = connect(candidate)
                val streams = if (categoryId == "all") {
                    fetchGlobalChannels(candidate, session)
                } else {
                    fetchCategoryChannels(candidate, session, categoryId)
                }
                if (streams.isNotEmpty()) {
                    return streams.map { stream ->
                        AndroidPortalChannel(
                            channelId = stream.channelId,
                            categoryId = stream.categoryId,
                            name = stream.name,
                            number = stream.number,
                            command = stream.command,
                            logo = stream.logo,
                            censored = stream.censored,
                            status = stream.status,
                            hd = stream.hd,
                            extraJson = stream.extraJson
                        )
                    }
                }
                lastFailure = "No Stalker channels found in the selected category."
            } catch (error: AndroidStalkerRefusal) {
                throw error
            } catch (error: Exception) {
                lastFailure = error.message ?: lastFailure
            }
        }
        if (categoryId == "all") return emptyList()
        error(lastFailure)
    }

    suspend fun refreshAccount(accountId: Long): M3uRefreshResult = withContext(Dispatchers.IO) {
        val account = AndroidSQLiteAccountRepository(databaseHelper)
            .listAccounts()
            .firstOrNull { it.id == accountId }
            ?: return@withContext M3uRefreshResult.skipped("Account not found.")

        if (account.type != MobileAccountType.STALKER_PORTAL) {
            return@withContext M3uRefreshResult.skipped("${account.type.displayName} is not a Stalker Portal account.")
        }
        if (!account.cacheEnabled) {
            return@withContext M3uRefreshResult.skipped(MobileMessages.text("reloadCacheDisabledSkipping"))
        }
        if (account.url.isBlank() && account.serverPortalUrl.isBlank()) {
            return@withContext M3uRefreshResult.failed("Stalker portal URL is required.")
        }
        if (account.stalkerMacCandidates().isEmpty()) {
            return@withContext M3uRefreshResult.failed("Stalker MAC address is required.")
        }

        val payload = try {
            loadRefreshPayload(account)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            return@withContext M3uRefreshResult.failed(error.message ?: "Unable to load Stalker portal.")
        }
        ensureActive()
        val db = databaseHelper.writableDatabase
        val liveSummary = try {
            transaction(db) {
                val hasCachedChannels = db.rawQuery(
                    """SELECT 1 FROM Channel JOIN Category ON Channel.categoryId = Category.id
                       WHERE Category.accountId = ? AND Category.accountType = 'itv' LIMIT 1""",
                    arrayOf(accountId.toString())
                ).use { it.moveToFirst() }
                if (payload.streams.isEmpty() && hasCachedChannels) {
                    null
                } else {
                    clearLiveCache(db, accountId)
                    val summary = saveLive(db, accountId, payload.categories, payload.streams)
                    db.update(
                        "Account", ContentValues().apply { put("serverPortalUrl", payload.session.portalUrl) },
                        "id = ? AND COALESCE(url, '') = ? AND COALESCE(serverPortalUrl, '') = ?",
                        arrayOf(accountId.toString(), account.url, account.serverPortalUrl)
                    )
                    summary
                }
            }
        } catch (error: Exception) {
            return@withContext M3uRefreshResult.failed(error.message ?: "Unable to replace Stalker live cache.")
        } ?: return@withContext M3uRefreshResult.failed(MobileMessages.text("reloadNoChannelsLoaded"))

        ensureActive()
        val vodRows = refreshMediaCache(db, accountId, AndroidCatalogMode.VOD, payload.vod)
        ensureActive()
        val seriesRows = refreshMediaCache(db, accountId, AndroidCatalogMode.SERIES, payload.series)
        val summary = liveSummary.copy(vodCategories = vodRows ?: 0, seriesCategories = seriesRows ?: 0)
        val liveMessage = if (summary.liveChannels > 0) {
            "Saved ${summary.liveCategories} live categories, ${summary.liveChannels} live channels."
        } else {
            "Saved ${summary.liveCategories} live categories; live channels will load when a category is opened."
        }
        val vodMessage = mediaSummary("categoryTabVideoOnDemand", vodRows)
        val seriesMessage = mediaSummary("categoryTabTvSeries", seriesRows)
        M3uRefreshResult.succeeded("$liveMessage $vodMessage $seriesMessage", summary)
    }

    private fun mediaSummary(modeKey: String, count: Int?): String {
        val mode = MobileMessages.text(modeKey)
        return if (count == null) "$mode: ${MobileMessages.text("reloadNoCategoriesFoundCacheKept")}"
               else MobileMessages.text("reloadModeCategoriesCount", mode, count)
    }

    private inline fun <T> transaction(db: SQLiteDatabase, write: () -> T): T {
        db.beginTransaction()
        try {
            val outcome = write()
            db.setTransactionSuccessful()
            return outcome
        } finally {
            db.endTransaction()
        }
    }

    private fun refreshMediaCache(
        db: SQLiteDatabase, accountId: Long, mode: AndroidCatalogMode, categories: List<AndroidPortalCategory>
    ): Int? {
        if (categories.isEmpty()) return null
        return runCatching { transaction(db) { saveVodSeriesCategories(db, accountId, mode, categories) } }.getOrNull()
    }

    private fun loadRefreshPayload(account: MobileAccount): StalkerRefreshPayload {
        var lastFailure = "Unable to load Stalker portal."
        var deferredPayload: StalkerRefreshPayload? = null
        var recoveryAttempted = false
        for (mac in account.stalkerMacCandidates()) {
            val candidate = account.withStalkerMac(mac)
            try {
                var session = connect(candidate)
                val payload = try {
                    loadCatalogue(candidate, session, retryOnSessionRejection = !recoveryAttempted)
                } catch (_: AndroidStalkerSessionRejected) {
                    if (recoveryAttempted) throw AndroidStalkerSessionRejected()
                    recoveryAttempted = true
                    session = AndroidStalkerPortalClient.connect(candidate, verifyCatalogue = true)
                    loadCatalogue(candidate, session, retryOnSessionRejection = false)
                }
                if (payload.streams.isNotEmpty()) return payload
                if (deferredPayload == null) deferredPayload = payload
            } catch (error: AndroidStalkerRefusal) {
                throw error
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                lastFailure = error.message ?: lastFailure
            }
        }
        return deferredPayload ?: error(lastFailure)
    }

    private fun loadCatalogue(
        account: MobileAccount, session: AndroidStalkerSession, retryOnSessionRejection: Boolean
    ): StalkerRefreshPayload {
        val categories = fetchCategories(account, session)
        require(categories.isNotEmpty()) { MobileMessages.text("reloadNoCategoriesFoundCacheKept") }
        val streams = try {
            fetchGlobalChannels(account, session)
        } catch (error: IncompleteStalkerCatalogue) {
            val verifiedChannels = categories.flatMap { category ->
                val channels = fetchCategoryChannels(account, session, category.id)
                if (channels.isEmpty()) throw error
                channels.map { it.copy(categoryId = category.id) }
            }.distinctBy { it.key() }
            if (verifiedChannels.isEmpty()) throw error
            verifiedChannels
        }
        val media = AndroidVodSeriesCatalogClient()
        fun optional(mode: AndroidCatalogMode): List<AndroidPortalCategory> = try {
            media.fetchStalkerCategories(account, session, mode, requireComplete = true)
        } catch (error: AndroidStalkerSessionRejected) {
            if (retryOnSessionRejection) throw error
            emptyList()
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            emptyList()
        }
        return StalkerRefreshPayload(session, categories, streams, optional(AndroidCatalogMode.VOD), optional(AndroidCatalogMode.SERIES))
    }

    internal fun fetchAndSaveLiveCategory(
        account: MobileAccount,
        categoryRowId: Long,
        categoryProviderId: String
    ): Int {
        if (!account.cacheEnabled || account.type != MobileAccountType.STALKER_PORTAL || categoryProviderId.isBlank() || categoryProviderId == "all") {
            return 0
        }
        for (mac in account.stalkerMacCandidates()) {
            val candidate = account.withStalkerMac(mac)
            try {
                val session = connect(candidate)
                val streams = fetchCategoryChannels(candidate, session, categoryProviderId)
                    .distinctBy { it.key() }
                if (streams.isEmpty()) {
                    continue
                }
                val db = databaseHelper.writableDatabase
                return transaction(db) {
                    val exists = db.rawQuery(
                        "SELECT 1 FROM Category WHERE id = ? AND accountId = ? AND categoryId = ? AND accountType = 'itv'",
                        arrayOf(categoryRowId.toString(), account.id?.toString().orEmpty(), categoryProviderId)
                    ).use { it.moveToFirst() }
                    if (!exists) return@transaction 0
                    db.delete("Channel", "categoryId = ?", arrayOf(categoryRowId.toString()))
                    streams.forEach { stream -> insertChannel(db, categoryRowId, stream) }
                    streams.size
                }
            } catch (_: AndroidStalkerRefusal) {
                return 0
            } catch (_: Exception) {
                // Try the next saved MAC candidate before giving up on lazy category load.
            }
        }
        return 0
    }

    private val epgSessions = linkedMapOf<MobileAccount, Pair<AndroidStalkerSession, Long>>()

    internal fun clearEpgSessions() { epgSessions.clear() }

    internal fun readEpg(account: MobileAccount, channelId: String, action: String): String {
        require(action == "get_short_epg" || action == "get_epg_info")
        val now = System.currentTimeMillis()
        val cached = epgSessions[account]
        val session = if (cached != null && now - cached.second < 15 * 60_000) cached.first else {
            connect(account, 10_000).also {
                epgSessions[account] = it to now
                while (epgSessions.size > 8) epgSessions.remove(epgSessions.keys.first())
            }
        }
        return try {
            AndroidStalkerPortalClient.read(account, session,
                mapOf("type" to "itv", "action" to action, "ch_id" to channelId, "period" to "24", "size" to "100"),
                maxBytes = 10 * 1024 * 1024, timeoutMillis = 10_000)
        } catch (error: Exception) {
            epgSessions.remove(account)
            throw error
        }
    }

    private fun connect(account: MobileAccount, timeoutMillis: Int = 60_000) =
        AndroidStalkerPortalClient.connect(account, timeoutMillis = timeoutMillis)

    private fun fetchCategories(account: MobileAccount, session: AndroidStalkerSession): List<StalkerCategory> {
        val body = AndroidStalkerPortalClient.read(
            account, session,
            params = mapOf("type" to "itv", "action" to "get_genres")
        )
        val list = JSONObject(body).stalkerDataArray()
        return buildList {
            for (index in 0 until list.length()) {
                val item = list.optJSONObject(index) ?: continue
                val id = item.optString("id")
                val title = item.optString("title").ifBlank { item.optString("alias") }
                if (id.isNotBlank() && title.isNotBlank() && !title.equals("All", ignoreCase = true)) {
                    add(StalkerCategory(id, title))
                }
            }
        }
    }

    private fun fetchGlobalChannels(account: MobileAccount, session: AndroidStalkerSession): List<StalkerChannel> {
        val attempts = listOf(
            emptyMap(),
            mapOf("p" to "0", "per_page" to "99999"),
            mapOf("p" to "1", "per_page" to "99999"),
            mapOf("p" to "0", "per_page" to STALKER_PAGE_SIZE),
            mapOf("p" to "1", "per_page" to STALKER_PAGE_SIZE)
        )
        for (paging in attempts) {
            val first = optionalPage {
                readGlobalChannelsPage(account, session, paging, bounded = paging["per_page"] == STALKER_PAGE_SIZE)
            } ?: continue
            if (first.channels.isEmpty()) continue
            // A total alone can include unavailable channels on unpaged bulk endpoints.
            if (!first.looksPaged || (first.pageSize <= 0 && first.pageNumber == null)) return first.channels.distinctBy { it.key() }
            if (first.pageSize <= 0) throw IncompleteStalkerCatalogue()
            val requestedPage = paging["p"]?.toIntOrNull() ?: 1
            return completePages(first, requestedPage) { page ->
                readGlobalChannelsPage(account, session, mapOf("p" to page.toString(), "per_page" to first.pageSize.toString()),
                    bounded = true)
            }
        }
        return emptyList()
    }

    private fun readGlobalChannelsPage(
        account: MobileAccount, session: AndroidStalkerSession, paging: Map<String, String>, bounded: Boolean
    ): StalkerPage {
        val body = AndroidStalkerPortalClient.read(
            account, session,
            mapOf("type" to "itv", "action" to "get_all_channels") + paging,
            maxBytes = if (bounded) MAX_STALKER_PAGE_BODY_BYTES else MAX_CACHE_HTTP_BODY_BYTES
        )
        return parsePage(body)
    }

    private fun fetchCategoryChannels(
        account: MobileAccount, session: AndroidStalkerSession, categoryId: String
    ): List<StalkerChannel> {
        for (startPage in listOf(0, 1)) {
            val first = optionalPage { fetchCategoryPage(account, session, categoryId, startPage) } ?: continue
            if (first.channels.isEmpty()) continue
            if (!first.looksPaged) return first.channels
            return completePages(first, startPage) { page -> fetchCategoryPage(account, session, categoryId, page) }
        }
        return emptyList()
    }

    private inline fun optionalPage(read: () -> StalkerPage): StalkerPage? =
        try {
            read()
        } catch (error: AndroidStalkerSessionRejected) {
            throw error
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            null
        }

    private fun completePages(
        first: StalkerPage, requestedPage: Int, read: (Int) -> StalkerPage
    ): List<StalkerChannel> {
        val firstPage = first.pageNumber ?: requestedPage
        if (firstPage !in 0..1) throw IncompleteStalkerCatalogue()
        val channels = first.channels.associateByTo(linkedMapOf()) { it.key() }
        for (number in (firstPage + 1)..MAX_STALKER_PAGES) {
            val next = optionalPage { read(number) } ?: throw IncompleteStalkerCatalogue()
            if (next.channels.isEmpty() || (next.totalItems > 0 && next.totalItems != first.totalItems)) {
                throw IncompleteStalkerCatalogue()
            }
            val previousCount = channels.size
            next.channels.forEach { channels.putIfAbsent(it.key(), it) }
            // Some portals treat p=0 and p=1 as aliases for the first page.
            if (firstPage == 0 && number == 1 && channels.size == previousCount) continue
            if (next.pageNumber?.let { it != number } == true || channels.size <= previousCount) {
                throw IncompleteStalkerCatalogue()
            }
            if (channels.size == first.totalItems) return channels.values.toList()
            if (channels.size > first.totalItems) throw IncompleteStalkerCatalogue()
        }
        throw IncompleteStalkerCatalogue()
    }

    private fun fetchCategoryPage(
        account: MobileAccount,
        session: AndroidStalkerSession,
        categoryId: String,
        page: Int
    ): StalkerPage {
        val body = AndroidStalkerPortalClient.read(
            account, session,
            params = mapOf(
                "type" to "itv",
                "action" to "get_ordered_list",
                "genre" to categoryId,
                "force_ch_link_check" to "",
                "fav" to "0",
                "sortby" to "added",
                "hd" to "1",
                "p" to page.toString(),
                "per_page" to STALKER_PAGE_SIZE,
                "max_count" to "0"
            )
        )
        return parsePage(body, categoryId)
    }

    private fun parsePage(body: String, fallbackCategoryId: String = ""): StalkerPage {
        val root = JSONObject(body)
        val list = root.stalkerDataArray()
        val js = root.optJSONObject("js") ?: root
        val pagination = root.optJSONObject("pagination") ?: js.optJSONObject("pagination") ?: js
        return StalkerPage(
            parseChannels(list, fallbackCategoryId),
            list.length(),
            pagination.optInt("total_items", -1),
            pagination.optInt("max_page_items", pagination.optInt("per_page", pagination.optInt("page_size", -1))),
            pagination.optInt("cur_page", pagination.optInt("current_page", -1)).takeIf { it >= 0 }
        )
    }

    private fun parseChannels(list: org.json.JSONArray, fallbackCategoryId: String): List<StalkerChannel> {
        return buildList {
            for (index in 0 until list.length()) {
                val item = list.getJSONObject(index)
                val id = item.stalkerIdentifier("id")
                if (id.isBlank()) throw JSONException("Stalker channel is missing a provider id")
                val name = item.stalkerText("name").ifBlank { id }
                add(
                    StalkerChannel(
                        channelId = id,
                        name = name,
                        number = item.stalkerIdentifier("number"),
                        categoryId = item.stalkerIdentifier("tv_genre_id").ifBlank { fallbackCategoryId },
                        command = item.stalkerText("cmd"),
                        command1 = item.stalkerText("cmd_1"),
                        command2 = item.stalkerText("cmd_2"),
                        command3 = item.stalkerText("cmd_3"),
                        logo = item.stalkerText("logo"),
                        censored = item.optInt("censored", 0),
                        status = item.optInt("status", 1),
                        hd = item.optInt("hd", 0),
                        extraJson = ChannelExtraJsonCompactor.compact(item)
                    )
                )
            }
        }
    }

    private fun JSONObject.stalkerText(key: String) = opt(key) as? String ?: ""

    private fun JSONObject.stalkerIdentifier(key: String): String {
        val value = opt(key)
        return if (value is String || value is Number) value.toString() else ""
    }

    private fun saveLive(
        db: SQLiteDatabase,
        accountId: Long,
        categories: List<StalkerCategory>,
        streams: List<StalkerChannel>
    ): AccountCacheSummary {
        val allCategoryDbId = insertCategory(db, accountId, "all", "All")
        val categoryDbIdByProviderId = linkedMapOf<String, Long>()
        categories.forEach { category ->
            categoryDbIdByProviderId[category.id] = insertCategory(db, accountId, category.id, category.title)
        }
        val hasOrphanedStreams = streams.any { stream ->
            stream.categoryId.isBlank() || !categoryDbIdByProviderId.containsKey(stream.categoryId)
        }
        if (hasOrphanedStreams) {
            categoryDbIdByProviderId["uncategorized"] = insertCategory(db, accountId, "uncategorized", "Uncategorized")
        }

        var channelRows = 0
        streams.forEach { stream ->
            insertChannel(db, allCategoryDbId, stream)
            channelRows++
            val categoryDbId = categoryDbIdByProviderId[stream.categoryId]
                ?: categoryDbIdByProviderId["uncategorized"]
                ?: allCategoryDbId
            if (categoryDbId != allCategoryDbId) {
                insertChannel(db, categoryDbId, stream)
                channelRows++
            }
        }
        return AccountCacheSummary(
            liveCategories = 1 + categoryDbIdByProviderId.size,
            liveChannels = channelRows
        )
    }

    private fun insertCategory(db: SQLiteDatabase, accountId: Long, categoryId: String, title: String): Long =
        db.insertOrThrow(
            "Category",
            null,
            ContentValues().apply {
                put("categoryId", categoryId)
                put("accountId", accountId.toString())
                put("accountType", "itv")
                put("title", title)
                put("alias", title)
                put("activeSub", 0)
                put("censored", 0)
            }
        )

    private fun saveVodSeriesCategories(
        db: SQLiteDatabase,
        accountId: Long,
        mode: AndroidCatalogMode,
        categories: List<AndroidPortalCategory>
    ): Int {
        val table = when (mode) {
            AndroidCatalogMode.VOD -> "VodCategory"
            AndroidCatalogMode.SERIES -> "SeriesCategory"
        }
        db.delete(table, "accountId = ?", arrayOf(accountId.toString()))
        val cachedAt = System.currentTimeMillis()
        val normalized = categories.distinctBy { it.title.lowercase() }
        normalized.forEach { category ->
            db.insertOrThrow(
                table,
                null,
                ContentValues().apply {
                    put("categoryId", category.id)
                    put("accountId", accountId.toString())
                    put("accountType", mode.accountAction)
                    put("title", category.title)
                    put("alias", category.alias)
                    put("url", "")
                    put("activeSub", category.activeSub)
                    put("censored", category.censored)
                    put("extraJson", category.extraJson)
                    put("cachedAt", cachedAt)
                }
            )
        }
        return normalized.size
    }

    private fun insertChannel(db: SQLiteDatabase, categoryDbId: Long, stream: StalkerChannel) {
        db.insertOrThrow(
            "Channel",
            null,
            ContentValues().apply {
                put("extraJson", stream.extraJson)
                put("channelId", stream.channelId)
                put("categoryId", categoryDbId.toString())
                put("name", stream.name)
                put("number", stream.number)
                put("cmd", stream.command)
                put("cmd_1", stream.command1)
                put("cmd_2", stream.command2)
                put("cmd_3", stream.command3)
                put("logo", stream.logo)
                put("censored", stream.censored)
                put("status", stream.status)
                put("hd", stream.hd)
                put("drmType", "")
                put("drmLicenseUrl", "")
                put("clearKeysJson", "")
                put("inputstreamaddon", "")
                put("manifestType", "")
            }
        )
    }

    private fun clearLiveCache(db: SQLiteDatabase, accountId: Long) {
        db.execSQL(
            "DELETE FROM Channel WHERE categoryId IN (SELECT id FROM Category WHERE accountId = ? AND accountType = 'itv')",
            arrayOf(accountId.toString())
        )
        db.delete("Category", "accountId = ? AND accountType = 'itv'", arrayOf(accountId.toString()))
    }

    private fun JSONObject.stalkerDataArray() =
        when (val js = opt("js")) {
            is org.json.JSONArray -> js
            is JSONObject -> js.optJSONArray("data") ?: org.json.JSONArray()
            null -> optJSONArray("data") ?: org.json.JSONArray()
            else -> optJSONArray("data") ?: org.json.JSONArray()
        }

    private data class StalkerRefreshPayload(
        val session: AndroidStalkerSession,
        val categories: List<StalkerCategory>,
        val streams: List<StalkerChannel>,
        val vod: List<AndroidPortalCategory>,
        val series: List<AndroidPortalCategory>
    )

    private data class StalkerPage(
        val channels: List<StalkerChannel>, val rowCount: Int, val totalItems: Int, val pageSize: Int, val pageNumber: Int?
    ) {
        val looksPaged: Boolean get() = totalItems > rowCount
    }

    private class IncompleteStalkerCatalogue :
        IllegalStateException(MobileMessages.text("reloadLiveTvGetAllChannelsFailedForStalker"))

    private data class StalkerCategory(val id: String, val title: String)

    private data class StalkerChannel(
        val channelId: String,
        val name: String,
        val number: String,
        val categoryId: String,
        val command: String,
        val command1: String,
        val command2: String,
        val command3: String,
        val logo: String,
        val censored: Int,
        val status: Int,
        val hd: Int,
        val extraJson: String
    ) {
        fun key() = "$channelId|$command|${name.lowercase()}"
    }

    private companion object {
        const val STALKER_PAGE_SIZE = "999"
        const val MAX_STALKER_PAGES = 200
        const val MAX_STALKER_PAGE_BODY_BYTES = 8 * 1024 * 1024
    }
}
