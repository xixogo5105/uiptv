package com.uiptv.mobile.shared.browse

import com.uiptv.mobile.shared.accounts.MobileAccountType
import com.uiptv.mobile.shared.i18n.MobileMessages
import androidx.compose.runtime.Immutable

private val SEASON_MARKER_PATTERN = Regex("""(?i)\b(?:season|s)\s*0*(\d+)\b""")
private val EPISODE_MARKER_PATTERN = Regex("""(?i)\b(?:episode|ep)\.?\s*#?\s*0*(\d+)\b""")
private val SEASON_EPISODE_MARKER_PATTERN = Regex("""(?i)(?:\bseason\s*|\bs\s*)0*(\d+)\s*(?:[-:._ /]*\s*(?:episode|ep|e)\.?\s*#?\s*|x\s*)0*(\d+)\b""")
private val COMPACT_SEASON_EPISODE_MARKER_PATTERN = Regex("""(?i)\b0*(\d+)\s*x\s*0*(\d+)\b""")

enum class BrowseMode(val label: String) {
    LIVE("Live"),
    VOD("VOD"),
    SERIES("Series")
}

@Immutable
data class MobileBrowseCategory(
    val rowId: Long,
    val providerId: String,
    val accountId: Long,
    val title: String,
    /** Negative when the live provider has not returned a count. */
    val itemCount: Int = 0
)

@Immutable
data class MobileBrowseItem(
    val rowId: Long,
    val accountId: Long,
    val accountName: String,
    val mode: BrowseMode,
    val categoryRowId: Long,
    val categoryProviderId: String,
    val categoryTitle: String,
    val channelId: String,
    val epgId: String = "",
    val name: String,
    val number: String = "",
    val command: String = "",
    val logo: String = "",
    val drmType: String = "",
    val drmLicenseUrl: String = "",
    val clearKeysJson: String = "",
    val inputstreamAddon: String = "",
    val manifestType: String = "",
    val isHd: Boolean = false,
    val isBookmarked: Boolean = false,
    val plot: String = "",
    val releaseDate: String = "",
    val rating: String = "",
    val duration: String = "",
    val genre: String = "",
    val imdbUrl: String = "",
    val backdrop: String = "",
    /** Non-zero only when rowId is an actual local Channel row, never for synthetic live entries. */
    val localChannelRowId: Long = 0
)

data class MobileBrowseSnapshot(
    val accounts: List<BrowseAccountOption> = emptyList(),
    val selectedAccountId: Long? = null,
    val mode: BrowseMode = BrowseMode.LIVE,
    val categories: List<MobileBrowseCategory> = emptyList(),
    val selectedCategoryRowId: Long? = null,
    val items: List<MobileBrowseItem> = emptyList()
)

data class MobileCategoryCacheRemovalResult(
    val requestedCategoryCount: Int,
    val removedCategoryCount: Int,
    val removedItemCount: Int
)

@Immutable
data class BrowseAccountOption(
    val id: Long,
    val name: String,
    val type: MobileAccountType? = null
)

@Immutable
data class MobileBookmark(
    val rowId: Long,
    val accountId: Long = 0,
    val accountName: String,
    val bookmarkCategoryId: String = "",
    val categoryTitle: String,
    val channelId: String,
    val channelName: String,
    val command: String,
    val mode: BrowseMode,
    val logo: String = "",
    val drmType: String = "",
    val drmLicenseUrl: String = "",
    val clearKeysJson: String = "",
    val inputstreamAddon: String = "",
    val manifestType: String = "",
    val categoryProviderId: String = "",
    val categoryRowId: Long = 0,
    /** Snapshot of the account cache setting when the favourite was saved; null denotes a legacy favourite. */
    val catalogCacheEnabledAtSave: Boolean? = null,
    val recentPlayCount: Int = 0
)

@Immutable
data class MobileBookmarkCategory(
    val id: String?,
    val name: String,
    val itemCount: Int = 0
)

const val RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID = "__recently_played_bookmarks__"
const val RECENTLY_PLAYED_BOOKMARKS_CATEGORY_NAME = "Recent"

internal fun List<MobileBookmarkCategory>.withRecentlyPlayedCategory(itemCount: Int): List<MobileBookmarkCategory> {
    val recentCategory = MobileBookmarkCategory(
        id = RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID,
        name = RECENTLY_PLAYED_BOOKMARKS_CATEGORY_NAME,
        itemCount = itemCount
    )
    val categories = filterNot { it.id == RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID }
    return buildList {
        add(recentCategory)
        addAll(categories.filter { it.id != null })
        addAll(categories.filter { it.id == null })
    }
}

@Immutable
data class MobileWatchingNowItem(
    val rowId: Long,
    val accountId: Long,
    val accountName: String,
    val mode: BrowseMode,
    val title: String,
    val subtitle: String,
    val command: String = "",
    val logo: String = "",
    val updatedAtEpochSeconds: Long = 0,
    val categoryProviderId: String = "",
    val categoryRowId: Long = 0,
    val contentId: String = "",
    val plot: String = "",
    val releaseDate: String = "",
    val rating: String = "",
    val duration: String = "",
    val genre: String = "",
    val imdbUrl: String = "",
    val backdrop: String = ""
)

@Immutable
data class MobileWatchingNowEpisode(
    val rowId: Long,
    val parentRowId: Long,
    val accountId: Long,
    val accountName: String,
    val seriesId: String,
    val seriesTitle: String,
    val categoryProviderId: String,
    val categoryRowId: Long,
    val episodeId: String,
    val title: String,
    val season: String = "",
    val episodeNumber: String = "",
    val command: String = "",
    val logo: String = "",
    val plot: String = "",
    val releaseDate: String = "",
    val rating: String = "",
    val duration: String = "",
    val isWatched: Boolean = false
)

data class MobileSeriesSeasonTab(
    val key: String,
    val label: String,
    val sortOrder: Int
)

data class MobileSeriesDetails(
    val series: MobileWatchingNowItem,
    val episodes: List<MobileWatchingNowEpisode>
)

fun MobileWatchingNowEpisode.seasonTab(): MobileSeriesSeasonTab {
    val value = resolvedSeason()
    if (value.isBlank()) {
        return MobileSeriesSeasonTab(SEASON_OTHER_KEY, "Other", SEASON_OTHER_SORT)
    }
    val number = value.toIntOrNull()
        ?: Regex("""\d+""").find(value)?.value?.toIntOrNull()
    if (number != null) {
        return MobileSeriesSeasonTab(
            key = "season:$number",
            label = number.toString(),
            sortOrder = number
        )
    }
    return MobileSeriesSeasonTab(
        key = "label:${value.lowercase()}",
        label = value,
        sortOrder = SEASON_NAMED_SORT
    )
}

fun List<MobileWatchingNowEpisode>.seasonTabs(): List<MobileSeriesSeasonTab> =
    map { it.seasonTab() }
        .distinctBy { it.key }
        .sortedWith(compareBy<MobileSeriesSeasonTab> { it.sortOrder }.thenBy { it.label.lowercase() })

fun MobileWatchingNowEpisode.resolvedSeason(): String =
    season.trim().ifBlank { inferSeasonFromText(title) }

fun MobileWatchingNowEpisode.resolvedEpisodeNumber(): String =
    episodeNumber.trim().ifBlank { inferEpisodeFromText(title) }

fun MobileWatchingNowEpisode.displayTitle(): String {
    val resolvedSeason = resolvedSeason().trim().ifBlank { "1" }
    val resolvedEpisode = resolvedEpisodeNumber().trim()
    if (resolvedEpisode.isBlank()) return title
    val hasSeason = hasMatchingSeasonMarker(title, resolvedSeason)
    val hasEpisode = hasMatchingEpisodeMarker(title, resolvedEpisode)
    if (hasMatchingSeasonEpisodeMarkers(title, resolvedSeason, resolvedEpisode) || (hasSeason && hasEpisode)) return title

    fun padded(value: String): String = value.toLongOrNull()?.toString()?.padStart(2, '0') ?: value
    val prefix = buildList {
        if (!hasSeason) add(MobileMessages.text("autoSeasonNumber", padded(resolvedSeason)))
        if (!hasEpisode) add(MobileMessages.text("autoEpisodeNumber", padded(resolvedEpisode)))
    }.joinToString(" - ")
    return if (title.isBlank()) prefix else "$prefix: $title"
}

private fun hasMatchingSeasonMarker(title: String, season: String): Boolean {
    val expected = season.canonicalEpisodeNumber()
    val normalizedTitle = title.normalizeEpisodeDigits()
    return SEASON_MARKER_PATTERN.findAll(normalizedTitle).any {
        it.groupValues[1].canonicalEpisodeNumber() == expected
    }
}

private fun hasMatchingEpisodeMarker(title: String, episode: String): Boolean {
    val expected = episode.canonicalEpisodeNumber()
    val normalizedTitle = title.normalizeEpisodeDigits()
    return EPISODE_MARKER_PATTERN.findAll(normalizedTitle).any {
        it.groupValues[1].canonicalEpisodeNumber() == expected
    }
}

private fun hasMatchingSeasonEpisodeMarkers(title: String, season: String, episode: String): Boolean {
    val expectedSeason = season.canonicalEpisodeNumber()
    val expectedEpisode = episode.canonicalEpisodeNumber()
    if (expectedSeason.isBlank() || expectedEpisode.isBlank()) return false

    val normalizedTitle = title.normalizeEpisodeDigits()
    if (SEASON_EPISODE_MARKER_PATTERN.findAll(normalizedTitle).any { match ->
            match.groupValues[1].canonicalEpisodeNumber() == expectedSeason &&
                match.groupValues[2].canonicalEpisodeNumber() == expectedEpisode
        }) return true

    if (COMPACT_SEASON_EPISODE_MARKER_PATTERN.findAll(normalizedTitle).any { match ->
            match.groupValues[1].canonicalEpisodeNumber() == expectedSeason &&
                match.groupValues[2].canonicalEpisodeNumber() == expectedEpisode
        }) return true

    return false
}

private fun String.canonicalEpisodeNumber(): String =
    trim().toLongOrNull()?.toString() ?: trim().trimStart('0').ifBlank { "0" }

private fun String.normalizeEpisodeDigits(): String = buildString(length) {
    for (char in this@normalizeEpisodeDigits) {
        val digit = char.digitToIntOrNull()
        append(if (digit == null) char else ('0'.code + digit).toChar())
    }
}

interface BrowseRepository {
    suspend fun loadBrowse(
        accountId: Long?,
        mode: BrowseMode,
        categoryRowId: Long?,
        query: String
    ): MobileBrowseSnapshot

    suspend fun listBookmarkCategories(): List<MobileBookmarkCategory>

    suspend fun listBookmarks(query: String, bookmarkCategoryId: String?): List<MobileBookmark>

    suspend fun toggleBookmark(item: MobileBrowseItem, bookmarkCategoryId: String? = null): Boolean
    suspend fun moveBookmark(bookmarkId: Long, bookmarkCategoryId: String?)

    suspend fun removeCachedCategories(
        accountId: Long,
        mode: BrowseMode,
        categoryRowIds: Set<Long>
    ): MobileCategoryCacheRemovalResult

    suspend fun removeBookmark(bookmarkId: Long)

    suspend fun clearRecentlyPlayedBookmarks()

    suspend fun removeRecentlyPlayedBookmark(bookmark: MobileBookmark)

    suspend fun listWatchingNow(query: String): List<MobileWatchingNowItem>

    suspend fun listWatchingNowEpisodes(item: MobileWatchingNowItem): List<MobileWatchingNowEpisode>

    suspend fun enrichWatchingNowItem(item: MobileWatchingNowItem): MobileWatchingNowItem

    suspend fun enrichBrowseItem(item: MobileBrowseItem): MobileBrowseItem = item

    suspend fun enrichSeriesDetails(
        series: MobileWatchingNowItem,
        episodes: List<MobileWatchingNowEpisode>
    ): MobileSeriesDetails

    suspend fun markWatchingNowEpisode(episode: MobileWatchingNowEpisode)

    suspend fun clearWatchingNowEpisode(episode: MobileWatchingNowEpisode)

    suspend fun removeWatchingNow(item: MobileWatchingNowItem)
}

private const val SEASON_OTHER_KEY = "other"
private const val SEASON_NAMED_SORT = Int.MAX_VALUE - 1
private const val SEASON_OTHER_SORT = Int.MAX_VALUE

private val SEASON_PATTERNS = listOf(
    Regex("""(?i)\bseason\s*([0-9]{1,3})\b"""),
    Regex("""(?i)\bs\s*([0-9]{1,3})\s*e\s*[0-9]{1,3}\b"""),
    Regex("""(?i)\b([0-9]{1,3})\s*x\s*[0-9]{1,3}\b""")
)

private val EPISODE_PATTERNS = listOf(
    Regex("""(?i)\bepisode\s*([0-9]{1,3})\b"""),
    Regex("""(?i)\be[p.]?\s*([0-9]{1,3})\b"""),
    Regex("""(?i)\bs\s*[0-9]{1,3}\s*e\s*([0-9]{1,3})\b"""),
    Regex("""(?i)\b[0-9]{1,3}\s*x\s*([0-9]{1,3})\b""")
)

private fun inferSeasonFromText(value: String): String =
    inferNumber(value, SEASON_PATTERNS)

private fun inferEpisodeFromText(value: String): String =
    inferNumber(value, EPISODE_PATTERNS)

private fun inferNumber(value: String, patterns: List<Regex>): String {
    val text = value.trim()
    if (text.isBlank()) {
        return ""
    }
    for (pattern in patterns) {
        val number = pattern.find(text)?.groupValues?.getOrNull(1)?.trimStart('0').orEmpty()
        if (number.isNotBlank()) {
            return number
        }
    }
    return ""
}
