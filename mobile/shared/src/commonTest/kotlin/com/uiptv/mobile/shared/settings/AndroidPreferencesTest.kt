package com.uiptv.mobile.shared.settings

import com.uiptv.mobile.shared.db.UiptvSyncSchema
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AndroidPreferencesTest {
    @Test
    fun defaultRemoteEndpointIsBlankHostWithDefaultPort() {
        val endpoint = RemoteEndpointPreference()

        assertEquals("", endpoint.host)
        assertEquals(8888, endpoint.port)
        assertNull(endpoint.lastSuccessfulSyncEpochSeconds)
    }

    @Test
    fun defaultPlayerPreferenceUsesEmbeddedPlayerAndRemembersIt() {
        val preference = PlayerPreference()

        assertEquals(AndroidPlayerPreference.EMBEDDED_PLAYER, preference.selectedPlayer)
        assertEquals("", preference.packageName)
        assertTrue(preference.rememberForFutureStreams)
    }

    @Test
    fun snapshotDefaultsAreSafeForFreshInstall() {
        val snapshot = AndroidPreferenceSnapshot()

        assertEquals(RemoteEndpointPreference(), snapshot.remoteEndpoint)
        assertEquals(PlayerPreference(), snapshot.playerPreference)
        assertEquals(EmbeddedPlayerPreference(), snapshot.embeddedPlayerPreference)
        assertEquals(EmbeddedPlayerBackendPreference.AUTO, snapshot.embeddedPlayerPreference.backendPreference)
        assertEquals(EmbeddedPlayerRenderProfile.DIRECT_MEDIACODEC, snapshot.embeddedPlayerPreference.renderProfile)
        assertEquals(EmbeddedPlayerBufferSettings(), snapshot.embeddedPlayerPreference.bufferSettings)
        assertEquals(null, snapshot.embeddedPlayerPreference.brightness)
        assertEquals(null, snapshot.embeddedPlayerPreference.volumePercent)
        assertEquals(null, snapshot.embeddedPlayerPreference.zoomMode)
        assertEquals(PanelVisibilityPreference(), snapshot.panelVisibilityPreference)
        assertFalse(snapshot.firstRunCompleted)
        assertFalse(snapshot.epgEnabled)
        assertFalse(snapshot.proUnlocked)
    }

    @Test
    fun androidOnlyPreferenceKeysContainEveryPersistedKey() {
        val expected = setOf(
            AndroidOnlyPreferenceKeys.REMOTE_HOST,
            AndroidOnlyPreferenceKeys.REMOTE_PORT,
            AndroidOnlyPreferenceKeys.LAST_SUCCESSFUL_SYNC_EPOCH_SECONDS,
            AndroidOnlyPreferenceKeys.TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT,
            AndroidOnlyPreferenceKeys.PLAYER_TYPE,
            AndroidOnlyPreferenceKeys.PLAYER_PACKAGE,
            AndroidOnlyPreferenceKeys.PLAYER_REMEMBER,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_REPEAT_RECONNECT,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_MUTED,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_LOCKED,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BACKEND,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_RENDER_PROFILE,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_CACHE_ENABLED,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_CACHE_SECONDS,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_READ_AHEAD_SECONDS,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_PREBUFFER_AT_START,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_RECOVERY_SECONDS,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_FORWARD_CACHE_MIB,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BACK_BUFFER_MIB,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_STREAM_BUFFER_KIB,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_BRIGHTNESS,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_VOLUME_PERCENT,
            AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_ZOOM_MODE,
            AndroidOnlyPreferenceKeys.PANEL_BOOKMARKS_CATEGORY_VISIBLE,
            AndroidOnlyPreferenceKeys.PANEL_WATCHING_NOW_DETAILS_VISIBLE,
            AndroidOnlyPreferenceKeys.PANEL_ACCOUNTS_ACTIONS_VISIBLE,
            AndroidOnlyPreferenceKeys.EPG_ENABLED,
            AndroidOnlyPreferenceKeys.FIRST_RUN_COMPLETED,
            AndroidOnlyPreferenceKeys.PRO_UNLOCKED
        )

        assertEquals(expected, AndroidOnlyPreferenceKeys.all)
    }

    @Test
    fun playerPreferenceIsAndroidOnlyData() {
        assertTrue(AndroidOnlyPreferenceKeys.PLAYER_TYPE in AndroidOnlyPreferenceKeys.all)
        assertTrue(AndroidOnlyPreferenceKeys.PLAYER_PACKAGE in AndroidOnlyPreferenceKeys.all)
        assertTrue(AndroidOnlyPreferenceKeys.PLAYER_REMEMBER in AndroidOnlyPreferenceKeys.all)
        assertTrue(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_REPEAT_RECONNECT in AndroidOnlyPreferenceKeys.all)
        assertTrue(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_MUTED in AndroidOnlyPreferenceKeys.all)
        assertTrue(AndroidOnlyPreferenceKeys.EMBEDDED_PLAYER_LOCKED in AndroidOnlyPreferenceKeys.all)
        assertFalse(UiptvSyncSchema.syncableTables.any { it.contains("Player", ignoreCase = true) })
    }

    @Test
    fun embeddedBackendPreferenceSupportsAutomaticAndExplicitPlayerSelection() {
        assertTrue(EmbeddedPlayerBackendPreference.AUTO.selectsExoPlayer(true))
        assertFalse(EmbeddedPlayerBackendPreference.AUTO.selectsExoPlayer(false))
        assertFalse(EmbeddedPlayerBackendPreference.MPV.selectsExoPlayer(true))
        assertTrue(EmbeddedPlayerBackendPreference.EXO.selectsExoPlayer(false))
    }

    @Test
    fun androidOnlyPreferenceKeysDoNotOverlapPortableConfigurationColumns() {
        assertTrue(AndroidOnlyPreferenceKeys.all.isNotEmpty())
        assertTrue(AndroidOnlyPreferenceKeys.all.none { key ->
            key in UiptvSyncSchema.androidPortableConfigurationColumns
        })
        assertTrue("defaultPlayerPath" in UiptvSyncSchema.androidNeverSyncConfigurationColumns)
        assertTrue("playerPath1" in UiptvSyncSchema.androidNeverSyncConfigurationColumns)
        assertTrue("filterLockHash" in UiptvSyncSchema.androidNeverSyncConfigurationColumns)
    }

    @Test
    fun embeddedBufferSettingsUseRecommendedDefaultsAndClampInvalidValues() {
        assertEquals(
            EmbeddedPlayerBufferSettings(
                networkCacheEnabled = true,
                cacheSeconds = 20,
                readAheadSeconds = 20,
                pauseOnUnderrun = false,
                prebufferAtStart = false,
                recoverySeconds = 0,
                forwardCacheMiB = 64,
                backBufferMiB = 0,
                streamBufferKiB = 128
            ),
            EmbeddedPlayerBufferSettings()
        )
        assertEquals(
            EmbeddedPlayerBufferSettings(
                cacheSeconds = 1,
                readAheadSeconds = 30,
                recoverySeconds = 0,
                forwardCacheMiB = 256,
                backBufferMiB = 0,
                streamBufferKiB = 512
            ),
            EmbeddedPlayerBufferSettings(
                cacheSeconds = -1,
                readAheadSeconds = 40,
                recoverySeconds = -3,
                forwardCacheMiB = 300,
                backBufferMiB = -1,
                streamBufferKiB = 900
            ).normalized()
        )
    }
}
