package com.uiptv.mobile.shared.settings

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.first

private val Context.uiptvPreferencesDataStore by preferencesDataStore(name = "uiptv_android_preferences")

class AndroidDataStorePreferencesRepository(
    context: Context
) : AndroidPreferencesRepository {
    private val dataStore = context.applicationContext.uiptvPreferencesDataStore

    override suspend fun load(): AndroidPreferenceSnapshot {
        val values = dataStore.data.first()
        val bufferSettings = readBufferSettings(values)
        val playerType = values[PLAYER_TYPE]
            ?.let { runCatching { AndroidPlayerPreference.valueOf(it) }.getOrNull() }
            ?: AndroidPlayerPreference.EMBEDDED_PLAYER

        return AndroidPreferenceSnapshot(
            remoteEndpoint = RemoteEndpointPreference(
                host = values[REMOTE_HOST].orEmpty(),
                port = values[REMOTE_PORT] ?: 8888,
                lastSuccessfulSyncEpochSeconds = values[LAST_SUCCESSFUL_SYNC],
                trustedHttpsCertificateFingerprint = values[TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT]
            ),
            playerPreference = PlayerPreference(
                selectedPlayer = playerType,
                packageName = values[PLAYER_PACKAGE].orEmpty(),
                rememberForFutureStreams = values[PLAYER_REMEMBER] ?: true
            ),
            embeddedPlayerPreference = EmbeddedPlayerPreference(
                repeatReconnect = values[EMBEDDED_PLAYER_REPEAT_RECONNECT] ?: false,
                muted = values[EMBEDDED_PLAYER_MUTED] ?: false,
                locked = values[EMBEDDED_PLAYER_LOCKED] ?: false,
                backendPreference = values[EMBEDDED_PLAYER_BACKEND]
                    ?.let { runCatching { EmbeddedPlayerBackendPreference.valueOf(it) }.getOrNull() }
                    ?: EmbeddedPlayerBackendPreference.AUTO,
                renderProfile = values[EMBEDDED_PLAYER_RENDER_PROFILE]
                    ?.let { runCatching { EmbeddedPlayerRenderProfile.valueOf(it) }.getOrNull() }
                    ?: EmbeddedPlayerRenderProfile.DIRECT_MEDIACODEC,
                bufferSettings = bufferSettings,
                brightness = values[EMBEDDED_PLAYER_BRIGHTNESS]
                    ?.takeIf { it in 0f..1f },
                volumePercent = values[EMBEDDED_PLAYER_VOLUME_PERCENT]
                    ?.coerceIn(0, 100),
                zoomMode = values[EMBEDDED_PLAYER_ZOOM_MODE]
                    ?.trim()
                    ?.takeIf { it.isNotEmpty() }
            ),
            panelVisibilityPreference = PanelVisibilityPreference(
                bookmarksCategoryPanelVisible = values[PANEL_BOOKMARKS_CATEGORY_VISIBLE] ?: false,
                watchingNowDetailsPanelVisible = values[PANEL_WATCHING_NOW_DETAILS_VISIBLE] ?: true,
                accountsActionsPanelVisible = values[PANEL_ACCOUNTS_ACTIONS_VISIBLE] ?: false
            ),
            epgEnabled = values[EPG_ENABLED] ?: false,
            firstRunCompleted = values[FIRST_RUN_COMPLETED] ?: false,
            proUnlocked = values[PRO_UNLOCKED] ?: false
        )
    }

    override suspend fun saveRemoteEndpoint(host: String, port: Int) {
        dataStore.edit { values ->
            val previousHost = values[REMOTE_HOST].orEmpty()
            val previousPort = values[REMOTE_PORT] ?: 8888
            if (!sameRemoteHost(previousHost, host) || previousPort != port) {
                values.remove(TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT)
            }
            values[REMOTE_HOST] = host.trim()
            values[REMOTE_PORT] = port
        }
    }

    override suspend fun saveTrustedRemoteHttpsCertificate(host: String, port: Int, fingerprint: String?) {
        dataStore.edit { values ->
            val matchesCurrentEndpoint = sameRemoteHost(values[REMOTE_HOST].orEmpty(), host) &&
                (values[REMOTE_PORT] ?: 8888) == port
            if (!matchesCurrentEndpoint) return@edit
            fingerprint?.trim()?.takeIf { it.isNotEmpty() }?.let {
                values[TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT] = it
            } ?: values.remove(TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT)
        }
    }

    override suspend fun markRemoteSyncSucceeded(epochSeconds: Long) {
        dataStore.edit { values ->
            values[LAST_SUCCESSFUL_SYNC] = epochSeconds
        }
    }

    override suspend fun savePlayerPreference(preference: PlayerPreference) {
        dataStore.edit { values ->
            values[PLAYER_TYPE] = preference.selectedPlayer.name
            values[PLAYER_PACKAGE] = preference.packageName
            values[PLAYER_REMEMBER] = preference.rememberForFutureStreams
        }
    }

    override suspend fun saveEmbeddedPlayerPreference(preference: EmbeddedPlayerPreference) {
        dataStore.edit { values ->
            values[EMBEDDED_PLAYER_REPEAT_RECONNECT] = preference.repeatReconnect
            values[EMBEDDED_PLAYER_MUTED] = preference.muted
            values[EMBEDDED_PLAYER_LOCKED] = preference.locked
            values[EMBEDDED_PLAYER_BACKEND] = preference.backendPreference.name
            values[EMBEDDED_PLAYER_RENDER_PROFILE] = preference.renderProfile.name
            val bufferSettings = preference.bufferSettings.normalized()
            values[EMBEDDED_PLAYER_CACHE_ENABLED] = bufferSettings.networkCacheEnabled
            values[EMBEDDED_PLAYER_CACHE_SECONDS] = bufferSettings.cacheSeconds
            values[EMBEDDED_PLAYER_READ_AHEAD_SECONDS] = bufferSettings.readAheadSeconds
            values[EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN] = bufferSettings.pauseOnUnderrun
            values[EMBEDDED_PLAYER_PREBUFFER_AT_START] = bufferSettings.prebufferAtStart
            values[EMBEDDED_PLAYER_RECOVERY_SECONDS] = bufferSettings.recoverySeconds
            values[EMBEDDED_PLAYER_FORWARD_CACHE_MIB] = bufferSettings.forwardCacheMiB
            values[EMBEDDED_PLAYER_BACK_BUFFER_MIB] = bufferSettings.backBufferMiB
            values[EMBEDDED_PLAYER_STREAM_BUFFER_KIB] = bufferSettings.streamBufferKiB
            values[EMBEDDED_PLAYER_HLS_QUALITY] = bufferSettings.hlsQuality.name
            preference.brightness?.let { values[EMBEDDED_PLAYER_BRIGHTNESS] = it }
                ?: values.remove(EMBEDDED_PLAYER_BRIGHTNESS)
            preference.volumePercent?.let { values[EMBEDDED_PLAYER_VOLUME_PERCENT] = it.coerceIn(0, 100) }
                ?: values.remove(EMBEDDED_PLAYER_VOLUME_PERCENT)
            preference.zoomMode?.trim()?.takeIf { it.isNotEmpty() }?.let { values[EMBEDDED_PLAYER_ZOOM_MODE] = it }
                ?: values.remove(EMBEDDED_PLAYER_ZOOM_MODE)
        }
    }

    override suspend fun savePanelVisibilityPreference(preference: PanelVisibilityPreference) {
        dataStore.edit { values ->
            values[PANEL_BOOKMARKS_CATEGORY_VISIBLE] = preference.bookmarksCategoryPanelVisible
            values[PANEL_WATCHING_NOW_DETAILS_VISIBLE] = preference.watchingNowDetailsPanelVisible
            values[PANEL_ACCOUNTS_ACTIONS_VISIBLE] = preference.accountsActionsPanelVisible
        }
    }

    override suspend fun saveEpgEnabled(enabled: Boolean) {
        dataStore.edit { it[EPG_ENABLED] = enabled }
    }

    override suspend fun setFirstRunCompleted(completed: Boolean) {
        dataStore.edit { values ->
            values[FIRST_RUN_COMPLETED] = completed
        }
    }

    override suspend fun saveProUnlocked(unlocked: Boolean) {
        dataStore.edit { values ->
            values[PRO_UNLOCKED] = unlocked
        }
    }

    private fun readBufferSettings(values: Preferences): EmbeddedPlayerBufferSettings {
        // 5/5 seconds with underrun pausing and a 5-second recovery wait were
        // the previous release's defaults. Migrate that exact untouched set
        // to the last known stable MPV defaults; keep any edited combinations.
        val previousDefaults = values[EMBEDDED_PLAYER_CACHE_ENABLED] == true &&
            values[EMBEDDED_PLAYER_CACHE_SECONDS] == 5 &&
            values[EMBEDDED_PLAYER_READ_AHEAD_SECONDS] == 5 &&
            values[EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN] == true &&
            values[EMBEDDED_PLAYER_PREBUFFER_AT_START] == true &&
            values[EMBEDDED_PLAYER_RECOVERY_SECONDS] == 5 &&
            values[EMBEDDED_PLAYER_FORWARD_CACHE_MIB] == 64 &&
            values[EMBEDDED_PLAYER_BACK_BUFFER_MIB] == 0 &&
            values[EMBEDDED_PLAYER_STREAM_BUFFER_KIB] == 128
        if (previousDefaults) return EmbeddedPlayerBufferSettings()

        return EmbeddedPlayerBufferSettings(
            networkCacheEnabled = values[EMBEDDED_PLAYER_CACHE_ENABLED] ?: true,
            cacheSeconds = values[EMBEDDED_PLAYER_CACHE_SECONDS] ?: 20,
            readAheadSeconds = values[EMBEDDED_PLAYER_READ_AHEAD_SECONDS] ?: 20,
            pauseOnUnderrun = values[EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN] ?: false,
            prebufferAtStart = values[EMBEDDED_PLAYER_PREBUFFER_AT_START] ?: false,
            recoverySeconds = values[EMBEDDED_PLAYER_RECOVERY_SECONDS] ?: 0,
            forwardCacheMiB = values[EMBEDDED_PLAYER_FORWARD_CACHE_MIB] ?: 64,
            backBufferMiB = values[EMBEDDED_PLAYER_BACK_BUFFER_MIB] ?: 0,
            streamBufferKiB = values[EMBEDDED_PLAYER_STREAM_BUFFER_KIB] ?: 128,
            hlsQuality = values[EMBEDDED_PLAYER_HLS_QUALITY]
                ?.let { saved -> EmbeddedPlayerHlsQuality.entries.firstOrNull { it.name == saved } }
                ?: EmbeddedPlayerHlsQuality.MAX
        ).normalized()
    }

    private companion object {
        val REMOTE_HOST = stringPreferencesKey(AndroidOnlyPreferenceKeys.REMOTE_HOST)
        val REMOTE_PORT = intPreferencesKey(AndroidOnlyPreferenceKeys.REMOTE_PORT)
        val LAST_SUCCESSFUL_SYNC = longPreferencesKey(AndroidOnlyPreferenceKeys.LAST_SUCCESSFUL_SYNC_EPOCH_SECONDS)
        val TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT =
            stringPreferencesKey(AndroidOnlyPreferenceKeys.TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT)
        val PLAYER_TYPE = stringPreferencesKey(AndroidOnlyPreferenceKeys.PLAYER_TYPE)
        val PLAYER_PACKAGE = stringPreferencesKey(AndroidOnlyPreferenceKeys.PLAYER_PACKAGE)
        val PLAYER_REMEMBER = booleanPreferencesKey(AndroidOnlyPreferenceKeys.PLAYER_REMEMBER)
        val EMBEDDED_PLAYER_REPEAT_RECONNECT = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_REPEAT_RECONNECT)
        val EMBEDDED_PLAYER_MUTED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_MUTED)
        val EMBEDDED_PLAYER_LOCKED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_LOCKED)
        val EMBEDDED_PLAYER_BACKEND = stringPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BACKEND)
        val EMBEDDED_PLAYER_RENDER_PROFILE = stringPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_RENDER_PROFILE)
        val EMBEDDED_PLAYER_CACHE_ENABLED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_CACHE_ENABLED)
        val EMBEDDED_PLAYER_CACHE_SECONDS = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_CACHE_SECONDS)
        val EMBEDDED_PLAYER_READ_AHEAD_SECONDS = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_READ_AHEAD_SECONDS)
        val EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN)
        val EMBEDDED_PLAYER_PREBUFFER_AT_START = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_PREBUFFER_AT_START)
        val EMBEDDED_PLAYER_RECOVERY_SECONDS = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_RECOVERY_SECONDS)
        val EMBEDDED_PLAYER_FORWARD_CACHE_MIB = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_FORWARD_CACHE_MIB)
        val EMBEDDED_PLAYER_BACK_BUFFER_MIB = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BACK_BUFFER_MIB)
        val EMBEDDED_PLAYER_STREAM_BUFFER_KIB = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_STREAM_BUFFER_KIB)
        val EMBEDDED_PLAYER_HLS_QUALITY = stringPreferencesKey("embedded_player_hls_quality")
        val EMBEDDED_PLAYER_BRIGHTNESS = floatPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BRIGHTNESS)
        val EMBEDDED_PLAYER_VOLUME_PERCENT = intPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_VOLUME_PERCENT)
        val EMBEDDED_PLAYER_ZOOM_MODE = stringPreferencesKey(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_ZOOM_MODE)
        val PANEL_BOOKMARKS_CATEGORY_VISIBLE = booleanPreferencesKey(AndroidOnlyPreferenceKeys.PANEL_BOOKMARKS_CATEGORY_VISIBLE)
        val PANEL_WATCHING_NOW_DETAILS_VISIBLE = booleanPreferencesKey(AndroidOnlyPreferenceKeys.PANEL_WATCHING_NOW_DETAILS_VISIBLE)
        val PANEL_ACCOUNTS_ACTIONS_VISIBLE = booleanPreferencesKey(AndroidOnlyPreferenceKeys.PANEL_ACCOUNTS_ACTIONS_VISIBLE)
        val EPG_ENABLED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.EPG_ENABLED)
        val FIRST_RUN_COMPLETED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.FIRST_RUN_COMPLETED)
        val PRO_UNLOCKED = booleanPreferencesKey(AndroidOnlyPreferenceKeys.PRO_UNLOCKED)
    }

    private fun sameRemoteHost(first: String, second: String): Boolean =
        first.trim()
            .removePrefix("https://")
            .removePrefix("http://")
            .substringBefore('/')
            .equals(
                second.trim()
                    .removePrefix("https://")
                    .removePrefix("http://")
                    .substringBefore('/'),
                ignoreCase = true
            )
}
