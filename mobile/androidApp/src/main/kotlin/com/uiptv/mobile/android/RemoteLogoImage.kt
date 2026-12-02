package com.uiptv.mobile.android

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.withContext

@Composable
fun RemoteLogoImage(
    logoUrl: String,
    contentDescription: String,
    modifier: Modifier = Modifier,
    fallbackLogoUrl: String = "",
    fallbackLoader: (suspend () -> String)? = null
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val cache = remember(context) { ThumbnailCache.getInstance(context) }
    val useFallbackPanel = com.uiptv.mobile.shared.ui.LocalThumbnailFallbackPanel.current
    val contentScale = com.uiptv.mobile.shared.ui.LocalMobileArtworkContentScale.current
    val portraitArtworkOnly = com.uiptv.mobile.shared.ui.LocalMobilePortraitArtworkOnly.current

    val latestFallbackLoader by rememberUpdatedState(fallbackLoader)
    var bitmap by remember(logoUrl, fallbackLogoUrl, contentDescription) {
        mutableStateOf(cache.get(logoUrl) ?: cache.get(fallbackLogoUrl))
    }

    LaunchedEffect(logoUrl, fallbackLogoUrl, contentDescription) {
        bitmap = loadLogoBitmap(cache, logoUrl, fallbackLogoUrl, latestFallbackLoader)
    }

    val loadedBitmap = remember(bitmap) { bitmap?.asImageBitmap() }
    if (loadedBitmap == null) {
        if (!portraitArtworkOnly) {
            val fallbackModifier = if (useFallbackPanel) {
                modifier
                    .padding(4.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(MaterialTheme.colorScheme.secondaryContainer)
            } else {
                modifier.background(MaterialTheme.colorScheme.surfaceVariant)
            }
            Box(
                modifier = fallbackModifier,
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = remember(contentDescription) { fallbackInitials(contentDescription) },
                    color = if (useFallbackPanel) {
                        MaterialTheme.colorScheme.onSecondaryContainer
                    } else {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    },
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    } else if (portraitArtworkOnly && loadedBitmap.width >= loadedBitmap.height) {
        Box(modifier = modifier)
    } else {
        val imageAlignment = remember(loadedBitmap, contentScale, portraitArtworkOnly) {
            if (portraitArtworkOnly) {
                Alignment.CenterEnd
            } else if (contentScale == ContentScale.Crop && loadedBitmap.height > loadedBitmap.width) {
                // Portrait posters usually place the cast and story focus above center.
                BiasAlignment(horizontalBias = 0f, verticalBias = -0.45f)
            } else {
                Alignment.Center
            }
        }
        Image(
            bitmap = loadedBitmap,
            contentDescription = contentDescription,
            modifier = if (portraitArtworkOnly) modifier else modifier.background(MaterialTheme.colorScheme.surfaceVariant),
            contentScale = contentScale,
            alignment = imageAlignment
        )
    }
}

internal suspend fun loadLogoBitmap(cache: ThumbnailCache, primary: String, fallback: String, fallbackLoader: (suspend () -> String)? = null): Bitmap? =
    withContext(kotlinx.coroutines.Dispatchers.IO) {
        for (source in listOf(primary, fallback).filter { it.isNotBlank() }.distinct()) {
            val cached = cache.get(source) ?: cache.getFromDisk(source)
            if (cached != null) return@withContext cached
            cache.fetchAsync(source).join()
            cache.get(source)?.let { return@withContext it }
        }
        val resolved = try { fallbackLoader?.invoke().orEmpty() }
        catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
        catch (_: Exception) { "" }
        if (resolved.isBlank() || resolved == primary || resolved == fallback) null
        else loadLogoBitmap(cache, resolved, "")
    }

private fun fallbackInitials(contentDescription: String): String {
    val label = contentDescription.removePrefix("Logo").trim()
    val words = label.split(Regex("\\s+")).filter { it.isNotBlank() }
    return when {
        words.size >= 2 -> words.take(2).joinToString("") { it.first().uppercaseChar().toString() }
        words.size == 1 -> words.first().take(2).uppercase()
        else -> "TV"
    }
}
