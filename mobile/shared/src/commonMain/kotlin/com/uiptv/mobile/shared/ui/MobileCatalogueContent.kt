@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.uiptv.mobile.shared.ui

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.outlined.Menu
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.material3.SearchBarDefaults
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.foundation.shape.RoundedCornerShape
import com.uiptv.mobile.shared.browse.BrowseMode
import com.uiptv.mobile.shared.browse.MobileBrowseItem
import com.uiptv.mobile.shared.i18n.MobileMessages

internal val LocalShowNavigation = staticCompositionLocalOf<(() -> Unit)?> { null }
internal val MobileVirtualCardMinimumWidth = 264.dp

internal fun mobileDarkAccentColor(accent: Color): Color =
    Color(accent.red * 0.75f, accent.green * 0.75f, accent.blue * 0.75f, accent.alpha)

@Composable
internal fun AccentProgressIndicator(modifier: Modifier = Modifier, progress: Float? = null) {
    val accent = MaterialTheme.colorScheme.secondary
    val boundedProgress = progress?.coerceIn(0f, 1f)
    val color = if (boundedProgress == 1f) mobileDarkAccentColor(accent) else accent
    val trackColor = accent.copy(alpha = 0.24f)
    if (boundedProgress == null) {
        LinearProgressIndicator(modifier = modifier, color = color, trackColor = trackColor)
    } else {
        LinearProgressIndicator(
            progress = { boundedProgress },
            modifier = modifier,
            color = color,
            trackColor = trackColor
        )
    }
}

internal fun mobileGridColumnCount(width: Dp, minimumCellWidth: Dp): Int =
    (width / minimumCellWidth).toInt().coerceIn(1, 6)

private const val ACCOUNT_PIN_PATH = "M16 9V4l1-1V2H7v1l1 1v5l-2 2v2h5v7l1 1 1-1v-7h5v-2l-2-2z"

@Composable
internal fun PinnedAccountIcon(
    modifier: Modifier = Modifier,
    contentDescription: String? = null
) {
    val pin = remember { PathParser().parsePathString(ACCOUNT_PIN_PATH).toPath() }
    val tint = mobileDarkAccentColor(MaterialTheme.colorScheme.secondary)
    val iconModifier = if (contentDescription.isNullOrBlank()) {
        modifier
    } else {
        modifier.semantics { this.contentDescription = contentDescription }
    }

    Canvas(iconModifier) {
        val scaleFactor = minOf(size.width, size.height) / 24f
        withTransform({ scale(scaleFactor, scaleFactor, pivot = Offset.Zero) }) {
            drawPath(pin, tint)
        }
    }
}

internal data class MobileHeaderAddAction(
    val title: String,
    val description: String,
    val icon: ImageVector,
    val onClick: () -> Unit
)

/** Shared app chrome keeps navigation and search in the same place at every window size. */
@Composable
internal fun MobileScreenHeader(
    title: String,
    subtitle: String? = null,
    onBack: (() -> Unit)? = null,
    searchVisible: Boolean = false,
    searchQuery: String = "",
    searchLabel: String = "Search",
    onSearchToggle: (() -> Unit)? = null,
    onSearchQueryChange: ((String) -> Unit)? = null,
    onAdd: (() -> Unit)? = null,
    addMenuActions: List<MobileHeaderAddAction> = emptyList(),
    actions: @Composable RowScope.() -> Unit = {}
) {
    val showNavigation = LocalShowNavigation.current
    var addMenuExpanded by remember { mutableStateOf(false) }
    TopAppBar(
        title = {
            if (searchVisible && onSearchQueryChange != null) {
                MobileSearchField(searchQuery, searchLabel, onSearchQueryChange)
            } else {
                Column {
                    Text(title, color = MaterialTheme.colorScheme.onSurface, style = MaterialTheme.typography.titleLarge,
                        maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (!subtitle.isNullOrBlank()) Text(subtitle, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        },
        navigationIcon = {
            if (onBack != null) MobileBackButton(onBack)
            else if (showNavigation != null) IconButton(onClick = showNavigation) {
                Icon(Icons.Outlined.Menu, contentDescription = "Show navigation")
            }
        },
        actions = {
            actions()
            if (onSearchToggle != null) IconButton(onClick = onSearchToggle) {
                Icon(if (searchVisible) Icons.Outlined.Close else Icons.Outlined.Search,
                    contentDescription = if (searchVisible) "Close search" else "Search")
            }
            if (onAdd != null || addMenuActions.isNotEmpty()) {
                Box {
                    IconButton(
                        onClick = {
                            if (addMenuActions.isNotEmpty()) addMenuExpanded = true else onAdd?.invoke()
                        },
                        modifier = Modifier.semantics {
                            contentDescription = MobileMessages.text("mobileAddAccount")
                        }
                    ) {
                        Icon(Icons.Outlined.Add, contentDescription = null)
                    }
                    if (addMenuActions.isNotEmpty()) {
                        DropdownMenu(
                            expanded = addMenuExpanded,
                            onDismissRequest = { addMenuExpanded = false },
                            shape = MaterialTheme.shapes.extraLarge,
                            containerColor = MaterialTheme.colorScheme.surfaceContainerHigh
                        ) {
                            addMenuActions.forEach { action ->
                                DropdownMenuItem(
                                    leadingIcon = {
                                        Surface(
                                            modifier = Modifier.size(40.dp),
                                            shape = CircleShape,
                                            color = MaterialTheme.colorScheme.secondaryContainer,
                                            contentColor = MaterialTheme.colorScheme.onSecondaryContainer
                                        ) {
                                            Box(contentAlignment = Alignment.Center) {
                                                Icon(action.icon, contentDescription = null)
                                            }
                                        }
                                    },
                                    text = {
                                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(action.title, style = MaterialTheme.typography.labelLarge)
                                            Text(
                                                action.description,
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant
                                            )
                                        }
                                    },
                                    onClick = {
                                        addMenuExpanded = false
                                        action.onClick()
                                    }
                                )
                            }
                        }
                    }
                }
            }
        },
        colors = TopAppBarDefaults.topAppBarColors(
            containerColor = MaterialTheme.colorScheme.surface,
            titleContentColor = MaterialTheme.colorScheme.onSurface,
            navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
            actionIconContentColor = MaterialTheme.colorScheme.onSurface
        ),
        windowInsets = WindowInsets(0, 0, 0, 0)
    )
}

@Composable
internal fun MobileBackButton(onBack: () -> Unit) {
    IconButton(onClick = onBack) {
        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Navigate back")
    }
}

@Composable
internal fun MobileSearchField(query: String, label: String, onChange: (String) -> Unit) {
    SearchBarDefaults.InputField(
        query = query,
        onQueryChange = onChange,
        onSearch = onChange,
        expanded = false,
        onExpandedChange = {},
        modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 8.dp),
        placeholder = { Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        leadingIcon = { Icon(Icons.Outlined.Search, contentDescription = null) },
        trailingIcon = {
            if (query.isNotEmpty()) IconButton(onClick = { onChange("") }) {
                Icon(Icons.Outlined.Close, contentDescription = "Clear search")
            }
        }
    )
}

@Composable
internal fun CatalogueContent(
    title: String, subtitle: String, mode: BrowseMode, modes: List<BrowseMode>, showingItems: Boolean,
    query: String, searchVisible: Boolean, onSearch: () -> Unit, onQueryChange: (String) -> Unit,
    onBack: () -> Unit, onModeChange: (BrowseMode) -> Unit, running: Boolean, status: String,
    onRetry: () -> Unit, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit
) {
    Surface(modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background,
        contentColor = MaterialTheme.colorScheme.onBackground) {
      Column(Modifier.fillMaxSize()) {
        MobileScreenHeader(title, subtitle, onBack, searchVisible, query,
            if (!showingItems) "Search categories" else if (mode == BrowseMode.LIVE) "Search channels" else "Search titles",
            onSearch, onQueryChange)
        Column(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (!showingItems && modes.size > 1) LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(modes, key = { it.name }) { entry ->
                    FilterChip(selected = entry == mode, onClick = { onModeChange(entry) }, label = {
                        Text(when (entry) { BrowseMode.LIVE -> "Live TV"; BrowseMode.VOD -> "Movies"; BrowseMode.SERIES -> "Series" })
                    })
                }
            }
            if (running) AccentProgressIndicator(Modifier.fillMaxWidth())
            if (status.startsWith("Unable")) {
                Text(status, color = MaterialTheme.colorScheme.error)
                TextButton(onClick = onRetry) { Text("Retry") }
            }
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
                Column(Modifier.widthIn(max = if (showingItems && mode != BrowseMode.LIVE) 1400.dp else 840.dp).fillMaxSize(), content = content)
            }
        }
      }
    }
}

@Composable
internal fun CatalogueItems(
    items: List<MobileBrowseItem>, mode: BrowseMode, loading: Boolean, searching: Boolean,
    showThumbnails: Boolean, logoRenderer: LogoRenderer,
    onPlay: (MobileBrowseItem) -> Unit, onChoosePlayer: (MobileBrowseItem) -> Unit,
    onToggleBookmark: (MobileBrowseItem) -> Unit
) {
    if (items.isEmpty() && !loading) {
        EmptyState(if (searching) "No matches" else "Nothing cached here",
            if (searching) "Clear search to see every item in this category." else "Refresh this account from Accounts to update its catalogue.")
    } else {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            LazyVerticalGrid(columns = GridCells.Fixed(mobileGridColumnCount(maxWidth, MobileVirtualCardMinimumWidth)), modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(if (mode == BrowseMode.LIVE) 8.dp else 16.dp)) {
                items(items, key = { "${it.accountId}:${it.mode}:${it.rowId}:${it.categoryRowId}" }, contentType = { if (mode == BrowseMode.LIVE) "channel" else "poster" }) { item ->
                    if (mode == BrowseMode.LIVE) {
                        BrowseItemRow(item, showThumbnails, logoRenderer, { onPlay(item) }, { onChoosePlayer(item) }, { onToggleBookmark(item) })
                    } else {
                        MobilePosterCard(item.name, item.logo, showThumbnails, logoRenderer, { onPlay(item) },
                            onLongClick = { onChoosePlayer(item) }, secondaryAction = {
                                IconButton(onClick = { onToggleBookmark(item) }) {
                                    Icon(
                                        if (item.isBookmarked) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                                        contentDescription = if (item.isBookmarked) {
                                            MobileMessages.text("autoRemoveFavoriteDescription", item.name)
                                        } else {
                                            MobileMessages.text("autoAddFavoriteDescription", item.name)
                                        },
                                        tint = mobileDarkAccentColor(MaterialTheme.colorScheme.secondary)
                                    )
                                }
                            })
                    }
                }
            }
        }
    }
}

@Composable
internal fun MobilePosterCard(
    title: String, logo: String, showThumbnail: Boolean, logoRenderer: LogoRenderer,
    onClick: () -> Unit, onLongClick: (() -> Unit)? = null, secondaryAction: @Composable () -> Unit = {}
) {
    Card(modifier = Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = onLongClick),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
        Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Movie, contentDescription = null, modifier = Modifier.size(40.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            if (showThumbnail && logo.isNotBlank()) logoRenderer(logo, title, Modifier.fillMaxSize())
        }
        Row(Modifier.padding(start = 12.dp, top = 4.dp, bottom = 8.dp), verticalAlignment = Alignment.Top) {
            Text(title, modifier = Modifier.weight(1f).padding(top = 8.dp), style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.Bold, maxLines = 3, overflow = TextOverflow.Ellipsis)
            secondaryAction()
        }
    }
}

@Composable
internal fun MobileVodDetail(
    item: MobileBrowseItem,
    logoRenderer: LogoRenderer,
    onBack: () -> Unit,
    onPlay: () -> Unit,
    onChoosePlayer: () -> Unit,
    onToggleBookmark: () -> Unit,
    modifier: Modifier = Modifier
) {
    val heroArtwork = item.backdrop.ifBlank { item.logo }.maximumResolutionArtwork()
    Column(modifier.fillMaxSize()) {
        MobileScreenHeader(item.name, item.categoryTitle, onBack = onBack)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Box(
                Modifier.fillMaxWidth().height(320.dp).clip(RoundedCornerShape(18.dp))
                    .background(MaterialTheme.colorScheme.surfaceContainerHigh),
                contentAlignment = Alignment.Center
            ) {
                if (heroArtwork.isNotBlank()) {
                    CompositionLocalProvider(LocalMobileArtworkContentScale provides ContentScale.Crop) {
                        logoRenderer(heroArtwork, "${item.name} backdrop", Modifier.fillMaxSize())
                    }
                } else {
                    Icon(Icons.Outlined.Movie, contentDescription = null, modifier = Modifier.size(64.dp),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Box(Modifier.fillMaxWidth().align(Alignment.BottomCenter)
                    .background(androidx.compose.ui.graphics.Brush.verticalGradient(listOf(Color.Transparent, Color(0xDD080B10))))) {
                    Column(Modifier.padding(horizontal = 18.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(item.name, color = Color.White, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
                        val metadata = listOf(item.releaseDate, item.genre).filter { it.isNotBlank() }.joinToString(" • ")
                        if (metadata.isNotBlank()) Text(metadata, color = Color(0xFFE4EAF2), style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Button(onClick = onPlay, modifier = Modifier.weight(1f)) {
                    Icon(Icons.Outlined.PlayCircle, contentDescription = null)
                    Spacer(Modifier.width(6.dp))
                    Text("Play")
                }
                OutlinedButton(onClick = onChoosePlayer, modifier = Modifier.weight(1f)) { Text("Choose player") }
                IconButton(onClick = onToggleBookmark) {
                    Icon(
                        if (item.isBookmarked) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                        contentDescription = if (item.isBookmarked) "Remove favourite ${item.name}" else "Add favourite ${item.name}",
                        tint = mobileDarkAccentColor(MaterialTheme.colorScheme.secondary)
                    )
                }
            }
            if (item.rating.isNotBlank() || item.imdbUrl.isNotBlank()) {
                Surface(shape = RoundedCornerShape(8.dp), color = Color(0xFFF5C518), contentColor = Color(0xFF151515)) {
                    Text("IMDb ${item.rating.ifBlank { "—" }}", Modifier.padding(horizontal = 10.dp, vertical = 6.dp), fontWeight = FontWeight.Bold)
                }
            }
            val details = listOf(
                "Release" to item.releaseDate,
                "Genre" to item.genre,
                "Duration" to item.duration,
                "Category" to item.categoryTitle,
                "Provider" to item.accountName
            ).filter { it.second.isNotBlank() }
            details.forEach { (label, value) ->
                Text("$label: $value", style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (item.plot.isNotBlank()) {
                Text("Overview", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(item.plot, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
internal fun SettingsSectionHeading(title: String, detail: String) {
    Column(Modifier.fillMaxWidth().padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        HorizontalDivider(Modifier.padding(bottom = 12.dp))
        Text(title, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
        Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
internal fun ItemActionsMenu(
    title: String,
    onChoosePlayer: () -> Unit,
    onRemove: () -> Unit,
    removalLabel: String,
    onChangeCategory: (() -> Unit)? = null
) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { expanded = true }) { Icon(Icons.Outlined.MoreVert, contentDescription = "Actions for $title") }
        DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
            DropdownMenuItem(text = { Text("Choose player") }, onClick = { expanded = false; onChoosePlayer() })
            if (onChangeCategory != null) {
                DropdownMenuItem(
                    text = { Text(MobileMessages.text("mobileChooseFavoriteCategory")) },
                    onClick = { expanded = false; onChangeCategory() }
                )
            }
            HorizontalDivider()
            DropdownMenuItem(text = { Text(removalLabel, color = MaterialTheme.colorScheme.error) }, onClick = { expanded = false; onRemove() })
        }
    }
}

@Composable
internal fun BookmarkCategoryPicker(
    categories: List<com.uiptv.mobile.shared.browse.MobileBookmarkCategory>,
    onSelect: (String?) -> Unit,
    onDismiss: () -> Unit
) {
    val destinations = categories.filterNot {
        it.id == com.uiptv.mobile.shared.browse.RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(MobileMessages.text("mobileChooseFavoriteCategory")) },
        text = {
            Column(
                Modifier
                    .fillMaxWidth()
                    .heightIn(max = 360.dp)
                    .verticalScroll(rememberScrollState())
            ) {
                destinations.forEach { category ->
                    TextButton(
                        onClick = { onSelect(category.id) },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(category.name, modifier = Modifier.fillMaxWidth())
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(MobileMessages.text("commonClose")) }
        }
    )
}

@Composable
internal fun BookmarkLibrary(
    categories: List<com.uiptv.mobile.shared.browse.MobileBookmarkCategory>, selectedCategoryId: String?,
    bookmarks: List<com.uiptv.mobile.shared.browse.MobileBookmark>, query: String, searchVisible: Boolean,
    running: Boolean, status: String, showThumbnails: Boolean, logoRenderer: LogoRenderer,
    onSearch: () -> Unit, onQueryChange: (String) -> Unit,
    onCategorySelect: (com.uiptv.mobile.shared.browse.MobileBookmarkCategory) -> Unit,
    onPlay: (com.uiptv.mobile.shared.browse.MobileBookmark) -> Unit,
    onChoosePlayer: (com.uiptv.mobile.shared.browse.MobileBookmark) -> Unit,
    onRemove: (com.uiptv.mobile.shared.browse.MobileBookmark) -> Unit,
    onChangeCategory: (com.uiptv.mobile.shared.browse.MobileBookmark) -> Unit,
    modifier: Modifier = Modifier
) {
    val hasPosters = androidx.compose.runtime.remember(bookmarks) { bookmarks.any { it.mode != BrowseMode.LIVE } }
    val recent = selectedCategoryId == com.uiptv.mobile.shared.browse.RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID
    Column(modifier.fillMaxSize()) {
        MobileScreenHeader(MobileMessages.text("autoFavoritesTitle"), "Your saved channels and titles", searchVisible = searchVisible,
            searchQuery = query, searchLabel = MobileMessages.text("commonSearch"), onSearchToggle = onSearch,
            onSearchQueryChange = onQueryChange)
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(categories, key = { it.id ?: "all" }) { category ->
                    FilterChip(selected = selectedCategoryId == category.id, onClick = { onCategorySelect(category) }, label = { Text(category.name) })
                }
            }
            if (running) AccentProgressIndicator(Modifier.fillMaxWidth())
            if (status.startsWith("Unable")) Text(status, color = MaterialTheme.colorScheme.error)
            if (bookmarks.isEmpty() && !running) EmptyState(
                when {
                    query.isNotBlank() -> "No matches"
                    recent -> "Nothing played recently"
                    else -> MobileMessages.text("autoNoBookmarksFound")
                },
                when {
                    query.isNotBlank() -> "Clear search to see saved items."
                    recent -> MobileMessages.text("autoRecentItemsEmptyDetail")
                    else -> MobileMessages.text("autoFavoritesEmptyDetail")
                })
            BoxWithConstraints(Modifier.fillMaxSize()) {
              LazyVerticalGrid(columns = GridCells.Fixed(mobileGridColumnCount(maxWidth, MobileVirtualCardMinimumWidth)), modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(bookmarks, key = { "${it.accountId}:${it.rowId}" },
                    span = { androidx.compose.foundation.lazy.grid.GridItemSpan(if (it.mode == BrowseMode.LIVE && hasPosters) maxLineSpan else 1) },
                    contentType = { it.mode }) { bookmark ->
                    if (bookmark.mode == BrowseMode.LIVE) BookmarkRow(bookmark, recent, showThumbnails, logoRenderer,
                        { onPlay(bookmark) }, { onChoosePlayer(bookmark) }, { onRemove(bookmark) }, if (bookmark.rowId > 0) ({ onChangeCategory(bookmark) }) else null)
                    else MobilePosterCard(bookmark.channelName, bookmark.logo, showThumbnails, logoRenderer,
                        { onPlay(bookmark) }, { onChoosePlayer(bookmark) }, secondaryAction = {
                            if (recent && bookmark.rowId > 0) {
                                Icon(
                                    Icons.Filled.Favorite,
                                    contentDescription = null,
                                    modifier = Modifier.size(18.dp),
                                    tint = mobileDarkAccentColor(MaterialTheme.colorScheme.secondary)
                                )
                            }
                            ItemActionsMenu(bookmark.channelName, { onChoosePlayer(bookmark) }, { onRemove(bookmark) },
                                if (recent) "Remove from Recent" else MobileMessages.text("autoRemoveBookmark"),
                                if (bookmark.rowId > 0) ({ onChangeCategory(bookmark) }) else null)
                        })
                }
              }
            }
        }
    }
}
