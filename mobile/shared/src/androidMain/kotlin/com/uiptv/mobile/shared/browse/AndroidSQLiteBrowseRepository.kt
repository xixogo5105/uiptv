package com.uiptv.mobile.shared.browse

import android.content.ContentValues
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import com.uiptv.mobile.shared.accounts.AndroidSQLiteAccountRepository
import com.uiptv.mobile.shared.accounts.MobileAccount
import com.uiptv.mobile.shared.accounts.MobileAccountType
import com.uiptv.mobile.shared.cache.AndroidCatalogMode
import com.uiptv.mobile.shared.cache.AndroidPortalCategory
import com.uiptv.mobile.shared.cache.AndroidPortalChannel
import com.uiptv.mobile.shared.cache.AndroidPortalEpisode
import com.uiptv.mobile.shared.cache.AndroidM3uCacheReloader
import com.uiptv.mobile.shared.cache.M3uEntry
import com.uiptv.mobile.shared.cache.AndroidStalkerCacheReloader
import com.uiptv.mobile.shared.cache.AndroidVodSeriesCatalogClient
import com.uiptv.mobile.shared.cache.AndroidXtremeCacheReloader
import com.uiptv.mobile.shared.db.AndroidUiptvDatabaseHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

class AndroidSQLiteBrowseRepository(
    private val databaseHelper: AndroidUiptvDatabaseHelper,
    private val metadataProvider: AndroidImdbMetadataProvider = AndroidImdbMetadataService(databaseHelper)
) : BrowseRepository {
    private val bookmarkCacheLock = Any()
    @Volatile
    private var bookmarkCache: BookmarkCache? = null
    @Volatile
    private var bookmarkIndexesEnsured = false
    private val metadataCacheLock = Any()
    private val imdbMetadataCache = LinkedHashMap<MetadataCacheKey, AndroidImdbMetadata>()

    override suspend fun loadBrowse(
        accountId: Long?,
        mode: BrowseMode,
        categoryRowId: Long?,
        query: String
    ): MobileBrowseSnapshot = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val filters = loadFilterConfig(db)
        val accounts = loadAccounts(db)
        val cachedAccountIds = loadCachedAccountIds(db, mode)
        val selectedAccountId = accountId
            ?: accounts.firstOrNull { it.id in cachedAccountIds }?.id
            ?: accounts.firstOrNull()?.id
        val selectedAccount = selectedAccountId?.let { selectedId ->
            AndroidSQLiteAccountRepository(databaseHelper).listAccounts().firstOrNull { it.id == selectedId }
        }
        val cachedCategoryRows = if (selectedAccountId == null) emptyList() else {
            loadCategories(db, selectedAccountId, mode)
        }
        if (selectedAccount != null && (!selectedAccount.cacheEnabled || cachedCategoryRows.isEmpty())) {
            return@withContext loadLiveBrowse(db, accounts, selectedAccount, mode, categoryRowId, query, filters)
        }
        var categories = cachedCategoryRows.filterByCategoryFilters(filters)
        val selectedCategoryRowId = categoryRowId?.takeIf { selected -> categories.any { it.rowId == selected } }
        if (selectedAccountId != null && selectedCategoryRowId != null) {
            val selectedCategory = categories.firstOrNull { it.rowId == selectedCategoryRowId }
            val loaded = when (mode) {
                BrowseMode.LIVE -> selectedCategory?.let { ensureLiveCategoryLoaded(selectedAccountId, it) } == true
                BrowseMode.VOD,
                BrowseMode.SERIES -> selectedCategory?.let { ensureNonLiveCategoryLoaded(db, selectedAccountId, mode, it) } == true
            }
            if (loaded) {
                categories = loadCategories(db, selectedAccountId, mode).filterByCategoryFilters(filters)
            }
        }
        val items = if (selectedAccountId == null || selectedCategoryRowId == null) {
            emptyList()
        } else {
            loadItems(db, selectedAccountId, mode, selectedCategoryRowId, query).filterByChannelFilters(filters)
        }
        MobileBrowseSnapshot(
            accounts = accounts,
            selectedAccountId = selectedAccountId,
            mode = mode,
            categories = categories,
            selectedCategoryRowId = selectedCategoryRowId,
            items = items
        )
    }

    private fun loadLiveBrowse(
        db: SQLiteDatabase,
        accounts: List<BrowseAccountOption>,
        account: MobileAccount,
        mode: BrowseMode,
        requestedCategoryRowId: Long?,
        query: String,
        filters: FilterConfig
    ): MobileBrowseSnapshot {
        val accountId = requireNotNull(account.id)
        val m3uReloader = if (
            mode == BrowseMode.LIVE &&
            account.type in setOf(MobileAccountType.M3U8_URL, MobileAccountType.M3U8_LOCAL)
        ) {
            AndroidM3uCacheReloader(databaseHelper.applicationContext(), databaseHelper)
        } else {
            null
        }
        val m3uEntries = m3uReloader?.loadEntries(account)
        val portalCategories = when (mode) {
            BrowseMode.LIVE -> when (account.type) {
                MobileAccountType.XTREME_API -> AndroidXtremeCacheReloader(databaseHelper).fetchLiveCategories(account)
                MobileAccountType.STALKER_PORTAL -> AndroidStalkerCacheReloader(databaseHelper).fetchLiveCategories(account)
                MobileAccountType.M3U8_URL,
                MobileAccountType.M3U8_LOCAL -> m3uEntries.orEmpty().liveM3uCategories(m3uReloader!!)
            }
            BrowseMode.VOD,
            BrowseMode.SERIES -> mode.toCatalogMode()?.let {
                AndroidVodSeriesCatalogClient().fetchCategories(account, it)
            }.orEmpty()
        }
        val categories = portalCategories
            .map { providerCategory ->
                MobileBrowseCategory(
                    rowId = syntheticCategoryRowId(accountId, mode, providerCategory.id),
                    providerId = providerCategory.id,
                    accountId = accountId,
                    title = providerCategory.title.ifBlank { "Uncategorized" },
                    itemCount = -1
                )
            }
            .filterByCategoryFilters(filters)
        val selectedCategory = requestedCategoryRowId?.let { rowId -> categories.firstOrNull { it.rowId == rowId } }
        val items = if (selectedCategory == null) {
            emptyList()
        } else {
            val bookmarkedIds = loadBookmarkedChannelIds(db, account.accountName, mode)
            val liveItems = if (m3uReloader != null) {
                requireNotNull(m3uEntries).toLiveBrowseItems(account, selectedCategory, m3uReloader, bookmarkedIds)
            } else {
                val channels = when (mode) {
                    BrowseMode.LIVE -> when (account.type) {
                        MobileAccountType.XTREME_API -> AndroidXtremeCacheReloader(databaseHelper)
                            .fetchLiveChannels(account, selectedCategory.providerId)
                        MobileAccountType.STALKER_PORTAL -> AndroidStalkerCacheReloader(databaseHelper)
                            .fetchLiveChannels(account, selectedCategory.providerId)
                        MobileAccountType.M3U8_URL,
                        MobileAccountType.M3U8_LOCAL -> emptyList()
                    }
                    BrowseMode.VOD,
                    BrowseMode.SERIES -> AndroidVodSeriesCatalogClient().fetchChannels(
                        account,
                        requireNotNull(mode.toCatalogMode()),
                        selectedCategory.providerId
                    )
                }
                channels.toLiveBrowseItems(account, mode, selectedCategory, bookmarkedIds)
            }
            liveItems
                .filter { query.isBlank() || it.name.contains(query.trim(), ignoreCase = true) || it.channelId.contains(query.trim(), ignoreCase = true) }
                .filterByChannelFilters(filters)
        }
        return MobileBrowseSnapshot(
            accounts = accounts,
            selectedAccountId = accountId,
            mode = mode,
            categories = categories,
            selectedCategoryRowId = selectedCategory?.rowId,
            items = items
        )
    }

    private fun List<M3uEntry>.liveM3uCategories(reloader: AndroidM3uCacheReloader): List<AndroidPortalCategory> {
        val groupTitles = flatMap { entry -> entry.m3uGroups() }
            .distinctBy { it.lowercase() }
            .sortedWith(String.CASE_INSENSITIVE_ORDER)
        return buildList {
            add(AndroidPortalCategory("all", "All"))
            addAll(groupTitles.map { title -> AndroidPortalCategory(reloader.stableCategoryId(title), title) })
        }
    }

    private fun List<M3uEntry>.toLiveBrowseItems(
        account: MobileAccount,
        category: MobileBrowseCategory,
        reloader: AndroidM3uCacheReloader,
        bookmarkedIds: Set<String>
    ): List<MobileBrowseItem> =
        mapIndexedNotNull { index, entry ->
            val groups = entry.m3uGroups()
            val categoryMatches = category.providerId == "all" ||
                groups.any { reloader.stableCategoryId(it) == category.providerId }
            if (!categoryMatches) return@mapIndexedNotNull null
            val channelId = entry.tvgId.ifBlank { reloader.stableChannelId(entry.url, index) }
            val extra = jsonObjectOrNull(entry.extraJson)
            MobileBrowseItem(
                rowId = syntheticItemRowId(account.id ?: 0L, BrowseMode.LIVE, category.providerId, channelId, index),
                accountId = account.id ?: 0L,
                accountName = account.accountName,
                mode = BrowseMode.LIVE,
                categoryRowId = category.rowId,
                categoryProviderId = category.providerId,
                categoryTitle = category.title,
                channelId = channelId,
                epgId = extra?.firstEpgIdentity().orEmpty(),
                name = entry.name.ifBlank { channelId },
                number = entry.channelNumber,
                command = entry.url,
                logo = entry.logo,
                drmType = entry.drmType,
                drmLicenseUrl = entry.drmLicenseUrl,
                clearKeysJson = entry.clearKeysJson,
                inputstreamAddon = entry.inputstreamaddon,
                manifestType = entry.manifestType,
                isHd = entry.name.contains("HD", ignoreCase = true),
                isBookmarked = channelId in bookmarkedIds,
                plot = extra?.firstCleanString("plot", "description", "overview").orEmpty(),
                releaseDate = extra?.firstCleanString("releaseDate", "release_date", "released", "year").orEmpty(),
                rating = extra?.firstCleanString("rating", "rating_imdb").orEmpty(),
                duration = extra?.firstCleanString("duration", "runtime", "time").orEmpty(),
                genre = extra?.firstCleanString("genre").orEmpty(),
                imdbUrl = extra?.firstCleanString("imdbUrl").orEmpty()
            )
        }

    private fun List<AndroidPortalChannel>.toLiveBrowseItems(
        account: MobileAccount,
        mode: BrowseMode,
        category: MobileBrowseCategory,
        bookmarkedIds: Set<String>
    ): List<MobileBrowseItem> =
        mapIndexed { index, channel ->
            val extra = jsonObjectOrNull(channel.extraJson)
            MobileBrowseItem(
                rowId = syntheticItemRowId(account.id ?: 0L, mode, category.providerId, channel.channelId, index),
                accountId = account.id ?: 0L,
                accountName = account.accountName,
                mode = mode,
                categoryRowId = category.rowId,
                categoryProviderId = category.providerId,
                categoryTitle = category.title,
                channelId = channel.channelId,
                epgId = extra?.firstEpgIdentity().orEmpty(),
                name = channel.name.ifBlank { channel.channelId },
                number = channel.number,
                command = channel.command,
                logo = channel.logo,
                isHd = channel.hd == 1,
                isBookmarked = channel.channelId in bookmarkedIds,
                plot = channel.plot.ifBlank { extra?.firstCleanString("plot", "description", "overview").orEmpty() },
                releaseDate = channel.releaseDate.ifBlank { extra?.firstCleanString("release_date", "released", "year").orEmpty() },
                rating = channel.rating.ifBlank { extra?.firstCleanString("rating_imdb", "rating").orEmpty() },
                duration = channel.duration.ifBlank { extra?.firstCleanString("duration", "runtime", "time").orEmpty() },
                genre = extra?.firstCleanString("genre").orEmpty(),
                imdbUrl = extra?.firstCleanString("imdbUrl").orEmpty()
            )
        }

    private fun M3uEntry.m3uGroups(): List<String> =
        groupTitle.split(';').map { it.trim() }.filter { it.isNotBlank() }.ifEmpty { listOf("Uncategorized") }

    private fun loadBookmarkedChannelIds(db: SQLiteDatabase, accountName: String, mode: BrowseMode): Set<String> =
        db.rawQuery(
            "SELECT channelId FROM Bookmark WHERE accountName = ? AND accountAction = ?",
            arrayOf(accountName, mode.accountAction())
        ).use { cursor ->
            buildSet { while (cursor.moveToNext()) add(cursor.string("channelId")) }
        }

    private fun syntheticCategoryRowId(accountId: Long, mode: BrowseMode, providerId: String): Long {
        var hash = 1469598103934665603L
        "$accountId|${mode.name}|$providerId".forEach { hash = (hash xor it.code.toLong()) * 1099511628211L }
        return Long.MIN_VALUE + (hash and Long.MAX_VALUE)
    }

    private fun syntheticItemRowId(
        accountId: Long,
        mode: BrowseMode,
        categoryProviderId: String,
        channelId: String,
        index: Int
    ): Long {
        val value = "$accountId|${mode.name}|$categoryProviderId|$channelId|$index".hashCode().toLong() and Long.MAX_VALUE
        return value.coerceAtLeast(1L)
    }

    override suspend fun listBookmarkCategories(): List<MobileBookmarkCategory> = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val cache = loadBookmarkCache(db, enrich = false)
        cache.categories.withRecentlyPlayedCategory(
            AndroidBookmarkPlayHistoryStore(db).currentBookmarkCount(cache.bookmarks)
        )
    }

    override suspend fun listBookmarks(query: String, bookmarkCategoryId: String?): List<MobileBookmark> = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val cache = loadBookmarkCache(db)
        if (bookmarkCategoryId == RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID) {
            AndroidBookmarkPlayHistoryStore(db).topBookmarks(cache.bookmarks, query)
        } else {
            cache.bookmarks.filterBookmarks(query, bookmarkCategoryId)
        }
    }

    private fun loadBookmarkCache(db: SQLiteDatabase, enrich: Boolean = true): BookmarkCache {
        bookmarkCache?.takeIf { !enrich || it.enriched }?.let { return it }
        return synchronized(bookmarkCacheLock) {
            // Category counts only need saved identities. Defer catalogue lookups until cards are requested.
            val cache = bookmarkCache ?: BookmarkCache(
                categories = loadBookmarkCategoriesUncached(db),
                bookmarks = loadBookmarksUncached(db)
            ).also { bookmarkCache = it }
            if (!enrich || cache.enriched) cache
            else cache.copy(
                bookmarks = cache.bookmarks.withCachedBookmarkFallbacks(db),
                enriched = true
            ).also { bookmarkCache = it }
        }
    }

    fun invalidateCaches() {
        synchronized(bookmarkCacheLock) {
            bookmarkCache = null
            bookmarkIndexesEnsured = false
        }
        synchronized(metadataCacheLock) {
            imdbMetadataCache.clear()
        }
    }

    private fun invalidateBookmarkCache() {
        synchronized(bookmarkCacheLock) {
            bookmarkCache = null
        }
    }

    private fun ensureBookmarkIndexes(db: SQLiteDatabase) {
        if (bookmarkIndexesEnsured) {
            return
        }
        synchronized(bookmarkCacheLock) {
            if (bookmarkIndexesEnsured) {
                return
            }
            createIndexIfColumnsExist(db, "Account", "idx_android_account_name", listOf("accountName"))
            createIndexIfColumnsExist(db, "Bookmark", "idx_android_bookmark_category", listOf("categoryId"))
            createIndexIfColumnsExist(db, "BookmarkOrder", "idx_android_bookmark_order_bookmark", listOf("bookmark_db_id"))
            createIndexIfColumnsExist(db, "Category", "idx_android_category_account_id", listOf("accountId", "id"))
            createIndexIfColumnsExist(db, "Channel", "idx_android_channel_category_channel", listOf("categoryId", "channelId"))
            createIndexIfColumnsExist(db, "VodChannel", "idx_android_vod_channel_account_channel", listOf("accountId", "channelId"))
            createIndexIfColumnsExist(db, "SeriesChannel", "idx_android_series_channel_account_channel", listOf("accountId", "channelId"))
            bookmarkIndexesEnsured = true
        }
    }

    private fun createIndexIfColumnsExist(
        db: SQLiteDatabase,
        table: String,
        indexName: String,
        columns: List<String>
    ) {
        val existingColumns = tableColumns(db, table)
        if (columns.all { it in existingColumns }) {
            val columnList = columns.joinToString(", ") { quoteIdentifier(it) }
            db.execSQL(
                "CREATE INDEX IF NOT EXISTS ${quoteIdentifier(indexName)} ON ${quoteIdentifier(table)}($columnList)"
            )
        }
    }

    private fun loadBookmarkCategoriesUncached(db: SQLiteDatabase): List<MobileBookmarkCategory> {
        val categories = mutableListOf<MobileBookmarkCategory>()
        val total = db.rawQuery("SELECT COUNT(*) FROM Bookmark", null).use { cursor ->
            if (cursor.moveToFirst()) cursor.getInt(0) else 0
        }
        categories += MobileBookmarkCategory(null, "All", total)
        db.rawQuery(
            """
            SELECT bc.id, bc.name, COUNT(b.id) AS itemCount
            FROM BookmarkCategory bc
            LEFT JOIN Bookmark b ON b.categoryId = CAST(bc.id AS TEXT)
            GROUP BY bc.id, bc.name
            ORDER BY bc.id
            """.trimIndent(),
            null
        ).use { cursor ->
            while (cursor.moveToNext()) {
                categories += MobileBookmarkCategory(
                    id = cursor.string("id"),
                    name = cursor.string("name").ifBlank { "Untitled" },
                    itemCount = cursor.int("itemCount")
                )
            }
        }
        return categories
    }

    private fun loadBookmarksUncached(db: SQLiteDatabase): List<MobileBookmark> {
        val logoSelect = if (columnExists(db, "Bookmark", "logo")) "bm.logo AS bookmarkLogo" else "'' AS bookmarkLogo"
        val categoryJsonSelect = if (columnExists(db, "Bookmark", "categoryJson")) "bm.categoryJson" else "'' AS categoryJson"
        val channelJsonSelect = if (columnExists(db, "Bookmark", "channelJson")) "bm.channelJson" else "'' AS channelJson"
        val vodJsonSelect = if (columnExists(db, "Bookmark", "vodJson")) "bm.vodJson" else "'' AS vodJson"
        val seriesJsonSelect = if (columnExists(db, "Bookmark", "seriesJson")) "bm.seriesJson" else "'' AS seriesJson"
        val bookmarks = db.rawQuery(
            """
            SELECT bm.id, COALESCE(acc.id, 0) AS accountId, bm.accountName, bm.categoryId, bm.categoryTitle,
                bm.channelId, bm.channelName, bm.cmd, bm.accountAction, $categoryJsonSelect, $logoSelect,
                bm.drmType AS bookmarkDrmType, bm.drmLicenseUrl AS bookmarkDrmLicenseUrl,
                bm.clearKeysJson AS bookmarkClearKeysJson, bm.inputstreamaddon AS bookmarkInputstreamaddon,
                bm.manifestType AS bookmarkManifestType,
                $channelJsonSelect, $vodJsonSelect, $seriesJsonSelect
            FROM Bookmark bm
            LEFT JOIN Account acc ON acc.accountName = bm.accountName
            LEFT JOIN (SELECT bookmark_db_id, MIN(display_order) AS display_order FROM BookmarkOrder GROUP BY bookmark_db_id) bo ON bo.bookmark_db_id = CAST(bm.id AS TEXT)
            ORDER BY COALESCE(bo.display_order, bm.id), bm.accountName COLLATE NOCASE, bm.categoryTitle COLLATE NOCASE, bm.channelName COLLATE NOCASE
            """.trimIndent(),
            null
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(cursor.toBookmark())
                }
            }
        }
        return bookmarks
    }

    private fun List<MobileBookmark>.withCachedBookmarkFallbacks(db: SQLiteDatabase): List<MobileBookmark> {
        val cacheEnabledByAccount = map { it.accountName }.distinct()
            .associateWith { accountCacheEnabled(db, it) }
        val targets = filter {
            it.catalogCacheEnabledAtSave != false && cacheEnabledByAccount[it.accountName] == true &&
                it.needsBookmarkFallback() && it.bookmarkFallbackKey() != null
        }
        if (targets.isEmpty()) {
            return this
        }

        ensureBookmarkIndexes(db)
        val fallbacks = mutableMapOf<BookmarkFallbackKey, BookmarkRenderData>()
        listOf(BrowseMode.LIVE, BrowseMode.VOD, BrowseMode.SERIES).forEach { mode ->
            fallbacks += loadCachedBookmarkFallbacks(db, mode, targets.filter { it.mode == mode })
        }
        if (fallbacks.isEmpty()) {
            return this
        }

        return map { bookmark ->
            if (bookmark.catalogCacheEnabledAtSave == false || cacheEnabledByAccount[bookmark.accountName] != true) {
                return@map bookmark
            }
            val key = bookmark.bookmarkFallbackKey()
            val fallback = if (key == null) null else fallbacks[key]
            if (fallback == null) {
                bookmark
            } else {
                bookmark.copy(
                    logo = firstNonBlank(bookmark.logo, fallback.logo),
                    drmType = firstNonBlank(bookmark.drmType, fallback.drmType),
                    drmLicenseUrl = firstNonBlank(bookmark.drmLicenseUrl, fallback.drmLicenseUrl),
                    clearKeysJson = firstNonBlank(bookmark.clearKeysJson, fallback.clearKeysJson),
                    inputstreamAddon = firstNonBlank(bookmark.inputstreamAddon, fallback.inputstreamaddon),
                    manifestType = firstNonBlank(bookmark.manifestType, fallback.manifestType)
                )
            }
        }
    }

    private fun loadCachedBookmarkFallbacks(
        db: SQLiteDatabase,
        mode: BrowseMode,
        bookmarks: List<MobileBookmark>
    ): Map<BookmarkFallbackKey, BookmarkRenderData> {
        if (bookmarks.isEmpty()) {
            return emptyMap()
        }
        val fallback = mutableMapOf<BookmarkFallbackKey, BookmarkRenderData>()
        bookmarks.groupBy { it.accountId }.forEach { (accountId, accountBookmarks) ->
            if (accountId <= 0) {
                return@forEach
            }
            accountBookmarks.map { it.channelId }
                .filter { it.isNotBlank() }
                .distinct()
                .chunked(BOOKMARK_FALLBACK_CHUNK_SIZE)
                .forEach { channelIds ->
                    val placeholders = channelIds.joinToString(",") { "?" }
                    val args = arrayOf(accountId.toString(), *channelIds.toTypedArray())
                    db.rawQuery(bookmarkFallbackSql(mode, placeholders), args).use { cursor ->
                        while (cursor.moveToNext()) {
                            fallback.mergeBookmarkFallback(mode, cursor)
                        }
                    }
                }
        }
        return fallback
    }

    private fun bookmarkFallbackSql(mode: BrowseMode, channelPlaceholders: String): String =
        when (mode) {
            BrowseMode.LIVE -> """
                SELECT CAST(cat.accountId AS INTEGER) AS accountId, ch.channelId, ch.logo,
                    ch.drmType, ch.drmLicenseUrl, ch.clearKeysJson, ch.inputstreamaddon, ch.manifestType
                FROM Channel ch
                JOIN Category cat ON ch.categoryId = CAST(cat.id AS TEXT)
                WHERE cat.accountId = ? AND ch.channelId IN ($channelPlaceholders)
                ORDER BY ch.id
            """
            BrowseMode.VOD -> bookmarkVodSeriesFallbackSql("VodChannel", channelPlaceholders)
            BrowseMode.SERIES -> bookmarkVodSeriesFallbackSql("SeriesChannel", channelPlaceholders)
        }.trimIndent()

    private fun bookmarkVodSeriesFallbackSql(table: String, channelPlaceholders: String): String =
        """
        SELECT CAST(accountId AS INTEGER) AS accountId, channelId, logo,
            drmType, drmLicenseUrl, clearKeysJson, inputstreamaddon, manifestType
        FROM ${quoteIdentifier(table)}
        WHERE accountId = ? AND channelId IN ($channelPlaceholders)
        ORDER BY id
        """.trimIndent()

    private fun MutableMap<BookmarkFallbackKey, BookmarkRenderData>.mergeBookmarkFallback(
        mode: BrowseMode,
        cursor: Cursor
    ) {
        val key = BookmarkFallbackKey(
            mode = mode,
            accountId = cursor.long("accountId"),
            channelId = cursor.string("channelId")
        )
        getOrPut(key) { BookmarkRenderData() }.fillMissing(
            logo = cursor.string("logo"),
            drmType = cursor.string("drmType"),
            drmLicenseUrl = cursor.string("drmLicenseUrl"),
            clearKeysJson = cursor.string("clearKeysJson"),
            inputstreamaddon = cursor.string("inputstreamaddon"),
            manifestType = cursor.string("manifestType")
        )
    }

    override suspend fun toggleBookmark(item: MobileBrowseItem, bookmarkCategoryId: String?): Boolean = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val existingId = findBookmarkId(db, item.accountName, item.channelId, item.mode)
        val supportsLogo = columnExists(db, "Bookmark", "logo")
        val bookmarked = if (existingId != null) {
            removeBookmark(existingId)
            false
        } else {
            validateBookmarkCategory(db, bookmarkCategoryId)
            db.insertOrThrow(
                "Bookmark",
                null,
                ContentValues().apply {
                    put("accountName", item.accountName)
                    put("categoryTitle", item.categoryTitle)
                    put("channelId", item.channelId)
                    put("channelName", item.name)
                    put("cmd", item.command)
                    if (supportsLogo) {
                        put("logo", item.logo)
                    }
                    // A provider category is not a user-created bookmark group.
                    if (bookmarkCategoryId.isNullOrBlank()) {
                        putNull("categoryId")
                    } else {
                        put("categoryId", bookmarkCategoryId)
                    }
                    put("accountAction", item.mode.accountAction())
                    put("drmType", item.drmType)
                    put("drmLicenseUrl", item.drmLicenseUrl)
                    put("clearKeysJson", item.clearKeysJson)
                    put("inputstreamaddon", item.inputstreamAddon)
                    put("manifestType", item.manifestType)
                    put("categoryJson", JSONObject().put("dbId", item.categoryRowId.toString())
                        .put("categoryId", item.categoryProviderId)
                        .put("title", item.categoryTitle)
                        .put("catalogCacheEnabledAtSave", accountCacheEnabled(db, item.accountName))
                        .toString())
                    put("channelJson", JSONObject().apply {
                        put("channelId", item.channelId)
                        put("name", item.name)
                        put("cmd", item.command)
                        put("logo", item.logo)
                        put("drmType", item.drmType)
                        put("drmLicenseUrl", item.drmLicenseUrl)
                        put("clearKeysJson", item.clearKeysJson)
                        put("inputstreamaddon", item.inputstreamAddon)
                        put("manifestType", item.manifestType)
                    }.toString())
                    put("vodJson", "")
                    put("seriesJson", "")
                }
            )
            true
        }
        invalidateBookmarkCache()
        bookmarked
    }

    override suspend fun moveBookmark(bookmarkId: Long, bookmarkCategoryId: String?): Unit = withContext(Dispatchers.IO) {
        require(bookmarkId > 0) { "Only saved bookmarks can be moved" }
        val db = databaseHelper.writableDatabase
        db.beginTransaction()
        try {
            validateBookmarkCategory(db, bookmarkCategoryId)
            val values = ContentValues().apply {
                if (bookmarkCategoryId.isNullOrBlank()) putNull("categoryId") else put("categoryId", bookmarkCategoryId)
            }
            check(db.update("Bookmark", values, "id = ?", arrayOf(bookmarkId.toString())) == 1) { "Bookmark no longer exists" }
            db.delete("BookmarkOrder", "bookmark_db_id = ? AND category_id IS NOT NULL", arrayOf(bookmarkId.toString()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        invalidateBookmarkCache()
    }

    private fun validateBookmarkCategory(db: SQLiteDatabase, id: String?) {
        if (id.isNullOrBlank()) return
        require(db.rawQuery("SELECT 1 FROM BookmarkCategory WHERE id = ? LIMIT 1", arrayOf(id)).use { it.moveToFirst() }) {
            "Bookmark category no longer exists"
        }
    }

    override suspend fun removeCachedCategories(
        accountId: Long,
        mode: BrowseMode,
        categoryRowIds: Set<Long>
    ): MobileCategoryCacheRemovalResult = withContext(Dispatchers.IO) {
        val rowIds = categoryRowIds
            .filter { it > 0 }
            .distinct()
        if (accountId <= 0 || rowIds.isEmpty()) {
            return@withContext MobileCategoryCacheRemovalResult(0, 0, 0)
        }

        val db = databaseHelper.writableDatabase
        db.beginTransaction()
        val result = try {
            val categories = loadRemovalCategories(db, accountId, mode, rowIds)
            val removedItems = if (categories.isEmpty()) {
                0
            } else {
                when (mode) {
                    BrowseMode.LIVE -> deleteRows(
                        db = db,
                        table = "Channel",
                        where = "categoryId IN (${placeholders(categories.size)})",
                        args = categories.map { it.rowId.toString() }
                    )
                    BrowseMode.VOD -> deleteRows(
                        db = db,
                        table = "VodChannel",
                        where = "accountId = ? AND categoryId IN (${placeholders(categories.size)})",
                        args = listOf(accountId.toString()) + categories.map { it.providerId }
                    )
                    BrowseMode.SERIES -> {
                        val args = listOf(accountId.toString()) + categories.map { it.providerId }
                        deleteRows(
                            db = db,
                            table = "SeriesChannel",
                            where = "accountId = ? AND categoryId IN (${placeholders(categories.size)})",
                            args = args
                        ) + deleteRows(
                            db = db,
                            table = "SeriesEpisode",
                            where = "accountId = ? AND categoryId IN (${placeholders(categories.size)})",
                            args = args
                        )
                    }
                }
            }
            val removedCategories = if (categories.isEmpty()) {
                0
            } else {
                deleteRows(
                    db = db,
                    table = mode.categoryTable(),
                    where = "accountId = ? AND id IN (${placeholders(categories.size)})",
                    args = listOf(accountId.toString()) + categories.map { it.rowId.toString() }
                )
            }
            db.setTransactionSuccessful()
            MobileCategoryCacheRemovalResult(
                requestedCategoryCount = rowIds.size,
                removedCategoryCount = removedCategories,
                removedItemCount = removedItems
            )
        } finally {
            db.endTransaction()
        }
        if (result.removedCategoryCount > 0 || result.removedItemCount > 0) db.execSQL("VACUUM")
        result
    }

    override suspend fun removeBookmark(bookmarkId: Long): Unit = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val bookmark = loadBookmarkCache(db).bookmarks.firstOrNull { it.rowId == bookmarkId }
        db.beginTransaction()
        try {
            bookmark?.let { AndroidBookmarkPlayHistoryStore(db).preserveSnapshot(it) }
            db.delete("BookmarkOrder", "bookmark_db_id = ?", arrayOf(bookmarkId.toString()))
            db.delete("Bookmark", "id = ?", arrayOf(bookmarkId.toString()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        invalidateBookmarkCache()
    }

    override suspend fun clearRecentlyPlayedBookmarks(): Unit = withContext(Dispatchers.IO) {
        AndroidBookmarkPlayHistoryStore(databaseHelper.writableDatabase).clear()
    }

    override suspend fun removeRecentlyPlayedBookmark(bookmark: MobileBookmark): Unit = withContext(Dispatchers.IO) {
        AndroidBookmarkPlayHistoryStore(databaseHelper.writableDatabase).remove(bookmark)
    }

    override suspend fun listWatchingNow(query: String): List<MobileWatchingNowItem> = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val items = loadVodWatchingNow(db) + loadSeriesWatchingNow(db)
        val normalizedQuery = query.trim()
        items
            .distinctBy { it.watchingNowIdentityKey() }
            .filter {
                normalizedQuery.isBlank() ||
                    it.title.contains(normalizedQuery, ignoreCase = true) ||
                    it.subtitle.contains(normalizedQuery, ignoreCase = true) ||
                    it.accountName.contains(normalizedQuery, ignoreCase = true)
            }
            .sortedByDescending { it.updatedAtEpochSeconds }
    }

    override suspend fun listWatchingNowEpisodes(item: MobileWatchingNowItem): List<MobileWatchingNowEpisode> = withContext(Dispatchers.IO) {
        if (item.mode != BrowseMode.SERIES) {
            return@withContext emptyList()
        }
        val db = databaseHelper.writableDatabase
        val account = AndroidSQLiteAccountRepository(databaseHelper)
            .listAccounts()
            .firstOrNull { it.id == item.accountId }
            ?: return@withContext emptyList()
        val cached = if (account.cacheEnabled) {
            loadSeriesEpisodesFromDb(db, item, exactCategory = true)
                .ifEmpty { loadSeriesEpisodesFromDb(db, item, exactCategory = false) }
                .ifEmpty { loadSeriesEpisodesFromSnapshot(db, item) }
        } else {
            emptyList()
        }
        if (cached.isNotEmpty() && cached.all { it.command.isNotBlank() }) {
            return@withContext cached.withWatchingMarker(db, item)
        }
        val fetched = runCatching {
            AndroidVodSeriesCatalogClient().fetchSeriesEpisodes(account, item.categoryProviderId, item.contentId)
        }.getOrDefault(emptyList())
        if (fetched.isNotEmpty()) {
            if (account.cacheEnabled) {
                saveFetchedSeriesEpisodes(db, item, fetched)
            }
            fetched.toWatchingNowEpisodes(item).withWatchingMarker(db, item)
        } else {
            cached.withWatchingMarker(db, item)
        }
    }

    override suspend fun enrichWatchingNowItem(item: MobileWatchingNowItem): MobileWatchingNowItem = withContext(Dispatchers.IO) {
        when (item.mode) {
            BrowseMode.VOD -> {
                val metadata = cachedMetadata(item.metadataCacheKey(buildVodMetadataHints(item))) {
                    runCatching {
                        metadataProvider.findMovieDetails(
                            title = item.title,
                            preferredImdbId = item.imdbIdCandidate(),
                            hints = buildVodMetadataHints(item)
                        )
                    }.getOrDefault(AndroidImdbMetadata())
                }
                item.mergeMetadata(metadata, replaceTitle = false)
            }
            BrowseMode.SERIES -> {
                val hints = buildSeriesMetadataHints(item, emptyList())
                val metadata = cachedMetadata(item.metadataCacheKey(hints)) {
                    runCatching {
                        metadataProvider.findSeriesDetails(
                            title = item.title,
                            preferredImdbId = item.imdbIdCandidate(),
                            hints = hints
                        )
                    }.getOrDefault(AndroidImdbMetadata())
                }
                item.mergeMetadata(metadata, replaceTitle = true)
            }
            BrowseMode.LIVE -> item
        }
    }

    override suspend fun enrichBrowseItem(item: MobileBrowseItem): MobileBrowseItem = withContext(Dispatchers.IO) {
        if (item.mode != BrowseMode.VOD) {
            return@withContext item
        }
        val enriched = enrichWatchingNowItem(
            MobileWatchingNowItem(
                rowId = item.rowId,
                accountId = item.accountId,
                accountName = item.accountName,
                mode = item.mode,
                title = item.name,
                subtitle = item.categoryTitle,
                command = item.command,
                logo = item.logo,
                categoryProviderId = item.categoryProviderId,
                categoryRowId = item.categoryRowId,
                contentId = item.channelId,
                plot = item.plot,
                releaseDate = item.releaseDate,
                rating = item.rating,
                duration = item.duration,
                genre = item.genre,
                imdbUrl = item.imdbUrl,
                backdrop = item.backdrop
            )
        )
        item.copy(
            name = enriched.title,
            logo = enriched.logo,
            backdrop = enriched.backdrop,
            plot = enriched.plot,
            releaseDate = enriched.releaseDate,
            rating = enriched.rating,
            duration = enriched.duration,
            genre = enriched.genre,
            imdbUrl = enriched.imdbUrl
        )
    }

    override suspend fun enrichSeriesDetails(
        series: MobileWatchingNowItem,
        episodes: List<MobileWatchingNowEpisode>
    ): MobileSeriesDetails = withContext(Dispatchers.IO) {
        if (series.mode != BrowseMode.SERIES) {
            return@withContext MobileSeriesDetails(series, episodes)
        }
        val hints = buildSeriesMetadataHints(series, episodes)
        val metadata = cachedMetadata(series.metadataCacheKey(hints)) {
            runCatching {
                metadataProvider.findSeriesDetails(
                    title = series.title,
                    preferredImdbId = series.imdbIdCandidate(),
                    hints = hints,
                    episodes = episodes.map {
                        AndroidEpisodeMetadata(
                            season = it.resolvedSeason(),
                            episodeNumber = it.resolvedEpisodeNumber()
                        )
                    }
                )
            }.getOrDefault(AndroidImdbMetadata())
        }
        MobileSeriesDetails(
            series = series.mergeMetadata(metadata, replaceTitle = true),
            episodes = episodes.mergeEpisodeMetadata(metadata.episodesMeta)
        )
    }

    private fun cachedMetadata(
        key: MetadataCacheKey,
        fetch: () -> AndroidImdbMetadata
    ): AndroidImdbMetadata {
        synchronized(metadataCacheLock) {
            imdbMetadataCache[key]?.let { return it }
        }
        val metadata = fetch()
        synchronized(metadataCacheLock) {
            imdbMetadataCache[key]?.let { return it }
            while (imdbMetadataCache.size >= MAX_IMDB_METADATA_CACHE_ENTRIES) {
                val oldest = imdbMetadataCache.keys.firstOrNull() ?: break
                imdbMetadataCache.remove(oldest)
            }
            imdbMetadataCache[key] = metadata
        }
        return metadata
    }

    private fun MobileWatchingNowItem.metadataCacheKey(hints: List<String>): MetadataCacheKey =
        MetadataCacheKey(
            mode = mode,
            title = title.trim().lowercase(),
            preferredImdbId = imdbIdCandidate().trim().lowercase(),
            categoryProviderId = categoryProviderId.trim(),
            contentId = contentId.trim(),
            hints = hints.map { it.trim().lowercase() }.filter { it.isNotBlank() }
        )

    override suspend fun markWatchingNowEpisode(episode: MobileWatchingNowEpisode): Unit = withContext(Dispatchers.IO) {
        if (episode.accountId <= 0 || episode.seriesId.isBlank()) {
            return@withContext
        }
        val db = databaseHelper.writableDatabase
        val updatedAt = System.currentTimeMillis() / 1000L
        val episodeId = episode.episodeId.ifBlank { episode.rowId.toString() }
        val values = ContentValues().apply {
            put("mode", "series")
            put("episodeId", episodeId)
            put("episodeName", episode.title)
            put("season", episode.resolvedSeason())
            put("episodeNum", episode.resolvedEpisodeNumber().toIntOrNull() ?: 0)
            put("updatedAt", updatedAt)
            put("source", "android")
            put("seriesEpisodeSnapshot", episode.toWatchStateSnapshot().toString())
        }
        val updated = db.update(
            "SeriesWatchState",
            values,
            "accountId = ? AND categoryId = ? AND seriesId = ?",
            arrayOf(episode.accountId.toString(), episode.categoryProviderId, episode.seriesId)
        )
        if (updated == 0) {
            values.put("accountId", episode.accountId.toString())
            values.put("categoryId", episode.categoryProviderId)
            values.put("seriesId", episode.seriesId)
            db.insert("SeriesWatchState", null, values)
        }
        upsertSeriesWatchingNowSnapshot(db, episode, updatedAt)
    }

    override suspend fun clearWatchingNowEpisode(episode: MobileWatchingNowEpisode): Unit = withContext(Dispatchers.IO) {
        if (episode.accountId <= 0 || episode.seriesId.isBlank()) {
            return@withContext
        }
        val db = databaseHelper.writableDatabase
        db.delete(
            "SeriesWatchState",
            "accountId = ? AND categoryId = ? AND seriesId = ?",
            arrayOf(episode.accountId.toString(), episode.categoryProviderId, episode.seriesId)
        )
        db.delete(
            "SeriesWatchingNowSnapshot",
            "accountId = ? AND categoryId = ? AND seriesId = ?",
            arrayOf(episode.accountId.toString(), episode.categoryProviderId, episode.seriesId)
        )
    }

    override suspend fun removeWatchingNow(item: MobileWatchingNowItem): Unit = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        when (item.mode) {
            BrowseMode.VOD -> {
                db.delete("VodWatchState", "id = ?", arrayOf(item.rowId.toString()))
            }
            BrowseMode.SERIES -> {
                val accountId = item.accountId.toString()
                val seriesId = item.contentId
                if (accountId.isNotBlank() && seriesId.isNotBlank()) {
                    db.delete(
                        "SeriesWatchingNowSnapshot",
                        "accountId = ? AND seriesId = ?",
                        arrayOf(accountId, seriesId)
                    )
                    db.delete(
                        "SeriesWatchState",
                        "accountId = ? AND seriesId = ?",
                        arrayOf(accountId, seriesId)
                    )
                }
            }
            BrowseMode.LIVE -> Unit
        }
    }

    private suspend fun ensureNonLiveCategoryLoaded(
        db: SQLiteDatabase,
        accountId: Long,
        mode: BrowseMode,
        category: MobileBrowseCategory
    ): Boolean {
        val catalogMode = mode.toCatalogMode() ?: return false
        if (category.providerId.isBlank() || isVodSeriesChannelCacheFresh(db, accountId, mode, category.providerId)) {
            return false
        }
        val account = AndroidSQLiteAccountRepository(databaseHelper)
            .listAccounts()
            .firstOrNull { it.id == accountId }
            ?: return false
        if (!account.cacheEnabled) {
            return false
        }
        if (account.type != MobileAccountType.XTREME_API && account.type != MobileAccountType.STALKER_PORTAL) {
            return false
        }
        val channels = runCatching {
            AndroidVodSeriesCatalogClient().fetchChannels(account, catalogMode, category.providerId)
        }.getOrDefault(emptyList())
        if (channels.isEmpty()) {
            return false
        }
        saveVodSeriesChannels(db, account, mode, category.providerId, channels)
        return true
    }

    private suspend fun ensureLiveCategoryLoaded(
        accountId: Long,
        category: MobileBrowseCategory
    ): Boolean {
        if (category.itemCount > 0 || category.providerId.isBlank() || category.providerId == "all") {
            return false
        }
        val account = AndroidSQLiteAccountRepository(databaseHelper)
            .listAccounts()
            .firstOrNull { it.id == accountId }
            ?: return false
        if (!account.cacheEnabled) {
            return false
        }
        if (account.type != MobileAccountType.STALKER_PORTAL) {
            return false
        }
        return runCatching {
            AndroidStalkerCacheReloader(databaseHelper).fetchAndSaveLiveCategory(
                account = account,
                categoryRowId = category.rowId,
                categoryProviderId = category.providerId
            )
        }.getOrDefault(0) > 0
    }

    private fun isVodSeriesChannelCacheFresh(
        db: SQLiteDatabase,
        accountId: Long,
        mode: BrowseMode,
        categoryProviderId: String
    ): Boolean {
        val table = when (mode) {
            BrowseMode.VOD -> "VodChannel"
            BrowseMode.SERIES -> "SeriesChannel"
            BrowseMode.LIVE -> return false
        }
        db.rawQuery(
            "SELECT COUNT(*), COALESCE(MAX(cachedAt), 0) FROM ${quoteIdentifier(table)} WHERE accountId = ? AND categoryId = ?",
            arrayOf(accountId.toString(), categoryProviderId)
        ).use { cursor ->
            if (!cursor.moveToFirst()) {
                return false
            }
            val count = cursor.getInt(0)
            val cachedAt = cursor.getLong(1)
            if (count <= 0 || cachedAt <= 0) {
                return false
            }
            val maxAgeMs = cacheExpiryDays(db) * MILLIS_PER_DAY
            return System.currentTimeMillis() - cachedAt <= maxAgeMs
        }
    }

    private fun saveVodSeriesChannels(
        db: SQLiteDatabase,
        account: MobileAccount,
        mode: BrowseMode,
        categoryProviderId: String,
        channels: List<AndroidPortalChannel>
    ) {
        val accountId = requireNotNull(account.id)
        val table = when (mode) {
            BrowseMode.VOD -> "VodChannel"
            BrowseMode.SERIES -> "SeriesChannel"
            BrowseMode.LIVE -> return
        }
        val cachedAt = System.currentTimeMillis()
        db.beginTransaction()
        try {
            db.delete(table, "accountId = ? AND categoryId = ?", arrayOf(accountId.toString(), categoryProviderId))
            channels.forEach { channel ->
                db.insert(
                    table,
                    null,
                    ContentValues().apply {
                        put("channelId", channel.channelId)
                        put("categoryId", categoryProviderId)
                        put("accountId", accountId.toString())
                        put("name", channel.name)
                        put("number", channel.number)
                        put("cmd", channel.command)
                        put("cmd_1", "")
                        put("cmd_2", "")
                        put("cmd_3", "")
                        put("logo", channel.logo)
                        put("censored", channel.censored)
                        put("status", channel.status)
                        put("hd", channel.hd)
                        put("drmType", "")
                        put("drmLicenseUrl", "")
                        put("clearKeysJson", "")
                        put("inputstreamaddon", "")
                        put("manifestType", "")
                        put("extraJson", channel.extraJson)
                        put("cachedAt", cachedAt)
                    }
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun loadAccounts(db: SQLiteDatabase): List<BrowseAccountOption> =
        db.rawQuery(
            """
            SELECT id, accountName, type
            FROM Account
            ORDER BY CASE WHEN LOWER(COALESCE(pinToTop, '0')) IN ('1', 'true', 'yes') THEN 1 ELSE 0 END DESC,
                accountName COLLATE NOCASE
            """.trimIndent(),
            null
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        BrowseAccountOption(
                            id = cursor.long("id"),
                            name = cursor.string("accountName"),
                            type = cursor.string("type").toMobileAccountTypeOrNull()
                        )
                    )
                }
            }
        }

    private fun loadFilterConfig(db: SQLiteDatabase): FilterConfig =
        db.rawQuery(
            """
            SELECT filterCategoriesList, filterChannelsList, pauseFiltering
            FROM Configuration
            ORDER BY id
            LIMIT 1
            """.trimIndent(),
            null
        ).use { cursor ->
            if (!cursor.moveToFirst()) {
                FilterConfig()
            } else {
                FilterConfig(
                    categoryTerms = cursor.string("filterCategoriesList").csvTerms(),
                    channelTerms = cursor.string("filterChannelsList").csvTerms(),
                    paused = cursor.string("pauseFiltering").isTruthy()
                )
            }
        }

    private fun loadCachedAccountIds(db: SQLiteDatabase, mode: BrowseMode): Set<Long> {
        val table = when (mode) {
            BrowseMode.LIVE -> "Category"
            BrowseMode.VOD -> "VodCategory"
            BrowseMode.SERIES -> "SeriesCategory"
        }
        return db.rawQuery(
            "SELECT DISTINCT accountId FROM ${quoteIdentifier(table)}",
            null
        ).use { cursor ->
            buildSet {
                while (cursor.moveToNext()) {
                    cursor.string("accountId").toLongOrNull()?.let(::add)
                }
            }
        }
    }

    private fun loadCategories(db: SQLiteDatabase, accountId: Long, mode: BrowseMode): List<MobileBrowseCategory> {
        val sql = when (mode) {
            BrowseMode.LIVE -> """
                SELECT cat.id, cat.categoryId, cat.accountId, cat.title, COUNT(ch.id) AS itemCount
                FROM Category cat
                LEFT JOIN Channel ch ON ch.categoryId = CAST(cat.id AS TEXT)
                WHERE cat.accountId = ?
                GROUP BY cat.id, cat.categoryId, cat.accountId, cat.title
                ORDER BY cat.id
            """
            BrowseMode.VOD -> """
                SELECT cat.id, cat.categoryId, cat.accountId, cat.title, COUNT(ch.id) AS itemCount
                FROM VodCategory cat
                LEFT JOIN VodChannel ch ON ch.categoryId = cat.categoryId AND ch.accountId = cat.accountId
                WHERE cat.accountId = ?
                GROUP BY cat.id, cat.categoryId, cat.accountId, cat.title
                ORDER BY cat.id
            """
            BrowseMode.SERIES -> """
                SELECT cat.id, cat.categoryId, cat.accountId, cat.title, COUNT(ch.id) AS itemCount
                FROM SeriesCategory cat
                LEFT JOIN SeriesChannel ch ON ch.categoryId = cat.categoryId AND ch.accountId = cat.accountId
                WHERE cat.accountId = ?
                GROUP BY cat.id, cat.categoryId, cat.accountId, cat.title
                ORDER BY cat.id
            """
        }
        return db.rawQuery(sql.trimIndent(), arrayOf(accountId.toString())).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        MobileBrowseCategory(
                            rowId = cursor.long("id"),
                            providerId = cursor.string("categoryId"),
                            accountId = cursor.string("accountId").toLongOrNull() ?: accountId,
                            title = cursor.string("title").ifBlank { "Untitled" },
                            itemCount = cursor.int("itemCount")
                        )
                    )
                }
            }
        }
    }

    private fun loadItems(
        db: SQLiteDatabase,
        accountId: Long,
        mode: BrowseMode,
        categoryRowId: Long,
        query: String
    ): List<MobileBrowseItem> {
        val category = categoryByRowId(db, mode, categoryRowId) ?: return emptyList()
        val args = mutableListOf<String>()
        val sql = when (mode) {
            BrowseMode.LIVE -> {
                args += categoryRowId.toString()
                buildItemQuery(
                    select = """
                        SELECT ch.id, CAST(cat.accountId AS INTEGER) AS accountId, acc.accountName, cat.id AS categoryRowId,
                            cat.categoryId, cat.title AS categoryTitle, ch.channelId, ch.name, ch.number, ch.cmd,
                            ch.logo, ch.drmType, ch.drmLicenseUrl, ch.clearKeysJson, ch.inputstreamaddon, ch.manifestType,
                            ch.hd, ch.extraJson, bm.id AS bookmarkId
                        FROM Channel ch
                        JOIN Category cat ON ch.categoryId = CAST(cat.id AS TEXT)
                        JOIN Account acc ON CAST(cat.accountId AS INTEGER) = acc.id
                        LEFT JOIN Bookmark bm ON bm.accountName = acc.accountName AND bm.channelId = ch.channelId AND bm.accountAction = ?
                        WHERE cat.id = ?
                    """,
                    query = query,
                    args = args,
                    mode = mode
                )
            }
            BrowseMode.VOD -> {
                args += accountId.toString()
                args += category.providerId
                buildItemQuery(
                    select = """
                        SELECT ch.id, CAST(ch.accountId AS INTEGER) AS accountId, acc.accountName, cat.id AS categoryRowId,
                            cat.categoryId, cat.title AS categoryTitle, ch.channelId, ch.name, ch.number, ch.cmd,
                            ch.logo, ch.drmType, ch.drmLicenseUrl, ch.clearKeysJson, ch.inputstreamaddon, ch.manifestType,
                            ch.hd, ch.extraJson, bm.id AS bookmarkId
                        FROM VodChannel ch
                        JOIN Account acc ON CAST(ch.accountId AS INTEGER) = acc.id
                        JOIN VodCategory cat ON cat.accountId = ch.accountId AND cat.categoryId = ch.categoryId
                        LEFT JOIN Bookmark bm ON bm.accountName = acc.accountName AND bm.channelId = ch.channelId AND bm.accountAction = ?
                        WHERE ch.accountId = ? AND ch.categoryId = ?
                    """,
                    query = query,
                    args = args,
                    mode = mode
                )
            }
            BrowseMode.SERIES -> {
                args += accountId.toString()
                args += category.providerId
                buildItemQuery(
                    select = """
                        SELECT ch.id, CAST(ch.accountId AS INTEGER) AS accountId, acc.accountName, cat.id AS categoryRowId,
                            cat.categoryId, cat.title AS categoryTitle, ch.channelId, ch.name, ch.number, ch.cmd,
                            ch.logo, ch.drmType, ch.drmLicenseUrl, ch.clearKeysJson, ch.inputstreamaddon, ch.manifestType,
                            ch.hd, ch.extraJson, bm.id AS bookmarkId
                        FROM SeriesChannel ch
                        JOIN Account acc ON CAST(ch.accountId AS INTEGER) = acc.id
                        JOIN SeriesCategory cat ON cat.accountId = ch.accountId AND cat.categoryId = ch.categoryId
                        LEFT JOIN Bookmark bm ON bm.accountName = acc.accountName AND bm.channelId = ch.channelId AND bm.accountAction = ?
                        WHERE ch.accountId = ? AND ch.categoryId = ?
                    """,
                    query = query,
                    args = args,
                    mode = mode
                )
            }
        }
        args.add(0, mode.accountAction())
        return db.rawQuery(sql, args.toTypedArray()).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(cursor.toBrowseItem(mode))
                }
            }
        }
    }

    private fun buildItemQuery(select: String, query: String, args: MutableList<String>, mode: BrowseMode): String {
        if (query.isNotBlank()) {
            val pattern = "%${query.trim()}%"
            args += pattern
            args += pattern
        }
        return buildString {
            append(select.trimIndent())
            if (query.isNotBlank()) {
                append(" AND (ch.name LIKE ? OR ch.number LIKE ?)")
            }
            append(" ORDER BY CASE WHEN bm.id IS NULL THEN 1 ELSE 0 END, ch.id")
        }
    }

    private fun categoryByRowId(db: SQLiteDatabase, mode: BrowseMode, rowId: Long): MobileBrowseCategory? {
        val table = when (mode) {
            BrowseMode.LIVE -> "Category"
            BrowseMode.VOD -> "VodCategory"
            BrowseMode.SERIES -> "SeriesCategory"
        }
        return db.rawQuery(
            "SELECT id, categoryId, accountId, title FROM ${quoteIdentifier(table)} WHERE id = ?",
            arrayOf(rowId.toString())
        ).use { cursor ->
            if (!cursor.moveToFirst()) {
                null
            } else {
                MobileBrowseCategory(
                    rowId = cursor.long("id"),
                    providerId = cursor.string("categoryId"),
                    accountId = cursor.string("accountId").toLongOrNull() ?: 0,
                    title = cursor.string("title")
                )
            }
        }
    }

    private fun loadRemovalCategories(
        db: SQLiteDatabase,
        accountId: Long,
        mode: BrowseMode,
        rowIds: List<Long>
    ): List<CategoryRemovalRow> {
        if (rowIds.isEmpty()) {
            return emptyList()
        }
        return db.rawQuery(
            """
            SELECT id, categoryId
            FROM ${quoteIdentifier(mode.categoryTable())}
            WHERE accountId = ? AND id IN (${placeholders(rowIds.size)})
            """.trimIndent(),
            (listOf(accountId.toString()) + rowIds.map { it.toString() }).toTypedArray()
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        CategoryRemovalRow(
                            rowId = cursor.long("id"),
                            providerId = cursor.string("categoryId").trim()
                        )
                    )
                }
            }
        }
    }

    private fun deleteRows(
        db: SQLiteDatabase,
        table: String,
        where: String,
        args: List<String>
    ): Int {
        if (args.isEmpty()) {
            return 0
        }
        return db.delete(table, where, args.toTypedArray())
    }

    private fun loadVodWatchingNow(db: SQLiteDatabase): List<MobileWatchingNowItem> =
        db.rawQuery(
            """
            SELECT v.id, CAST(v.accountId AS INTEGER) AS accountId, acc.accountName, v.vodName,
                v.categoryId, v.vodId, v.vodCmd, v.vodLogo, v.updatedAt,
                vc.extraJson AS vodExtraJson
            FROM VodWatchState v
            LEFT JOIN Account acc ON CAST(v.accountId AS INTEGER) = acc.id
            LEFT JOIN VodChannel vc ON vc.accountId = v.accountId
                AND vc.categoryId = v.categoryId
                AND vc.channelId = v.vodId
            ORDER BY v.updatedAt DESC
            """.trimIndent(),
            null
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    val extra = jsonObjectOrNull(cursor.string("vodExtraJson"))
                    add(
                        MobileWatchingNowItem(
                            rowId = cursor.long("id"),
                            accountId = cursor.long("accountId"),
                            accountName = cursor.string("accountName"),
                            mode = BrowseMode.VOD,
                            title = cursor.string("vodName").ifBlank { "Untitled VOD" },
                            subtitle = cursor.string("accountName"),
                            command = cursor.string("vodCmd"),
                            logo = cursor.string("vodLogo"),
                            updatedAtEpochSeconds = cursor.long("updatedAt"),
                            categoryProviderId = cursor.string("categoryId"),
                            contentId = cursor.string("vodId"),
                            plot = extra?.firstCleanString("plot", "description", "overview").orEmpty(),
                            releaseDate = extra?.firstCleanString("releaseDate", "release_date", "released", "year").orEmpty(),
                            rating = extra?.firstCleanString("rating", "rating_imdb").orEmpty(),
                            duration = extra?.firstCleanString("duration", "runtime", "time").orEmpty(),
                            genre = extra?.firstCleanString("genre").orEmpty(),
                            imdbUrl = extra?.firstCleanString("imdbUrl").orEmpty()
                        )
                    )
                }
            }
        }

    private fun loadSeriesWatchingNow(db: SQLiteDatabase): List<MobileWatchingNowItem> {
        val fromWatchState = db.rawQuery(
            """
            SELECT sw.id, CAST(sw.accountId AS INTEGER) AS accountId, acc.accountName,
                sw.categoryId, sw.seriesId, sw.updatedAt,
                sw.seriesChannelSnapshot, sw.seriesEpisodeSnapshot,
                s.id AS snapshotId, s.categoryDbId, s.seriesTitle, s.seriesPoster,
                sc.id AS resolvedSeriesRowId, sc.name AS cachedSeriesTitle,
                sc.logo AS cachedSeriesPoster, sc.extraJson AS seriesExtraJson,
                cat.id AS resolvedCategoryRowId
            FROM SeriesWatchState sw
            JOIN (
                SELECT accountId, seriesId, MAX(updatedAt) AS latestUpdatedAt
                FROM SeriesWatchState
                WHERE COALESCE(seriesId, '') <> ''
                GROUP BY accountId, seriesId
            ) latest ON latest.accountId = sw.accountId
                AND latest.seriesId = sw.seriesId
                AND latest.latestUpdatedAt = sw.updatedAt
            LEFT JOIN Account acc ON CAST(sw.accountId AS INTEGER) = acc.id
            LEFT JOIN SeriesWatchingNowSnapshot s ON s.accountId = sw.accountId
                AND s.categoryId = sw.categoryId
                AND s.seriesId = sw.seriesId
            LEFT JOIN SeriesChannel sc ON sc.accountId = sw.accountId
                AND sc.categoryId = sw.categoryId
                AND sc.channelId = sw.seriesId
            LEFT JOIN SeriesCategory cat ON cat.accountId = sw.accountId
                AND cat.categoryId = sw.categoryId
            ORDER BY sw.updatedAt DESC
            """.trimIndent(),
            null
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    val channelSnapshot = cursor.titleLogoFromJson("seriesChannelSnapshot")
                    val episodeSnapshot = cursor.titleLogoFromJson("seriesEpisodeSnapshot")
                    val extra = jsonObjectOrNull(cursor.string("seriesExtraJson"))
                    val title = firstNonBlank(
                        cursor.string("seriesTitle"),
                        cursor.string("cachedSeriesTitle"),
                        channelSnapshot.title,
                        episodeSnapshot.seriesTitle,
                        episodeSnapshot.title,
                        cursor.string("seriesId"),
                        "Untitled Series"
                    )
                    val seriesId = cursor.string("seriesId")
                    val hasResolvedSeriesInfo = cursor.long("snapshotId") > 0 ||
                        cursor.long("resolvedSeriesRowId") > 0 ||
                        firstNonBlank(
                            cursor.string("seriesTitle"),
                            cursor.string("cachedSeriesTitle"),
                            channelSnapshot.title,
                            episodeSnapshot.seriesTitle
                        ).isNotBlank()
                    if (seriesId.isNotBlank() && seriesId.all { it.isDigit() } && !hasResolvedSeriesInfo) {
                        continue
                    }
                    val logo = firstNonBlank(
                        cursor.string("seriesPoster"),
                        cursor.string("cachedSeriesPoster"),
                        channelSnapshot.logo,
                        episodeSnapshot.logo
                    )
                    add(
                        MobileWatchingNowItem(
                            rowId = cursor.long("id"),
                            accountId = cursor.long("accountId"),
                            accountName = cursor.string("accountName"),
                            mode = BrowseMode.SERIES,
                            title = title,
                            subtitle = cursor.string("accountName"),
                            logo = logo,
                            updatedAtEpochSeconds = cursor.long("updatedAt"),
                            categoryProviderId = cursor.string("categoryId"),
                            categoryRowId = cursor.long("resolvedCategoryRowId").takeIf { it > 0 }
                                ?: cursor.string("categoryDbId").toLongOrNull()
                                ?: 0,
                            contentId = cursor.string("seriesId"),
                            plot = extra?.firstCleanString("plot", "description", "overview").orEmpty(),
                            releaseDate = extra?.firstCleanString("releaseDate", "release_date", "released", "year").orEmpty(),
                            rating = extra?.firstCleanString("rating", "rating_imdb").orEmpty(),
                            duration = extra?.firstCleanString("duration", "runtime", "time").orEmpty(),
                            genre = extra?.firstCleanString("genre").orEmpty(),
                            imdbUrl = extra?.firstCleanString("imdbUrl").orEmpty()
                        )
                    )
                }
            }
        }
        return fromWatchState.distinctBy { it.watchingNowIdentityKey() }
    }

    private fun loadSeriesEpisodesFromDb(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem,
        exactCategory: Boolean
    ): List<MobileWatchingNowEpisode> {
        val args = mutableListOf(item.accountId.toString(), item.contentId)
        val categoryClause = if (exactCategory && item.categoryProviderId.isNotBlank()) {
            args += item.categoryProviderId
            "AND categoryId = ?"
        } else {
            ""
        }
        return db.rawQuery(
            """
            SELECT id, accountId, categoryId, seriesId, channelId, name, cmd, logo, season, episodeNum,
                description, releaseDate, rating, duration, extraJson
            FROM SeriesEpisode
            WHERE accountId = ? AND seriesId = ? $categoryClause
            ORDER BY CAST(NULLIF(season, '') AS INTEGER), CAST(NULLIF(episodeNum, '') AS INTEGER), name COLLATE NOCASE
            """.trimIndent(),
            args.toTypedArray()
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        MobileWatchingNowEpisode(
                            rowId = cursor.long("id"),
                            parentRowId = item.rowId,
                            accountId = item.accountId,
                            accountName = item.accountName,
                            seriesId = item.contentId,
                            seriesTitle = item.title,
                            categoryProviderId = cursor.string("categoryId").ifBlank { item.categoryProviderId },
                            categoryRowId = item.categoryRowId,
                            episodeId = cursor.string("channelId"),
                            title = cursor.string("name").ifBlank { cursor.string("channelId") },
                            season = cursor.string("season"),
                            episodeNumber = cursor.string("episodeNum"),
                            command = cursor.string("cmd"),
                            logo = cursor.string("logo"),
                            plot = cursor.string("description"),
                            releaseDate = cursor.string("releaseDate"),
                            rating = cursor.string("rating"),
                            duration = cursor.string("duration")
                        )
                    )
                }
            }
        }
    }

    private fun loadSeriesEpisodesFromSnapshot(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem
    ): List<MobileWatchingNowEpisode> {
        val exact = loadSnapshotPayload(db, item, exactCategory = true)
        val payload = exact ?: loadSnapshotPayload(db, item, exactCategory = false) ?: return emptyList()
        return parseWatchingNowEpisodesPayload(payload, item)
    }

    private fun loadSnapshotPayload(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem,
        exactCategory: Boolean
    ): String? {
        val args = mutableListOf(item.accountId.toString(), item.contentId)
        val categoryClause = if (exactCategory && item.categoryProviderId.isNotBlank()) {
            args += item.categoryProviderId
            "AND categoryId = ?"
        } else {
            ""
        }
        return db.rawQuery(
            """
            SELECT episodesJson
            FROM SeriesWatchingNowSnapshot
            WHERE accountId = ? AND seriesId = ? $categoryClause
                AND COALESCE(episodesJson, '') <> ''
            ORDER BY updatedAt DESC
            LIMIT 1
            """.trimIndent(),
            args.toTypedArray()
        ).use { cursor ->
            if (cursor.moveToFirst()) cursor.string("episodesJson") else null
        }
    }

    private fun saveFetchedSeriesEpisodes(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem,
        episodes: List<AndroidPortalEpisode>
    ) {
        val cachedAt = System.currentTimeMillis()
        val payload = JSONArray()
        db.beginTransaction()
        try {
            db.delete(
                "SeriesEpisode",
                "accountId = ? AND categoryId = ? AND seriesId = ?",
                arrayOf(item.accountId.toString(), item.categoryProviderId, item.contentId)
            )
            episodes.forEach { episode ->
                val channelJson = episode.toChannelJson()
                payload.put(channelJson)
                db.insert(
                    "SeriesEpisode",
                    null,
                    ContentValues().apply {
                        put("accountId", item.accountId.toString())
                        put("categoryId", item.categoryProviderId)
                        put("seriesId", item.contentId)
                        put("channelId", episode.episodeId)
                        put("name", episode.title)
                        put("cmd", episode.command)
                        put("logo", episode.logo)
                        put("season", episode.season)
                        put("episodeNum", episode.episodeNumber)
                        put("description", episode.plot)
                        put("releaseDate", episode.releaseDate)
                        put("rating", episode.rating)
                        put("duration", episode.duration)
                        put("extraJson", episode.extraJson)
                        put("cachedAt", cachedAt)
                    }
                )
            }
            upsertSeriesWatchingNowSnapshot(db, item, payload.toString(), cachedAt)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun upsertSeriesWatchingNowSnapshot(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem,
        episodesJson: String,
        updatedAt: Long
    ) {
        val values = ContentValues().apply {
            put("categoryDbId", item.categoryRowId.toString())
            put("seriesTitle", item.title)
            put("seriesPoster", item.logo)
            put("episodesJson", episodesJson)
            put("updatedAt", updatedAt)
        }
        val updated = db.update(
            "SeriesWatchingNowSnapshot",
            values,
            "accountId = ? AND categoryId = ? AND seriesId = ?",
            arrayOf(item.accountId.toString(), item.categoryProviderId, item.contentId)
        )
        if (updated == 0) {
            values.put("accountId", item.accountId.toString())
            values.put("categoryId", item.categoryProviderId)
            values.put("seriesId", item.contentId)
            db.insert("SeriesWatchingNowSnapshot", null, values)
        }
    }

    private fun upsertSeriesWatchingNowSnapshot(
        db: SQLiteDatabase,
        episode: MobileWatchingNowEpisode,
        updatedAt: Long
    ) {
        val values = ContentValues().apply {
            put("categoryDbId", episode.categoryRowId.toString())
            put("seriesTitle", episode.seriesTitle)
            put("seriesPoster", episode.logo)
            put("updatedAt", updatedAt)
        }
        val updated = db.update(
            "SeriesWatchingNowSnapshot",
            values,
            "accountId = ? AND categoryId = ? AND seriesId = ?",
            arrayOf(episode.accountId.toString(), episode.categoryProviderId, episode.seriesId)
        )
        if (updated == 0) {
            values.put("accountId", episode.accountId.toString())
            values.put("categoryId", episode.categoryProviderId)
            values.put("seriesId", episode.seriesId)
            values.put("episodesJson", "")
            db.insert("SeriesWatchingNowSnapshot", null, values)
        }
    }

    private fun List<AndroidPortalEpisode>.toWatchingNowEpisodes(item: MobileWatchingNowItem): List<MobileWatchingNowEpisode> =
        mapIndexed { index, episode ->
            MobileWatchingNowEpisode(
                rowId = index.toLong(),
                parentRowId = item.rowId,
                accountId = item.accountId,
                accountName = item.accountName,
                seriesId = item.contentId,
                seriesTitle = item.title,
                categoryProviderId = item.categoryProviderId,
                categoryRowId = item.categoryRowId,
                episodeId = episode.episodeId,
                title = episode.title,
                season = episode.season,
                episodeNumber = episode.episodeNumber,
                command = episode.command,
                logo = episode.logo,
                plot = episode.plot,
                releaseDate = episode.releaseDate,
                rating = episode.rating,
                duration = episode.duration
            )
        }.sortedWith(watchingNowEpisodeComparator())

    private fun AndroidPortalEpisode.toChannelJson(): JSONObject =
        JSONObject()
            .put("channelId", episodeId)
            .put("name", title)
            .put("cmd", command)
            .put("logo", logo)
            .put("season", season)
            .put("episodeNum", episodeNumber)
            .put("description", plot)
            .put("releaseDate", releaseDate)
            .put("rating", rating)
            .put("duration", duration)

    private fun MobileWatchingNowEpisode.toWatchStateSnapshot(): JSONObject =
        JSONObject()
            .put("seriesTitle", seriesTitle)
            .put("channelId", episodeId)
            .put("name", title)
            .put("cmd", command)
            .put("logo", logo)
            .put("season", resolvedSeason())
            .put("episodeNum", resolvedEpisodeNumber())
            .put("description", plot)
            .put("releaseDate", releaseDate)
            .put("rating", rating)
            .put("duration", duration)

    private fun Cursor.toWatchingNowEpisodes(): List<MobileWatchingNowEpisode> {
        val parentRowId = long("id")
        val accountId = long("accountId")
        val accountName = string("accountName")
        val categoryProviderId = string("categoryId")
        val categoryRowId = string("categoryDbId").toLongOrNull() ?: 0
        val seriesId = string("seriesId")
        val seriesTitle = string("seriesTitle").ifBlank { "Untitled Series" }
        val payload = string("episodesJson")
        if (payload.isBlank()) {
            return emptyList()
        }
        return runCatching {
            val array = JSONArray(payload)
            buildList {
                for (index in 0 until array.length()) {
                    val channel = array.optJSONObject(index)
                        ?: runCatching { JSONObject(array.optString(index)) }.getOrNull()
                        ?: continue
                    val episodeId = channel.optString("channelId").ifBlank { channel.optString("id") }
                    add(
                        MobileWatchingNowEpisode(
                            rowId = index.toLong(),
                            parentRowId = parentRowId,
                            accountId = accountId,
                            accountName = accountName,
                            seriesId = seriesId,
                            seriesTitle = seriesTitle,
                            categoryProviderId = categoryProviderId,
                            categoryRowId = categoryRowId,
                            episodeId = episodeId,
                            title = channel.optString("name").ifBlank { channel.optString("title").ifBlank { episodeId } },
                            season = channel.optString("season"),
                            episodeNumber = channel.optString("episodeNum"),
                            command = channel.optString("cmd"),
                            logo = channel.optString("logo"),
                            plot = channel.optString("description"),
                            releaseDate = channel.optString("releaseDate"),
                            rating = channel.optString("rating"),
                            duration = channel.optString("duration")
                        )
                    )
                }
            }.sortedWith(
                watchingNowEpisodeComparator()
            )
        }.getOrDefault(emptyList())
    }

    private fun parseWatchingNowEpisodesPayload(
        payload: String,
        item: MobileWatchingNowItem
    ): List<MobileWatchingNowEpisode> {
        if (payload.isBlank()) {
            return emptyList()
        }
        return runCatching {
            val array = JSONArray(payload)
            buildList {
                for (index in 0 until array.length()) {
                    val channel = array.optJSONObject(index)
                        ?: runCatching { JSONObject(array.optString(index)) }.getOrNull()
                        ?: continue
                    val episodeId = channel.optString("channelId").ifBlank { channel.optString("id") }
                    add(
                        MobileWatchingNowEpisode(
                            rowId = index.toLong(),
                            parentRowId = item.rowId,
                            accountId = item.accountId,
                            accountName = item.accountName,
                            seriesId = item.contentId,
                            seriesTitle = item.title,
                            categoryProviderId = item.categoryProviderId,
                            categoryRowId = item.categoryRowId,
                            episodeId = episodeId,
                            title = channel.optString("name").ifBlank { channel.optString("title").ifBlank { episodeId } },
                            season = channel.optString("season"),
                            episodeNumber = channel.optString("episodeNum").ifBlank { channel.optString("episode_num") },
                            command = channel.optString("cmd"),
                            logo = channel.optString("logo"),
                            plot = channel.optString("description").ifBlank { channel.optString("plot") },
                            releaseDate = channel.optString("releaseDate").ifBlank { channel.optString("release_date") },
                            rating = channel.optString("rating"),
                            duration = channel.optString("duration")
                        )
                    )
                }
            }.sortedWith(watchingNowEpisodeComparator())
        }.getOrDefault(emptyList())
    }

    private fun watchingNowEpisodeComparator(): Comparator<MobileWatchingNowEpisode> =
        compareBy<MobileWatchingNowEpisode> { it.resolvedSeason().toIntOrNull() ?: Int.MAX_VALUE }
            .thenBy { it.resolvedEpisodeNumber().toIntOrNull() ?: Int.MAX_VALUE }
            .thenBy { it.title.lowercase() }

    private fun List<MobileWatchingNowEpisode>.withWatchingMarker(
        db: SQLiteDatabase,
        item: MobileWatchingNowItem
    ): List<MobileWatchingNowEpisode> {
        if (isEmpty()) {
            return this
        }
        val marker = loadWatchingMarker(db, item) ?: return map { it.copy(isWatched = false) }
        return map { episode -> episode.copy(isWatched = marker.matches(episode)) }
    }

    private fun loadWatchingMarker(db: SQLiteDatabase, item: MobileWatchingNowItem): WatchingMarker? =
        db.rawQuery(
            """
            SELECT episodeId, season, episodeNum
            FROM SeriesWatchState
            WHERE accountId = ? AND categoryId = ? AND seriesId = ?
            ORDER BY updatedAt DESC
            LIMIT 1
            """.trimIndent(),
            arrayOf(item.accountId.toString(), item.categoryProviderId, item.contentId)
        ).use { cursor ->
            if (!cursor.moveToFirst()) {
                null
            } else {
                WatchingMarker(
                    episodeId = cursor.string("episodeId"),
                    season = cursor.string("season").normalizedMetadataNumber(),
                    episodeNumber = cursor.string("episodeNum").normalizedMetadataNumber()
                )
            }
        }

    private fun WatchingMarker.matches(episode: MobileWatchingNowEpisode): Boolean {
        if (episodeId.isBlank() || episode.episodeId.isBlank() || episodeId != episode.episodeId) {
            return false
        }
        val candidateSeason = episode.resolvedSeason().normalizedMetadataNumber()
        if (season.isNotBlank() && (candidateSeason.isBlank() || season != candidateSeason)) {
            return false
        }
        val candidateEpisode = episode.resolvedEpisodeNumber().normalizedMetadataNumber()
        return episodeNumber.isBlank() || (candidateEpisode.isNotBlank() && episodeNumber == candidateEpisode)
    }

    private fun MobileWatchingNowItem.mergeMetadata(
        metadata: AndroidImdbMetadata,
        replaceTitle: Boolean
    ): MobileWatchingNowItem =
        copy(
            title = if (replaceTitle && metadata.name.isNotBlank()) metadata.name else title,
            logo = firstNonBlank(logo, metadata.cover),
            plot = firstNonBlank(metadata.plot, plot),
            releaseDate = firstNonBlank(metadata.releaseDate, releaseDate),
            rating = firstNonBlank(metadata.rating, rating),
            duration = firstNonBlank(duration, metadata.duration),
            genre = firstNonBlank(metadata.genre, genre),
            imdbUrl = firstNonBlank(imdbUrl, metadata.imdbUrl),
            backdrop = firstNonBlank(metadata.backdrop, backdrop)
        )

    private fun MobileWatchingNowItem.imdbIdCandidate(): String =
        listOf(imdbUrl, contentId, command, title)
            .firstNotNullOfOrNull { value -> IMDB_ID_PATTERN.find(value)?.value }
            .orEmpty()

    private fun buildVodMetadataHints(item: MobileWatchingNowItem): List<String> =
        listOf(item.title, item.contentId, item.releaseDate)
            .filter { it.isNotBlank() }

    private fun buildSeriesMetadataHints(
        item: MobileWatchingNowItem,
        episodes: List<MobileWatchingNowEpisode>
    ): List<String> =
        buildList {
            add(item.title)
            episodes.map { it.seriesTitle }.distinct().forEach(::add)
        }.filter { it.isNotBlank() }

    private fun List<MobileWatchingNowEpisode>.mergeEpisodeMetadata(
        metadata: List<AndroidEpisodeMetadata>
    ): List<MobileWatchingNowEpisode> {
        if (metadata.isEmpty() || isEmpty()) {
            return this
        }
        val bySeasonEpisode = metadata
            .filter { it.season.normalizedMetadataNumber().isNotBlank() && it.episodeNumber.normalizedMetadataNumber().isNotBlank() }
            .associateBy { "${it.season.normalizedMetadataNumber()}:${it.episodeNumber.normalizedMetadataNumber()}" }
        val byTitle = metadata
            .filter { it.title.metadataTitleKey().isNotBlank() }
            .associateBy { it.title.metadataTitleKey() }
        return map { episode ->
            val seasonEpisodeKey = "${episode.resolvedSeason().normalizedMetadataNumber()}:${episode.resolvedEpisodeNumber().normalizedMetadataNumber()}"
            val match = bySeasonEpisode[seasonEpisodeKey] ?: byTitle[episode.title.metadataTitleKey()]
            if (match == null) {
                episode
            } else {
                episode.copy(
                    season = episode.season.ifBlank { match.season },
                    episodeNumber = episode.episodeNumber.ifBlank { match.episodeNumber },
                    title = if (episode.title.isGenericEpisodeTitle() && match.title.isNotBlank()) match.title else episode.title,
                    logo = firstNonBlank(match.logo, episode.logo),
                    plot = firstNonBlank(match.plot, episode.plot),
                    releaseDate = firstNonBlank(match.releaseDate, episode.releaseDate),
                    rating = firstNonBlank(match.rating, episode.rating)
                )
            }
        }
    }

    private fun String.normalizedMetadataNumber(): String {
        val digits = replace(Regex("""\D"""), "")
        if (digits.isBlank()) {
            return ""
        }
        return digits.trimStart('0').ifBlank { "0" }
    }

    private fun String.metadataTitleKey(): String =
        lowercase()
            .replace(Regex("""(?i)\b(episode|ep|season|series)\b"""), " ")
            .replace(Regex("""[^a-z0-9 ]"""), " ")
            .replace(Regex("""\s+"""), " ")
            .trim()

    private fun String.isGenericEpisodeTitle(): Boolean {
        val value = trim()
        return value.isBlank() ||
            value.matches(Regex("""(?i)^episode\s*\d+\s*$""")) ||
            value.matches(Regex("""(?i)^ep\.?\s*\d+\s*$""")) ||
            value.matches(Regex("""(?i)^e\d+\s*$""")) ||
            value.matches(Regex("""(?i)^season\s*\d+\s*[-:]\s*episode\s*\d+\s*$"""))
    }

    private fun findBookmarkId(db: SQLiteDatabase, accountName: String, channelId: String, mode: BrowseMode): Long? =
        db.rawQuery(
            """
            SELECT id FROM Bookmark
            WHERE accountName = ? AND channelId = ? AND accountAction = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(accountName, channelId, mode.accountAction())
        ).use { cursor ->
            if (cursor.moveToFirst()) cursor.getLong(0) else null
        }

    private fun Cursor.toBrowseItem(mode: BrowseMode): MobileBrowseItem {
        val extra = jsonObjectOrNull(string("extraJson"))
        return MobileBrowseItem(
            rowId = long("id"),
            accountId = long("accountId"),
            accountName = string("accountName"),
            mode = mode,
            categoryRowId = long("categoryRowId"),
            categoryProviderId = string("categoryId"),
            categoryTitle = string("categoryTitle"),
            channelId = string("channelId"),
            epgId = extra?.firstEpgIdentity().orEmpty(),
            name = string("name").ifBlank { string("channelId") },
            number = string("number"),
            command = string("cmd"),
            logo = string("logo"),
            drmType = string("drmType"),
            drmLicenseUrl = string("drmLicenseUrl"),
            clearKeysJson = string("clearKeysJson"),
            inputstreamAddon = string("inputstreamaddon"),
            manifestType = string("manifestType"),
            isHd = int("hd") == 1,
            isBookmarked = !isNull(getColumnIndexOrThrow("bookmarkId")),
            plot = extra?.firstCleanString("plot", "description", "overview").orEmpty(),
            releaseDate = extra?.firstCleanString("releaseDate", "release_date", "released", "year").orEmpty(),
            rating = extra?.firstCleanString("rating", "rating_imdb").orEmpty(),
            duration = extra?.firstCleanString("duration", "runtime", "time").orEmpty(),
            genre = extra?.firstCleanString("genre").orEmpty(),
            imdbUrl = extra?.firstCleanString("imdbUrl").orEmpty(),
            localChannelRowId = long("id")
        )
    }

    private fun Cursor.toBookmark(): MobileBookmark {
        val mode = string("accountAction").toBrowseMode()
        val renderData = resolvedBookmarkRenderData()
        val sourceCategory = jsonObjectOrNull(string("categoryJson"))
        return MobileBookmark(
            rowId = long("id"),
            accountId = long("accountId"),
            accountName = string("accountName"),
            bookmarkCategoryId = string("categoryId"),
            categoryTitle = string("categoryTitle"),
            channelId = string("channelId"),
            channelName = string("channelName"),
            command = string("cmd"),
            mode = mode,
            logo = renderData.logo,
            drmType = renderData.drmType,
            drmLicenseUrl = renderData.drmLicenseUrl,
            clearKeysJson = renderData.clearKeysJson,
            inputstreamAddon = renderData.inputstreamaddon,
            manifestType = renderData.manifestType,
            categoryProviderId = sourceCategory?.optString("categoryId").orEmpty(),
            categoryRowId = sourceCategory?.optString("dbId")?.toLongOrNull() ?: 0L,
            catalogCacheEnabledAtSave = sourceCategory?.takeIf { it.has("catalogCacheEnabledAtSave") }
                ?.optBoolean("catalogCacheEnabledAtSave")
        )
    }

    private fun accountCacheEnabled(db: SQLiteDatabase, accountName: String): Boolean =
        db.rawQuery(
            "SELECT cacheEnabled FROM Account WHERE accountName = ? LIMIT 1",
            arrayOf(accountName)
        ).use { cursor ->
            if (!cursor.moveToFirst() || cursor.isNull(0)) {
                true
            } else {
                val value = cursor.getString(0).orEmpty()
                value.isBlank() || value == "1" || value.equals("true", ignoreCase = true)
            }
        }

    private fun Cursor.resolvedBookmarkRenderData(): BookmarkRenderData {
        val data = BookmarkRenderData(
            logo = string("bookmarkLogo"),
            drmType = string("bookmarkDrmType"),
            drmLicenseUrl = string("bookmarkDrmLicenseUrl"),
            clearKeysJson = string("bookmarkClearKeysJson"),
            inputstreamaddon = string("bookmarkInputstreamaddon"),
            manifestType = string("bookmarkManifestType")
        )
        data.mergeChannelJson(string("channelJson"))
        data.mergeChannelJson(string("vodJson"))
        data.mergeSeriesJson(string("seriesJson"))
        return data
    }

    private fun BookmarkRenderData.mergeChannelJson(json: String) {
        val payload = jsonObjectOrNull(json) ?: return
        fillMissing(
            logo = payload.cleanString("logo"),
            drmType = payload.cleanString("drmType"),
            drmLicenseUrl = payload.cleanString("drmLicenseUrl"),
            clearKeysJson = payload.cleanString("clearKeysJson"),
            inputstreamaddon = payload.cleanString("inputstreamaddon"),
            manifestType = payload.cleanString("manifestType")
        )
    }

    private fun BookmarkRenderData.mergeSeriesJson(json: String) {
        val payload = jsonObjectOrNull(json) ?: return
        val info = payload.optJSONObject("info")
        fillMissing(
            logo = info?.firstCleanString(
                "movieImage",
                "movie_image",
                "thumbnail",
                "still_path",
                "cover_big",
                "cover",
                "screenshot_uri",
                "stream_icon",
                "image",
                "poster"
            ).orEmpty().ifBlank {
                payload.firstCleanString(
                    "movie_image",
                    "thumbnail",
                    "still_path",
                    "cover_big",
                    "cover",
                    "screenshot_uri",
                    "stream_icon",
                    "image",
                    "poster"
                )
            }
        )
    }

    private fun jsonObjectOrNull(json: String): JSONObject? =
        if (json.isBlank()) null else runCatching { JSONObject(json) }.getOrNull()

    private fun JSONObject.firstCleanString(vararg keys: String): String {
        for (key in keys) {
            val value = cleanString(key)
            if (value.isNotBlank()) {
                return value
            }
        }
        return ""
    }

    private fun JSONObject.firstEpgIdentity(): String = firstCleanString(
        "epg_channel_id", "xmltv_id", "epg_id", "tvg-id"
    ).ifBlank {
        optJSONObject("m3u")?.firstCleanString("epg_channel_id", "xmltv_id", "epg_id", "tvg-id").orEmpty()
    }

    private fun JSONObject.cleanString(key: String): String {
        if (!has(key) || isNull(key)) {
            return ""
        }
        val value = optString(key).trim()
        return if (value.isBlank() || value.equals("null", ignoreCase = true) || value.equals("n/a", ignoreCase = true)) {
            ""
        } else {
            value
        }
    }

    private data class BookmarkRenderData(
        var logo: String = "",
        var drmType: String = "",
        var drmLicenseUrl: String = "",
        var clearKeysJson: String = "",
        var inputstreamaddon: String = "",
        var manifestType: String = ""
    ) {
        fun fillMissing(
            logo: String = "",
            drmType: String = "",
            drmLicenseUrl: String = "",
            clearKeysJson: String = "",
            inputstreamaddon: String = "",
            manifestType: String = ""
        ) {
            if (this.logo.isBlank()) this.logo = logo
            if (this.drmType.isBlank()) this.drmType = drmType
            if (this.drmLicenseUrl.isBlank()) this.drmLicenseUrl = drmLicenseUrl
            if (this.clearKeysJson.isBlank()) this.clearKeysJson = clearKeysJson
            if (this.inputstreamaddon.isBlank()) this.inputstreamaddon = inputstreamaddon
            if (this.manifestType.isBlank()) this.manifestType = manifestType
        }
    }

    private fun BrowseMode.accountAction(): String =
        when (this) {
            BrowseMode.LIVE -> "itv"
            BrowseMode.VOD -> "vod"
            BrowseMode.SERIES -> "series"
        }

    private fun BrowseMode.categoryTable(): String =
        when (this) {
            BrowseMode.LIVE -> "Category"
            BrowseMode.VOD -> "VodCategory"
            BrowseMode.SERIES -> "SeriesCategory"
        }

    private fun placeholders(count: Int): String =
        List(count) { "?" }.joinToString(",")

    private data class CategoryRemovalRow(
        val rowId: Long,
        val providerId: String
    )

    private fun String.toBrowseMode(): BrowseMode =
        when {
            equals("vod", ignoreCase = true) -> BrowseMode.VOD
            equals("series", ignoreCase = true) -> BrowseMode.SERIES
            else -> BrowseMode.LIVE
        }

    private fun BrowseMode.toCatalogMode(): AndroidCatalogMode? =
        when (this) {
            BrowseMode.VOD -> AndroidCatalogMode.VOD
            BrowseMode.SERIES -> AndroidCatalogMode.SERIES
            BrowseMode.LIVE -> null
        }

    private fun cacheExpiryDays(db: SQLiteDatabase): Long =
        db.rawQuery(
            "SELECT cacheExpiryDays FROM Configuration ORDER BY id LIMIT 1",
            null
        ).use { cursor ->
            if (!cursor.moveToFirst()) {
                DEFAULT_CACHE_EXPIRY_DAYS
            } else {
                cursor.string("cacheExpiryDays").toLongOrNull()?.takeIf { it > 0 } ?: DEFAULT_CACHE_EXPIRY_DAYS
            }
        }

    private fun Cursor.titleLogoFromJson(column: String): TitleLogo {
        val payload = string(column)
        if (payload.isBlank()) {
            return TitleLogo()
        }
        val json = runCatching { JSONObject(payload) }.getOrNull() ?: return TitleLogo()
        val info = json.optJSONObject("info")
        return TitleLogo(
            title = firstNonBlank(
                json.firstCleanString("seriesTitle", "name", "title"),
                info?.firstCleanString("seriesTitle", "name", "title").orEmpty()
            ),
            seriesTitle = firstNonBlank(
                json.firstCleanString("seriesTitle"),
                info?.firstCleanString("seriesTitle").orEmpty()
            ),
            logo = firstNonBlank(
                json.firstCleanString("logo", "stream_icon", "movie_image", "thumbnail", "still_path", "cover_big", "cover", "screenshot_uri", "image", "poster"),
                info?.firstCleanString("logo", "stream_icon", "movie_image", "thumbnail", "still_path", "cover_big", "cover", "screenshot_uri", "image", "poster").orEmpty()
            )
        )
    }

    private fun firstNonBlank(vararg values: String): String =
        values.firstOrNull { it.isNotBlank() }?.trim().orEmpty()

    private fun MobileBookmark.needsBookmarkFallback(): Boolean =
        logo.isBlank() ||
            drmType.isBlank() ||
            drmLicenseUrl.isBlank() ||
            clearKeysJson.isBlank() ||
            inputstreamAddon.isBlank() ||
            manifestType.isBlank()

    private fun MobileBookmark.bookmarkFallbackKey(): BookmarkFallbackKey? =
        if (accountId > 0 && channelId.isNotBlank()) {
            BookmarkFallbackKey(mode, accountId, channelId)
        } else {
            null
        }

    private fun MobileWatchingNowItem.watchingNowIdentityKey(): String {
        val contentKey = contentId.ifBlank { rowId.toString() }
        val normalizedContentKey = if (mode == BrowseMode.SERIES) {
            normalizeWatchingSeriesIdentity(contentKey)
        } else {
            contentKey
        }
        val categoryKey = if (mode == BrowseMode.SERIES) "" else "$categoryProviderId|"
        return "${mode.name}|$accountId|$categoryKey$normalizedContentKey"
    }

    private fun normalizeWatchingSeriesIdentity(seriesId: String): String {
        val normalized = seriesId.trim()
        if (!normalized.contains(':')) return normalized
        val parts = normalized.split(':').map { it.trim() }.filter { it.isNotEmpty() }
        if (parts.isEmpty()) return normalized
        return if (parts.all { part -> part.all { it.isDigit() } }) {
            parts.last()
        } else {
            parts.first()
        }
    }

    private fun Cursor.string(column: String): String {
        val index = getColumnIndexOrThrow(column)
        return if (isNull(index)) "" else getString(index).orEmpty()
    }

    private fun String.toMobileAccountTypeOrNull(): MobileAccountType? =
        runCatching { MobileAccountType.valueOf(this) }.getOrNull()

    private fun Cursor.long(column: String): Long {
        val index = getColumnIndexOrThrow(column)
        return if (isNull(index)) 0L else getLong(index)
    }

    private fun Cursor.int(column: String): Int {
        val index = getColumnIndexOrThrow(column)
        return if (isNull(index)) 0 else getInt(index)
    }

    private fun columnExists(db: SQLiteDatabase, table: String, column: String): Boolean {
        db.rawQuery("PRAGMA table_info(${quoteIdentifier(table)})", null).use { cursor ->
            val nameIndex = cursor.getColumnIndex("name")
            while (cursor.moveToNext()) {
                if (cursor.getString(nameIndex).equals(column, ignoreCase = true)) {
                    return true
                }
            }
            return false
        }
    }

    private fun tableColumns(db: SQLiteDatabase, table: String): Set<String> {
        db.rawQuery("PRAGMA table_info(${quoteIdentifier(table)})", null).use { cursor ->
            val nameIndex = cursor.getColumnIndex("name")
            val columns = mutableSetOf<String>()
            while (cursor.moveToNext()) {
                columns += cursor.getString(nameIndex)
            }
            return columns
        }
    }

    private fun List<MobileBookmark>.filterBookmarks(query: String, bookmarkCategoryId: String?): List<MobileBookmark> {
        val normalizedQuery = query.trim()
        return filter { bookmark ->
            (bookmarkCategoryId.isNullOrBlank() || bookmark.bookmarkCategoryId == bookmarkCategoryId) &&
                (
                    normalizedQuery.isBlank() ||
                        bookmark.channelName.contains(normalizedQuery, ignoreCase = true) ||
                        bookmark.accountName.contains(normalizedQuery, ignoreCase = true) ||
                        bookmark.categoryTitle.contains(normalizedQuery, ignoreCase = true)
                    )
        }
    }

    private fun List<MobileBrowseCategory>.filterByCategoryFilters(filters: FilterConfig): List<MobileBrowseCategory> {
        if (filters.paused || filters.categoryTerms.isEmpty()) {
            return this
        }
        return filter { category ->
            filters.categoryTerms.none { term -> category.title.contains(term, ignoreCase = true) }
        }
    }

    private fun List<MobileBrowseItem>.filterByChannelFilters(filters: FilterConfig): List<MobileBrowseItem> {
        if (filters.paused || filters.channelTerms.isEmpty()) {
            return this
        }
        return filter { item ->
            filters.channelTerms.none { term -> item.name.contains(term, ignoreCase = true) }
        }
    }

    private fun String.csvTerms(): List<String> =
        split(",")
            .map { it.trim() }
            .filter { it.isNotBlank() }

    private fun String.isTruthy(): Boolean =
        equals("1", ignoreCase = true) ||
            equals("true", ignoreCase = true) ||
            equals("yes", ignoreCase = true)

    private fun quoteIdentifier(identifier: String): String =
        "\"" + identifier.replace("\"", "\"\"") + "\""

    private data class FilterConfig(
        val categoryTerms: List<String> = emptyList(),
        val channelTerms: List<String> = emptyList(),
        val paused: Boolean = false
    )

    private data class TitleLogo(
        val title: String = "",
        val seriesTitle: String = "",
        val logo: String = ""
    )

    private data class BookmarkCache(
        val categories: List<MobileBookmarkCategory>,
        val bookmarks: List<MobileBookmark>,
        val enriched: Boolean = false
    )

    private data class BookmarkFallbackKey(
        val mode: BrowseMode,
        val accountId: Long,
        val channelId: String
    )

    private data class MetadataCacheKey(
        val mode: BrowseMode,
        val title: String,
        val preferredImdbId: String,
        val categoryProviderId: String,
        val contentId: String,
        val hints: List<String>
    )

    private data class WatchingMarker(
        val episodeId: String,
        val season: String,
        val episodeNumber: String
    )

    private companion object {
        const val DEFAULT_CACHE_EXPIRY_DAYS = 30L
        const val MILLIS_PER_DAY = 86_400_000L
        const val BOOKMARK_FALLBACK_CHUNK_SIZE = 250
        const val MAX_IMDB_METADATA_CACHE_ENTRIES = 128
        val IMDB_ID_PATTERN = Regex("""tt\d+""")
    }
}
