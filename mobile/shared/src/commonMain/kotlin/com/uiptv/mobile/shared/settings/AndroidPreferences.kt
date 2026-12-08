package com.uiptv.mobile.shared.settings

data class RemoteEndpointPreference(
    val host: String = "",
    val port: Int = 8888,
    val lastSuccessfulSyncEpochSeconds: Long? = null,
    val trustedHttpsCertificateFingerprint: String? = null
)

enum class AndroidPlayerPreference {
    ASK_EVERY_TIME,
    EMBEDDED_PLAYER,
    NATIVE,
    VLC,
    MX_PLAYER_PRO,
    MX_PLAYER_FREE,
    KODI,
    JUST_PLAYER,
    XPLAYER,
    SYSTEM_CHOOSER
}

data class PlayerPreference(
    val selectedPlayer: AndroidPlayerPreference = AndroidPlayerPreference.EMBEDDED_PLAYER,
    val packageName: String = "",
    val rememberForFutureStreams: Boolean = true
)

enum class EmbeddedPlayerRenderProfile {
    DIRECT_MEDIACODEC,
    GPU
}

enum class EmbeddedPlayerBackendPreference {
    AUTO,
    MPV,
    EXO;

    fun selectsExoPlayer(automaticSelection: Boolean): Boolean = when (this) {
        AUTO -> automaticSelection
        MPV -> false
        EXO -> true
    }
}

enum class EmbeddedPlayerHlsQuality(val mpvValue: String) {
    DEFAULT("no"),
    MAX("max"),
    MIN("min")
}

/** Advanced MPV stream-buffer settings. Defaults are tuned for Android IPTV playback. */
data class EmbeddedPlayerBufferSettings(
    val networkCacheEnabled: Boolean = true,
    val cacheSeconds: Int = 20,
    val readAheadSeconds: Int = 20,
    val pauseOnUnderrun: Boolean = false,
    val prebufferAtStart: Boolean = false,
    val recoverySeconds: Int = 0,
    val forwardCacheMiB: Int = 64,
    val backBufferMiB: Int = 0,
    val streamBufferKiB: Int = 128,
    val hlsQuality: EmbeddedPlayerHlsQuality = EmbeddedPlayerHlsQuality.MAX
) {
    fun normalized(): EmbeddedPlayerBufferSettings = copy(
        cacheSeconds = cacheSeconds.coerceIn(1, 30),
        readAheadSeconds = readAheadSeconds.coerceIn(1, 30),
        recoverySeconds = recoverySeconds.coerceIn(0, 30),
        forwardCacheMiB = forwardCacheMiB.coerceIn(16, 256),
        backBufferMiB = backBufferMiB.coerceIn(0, 128),
        streamBufferKiB = streamBufferKiB.coerceIn(32, 512)
    )
}

data class EmbeddedPlayerPreference(
    val repeatReconnect: Boolean = false,
    val muted: Boolean = false,
    val locked: Boolean = false,
    val backendPreference: EmbeddedPlayerBackendPreference = EmbeddedPlayerBackendPreference.AUTO,
    val renderProfile: EmbeddedPlayerRenderProfile = EmbeddedPlayerRenderProfile.DIRECT_MEDIACODEC,
    val bufferSettings: EmbeddedPlayerBufferSettings = EmbeddedPlayerBufferSettings(),
    /** App-scoped brightness override; null keeps the device/window default. */
    val brightness: Float? = null,
    /** Last player volume as a percentage of the current media-stream maximum. */
    val volumePercent: Int? = null,
    /** Stable key for the selected embedded-player video scale mode. */
    val zoomMode: String? = null
)

data class PanelVisibilityPreference(
    val bookmarksCategoryPanelVisible: Boolean = false,
    val watchingNowDetailsPanelVisible: Boolean = true,
    val accountsActionsPanelVisible: Boolean = false
)

data class AndroidPreferenceSnapshot(
    val remoteEndpoint: RemoteEndpointPreference = RemoteEndpointPreference(),
    val playerPreference: PlayerPreference = PlayerPreference(),
    val embeddedPlayerPreference: EmbeddedPlayerPreference = EmbeddedPlayerPreference(),
    val panelVisibilityPreference: PanelVisibilityPreference = PanelVisibilityPreference(),
    val epgEnabled: Boolean = false,
    val firstRunCompleted: Boolean = false,
    val proUnlocked: Boolean = false
)

interface AndroidPreferencesRepository {
    suspend fun load(): AndroidPreferenceSnapshot

    suspend fun saveRemoteEndpoint(host: String, port: Int)

    suspend fun saveTrustedRemoteHttpsCertificate(host: String, port: Int, fingerprint: String?)

    suspend fun markRemoteSyncSucceeded(epochSeconds: Long)

    suspend fun savePlayerPreference(preference: PlayerPreference)

    suspend fun saveEmbeddedPlayerPreference(preference: EmbeddedPlayerPreference)

    suspend fun savePanelVisibilityPreference(preference: PanelVisibilityPreference)

    suspend fun saveEpgEnabled(enabled: Boolean)

    suspend fun setFirstRunCompleted(completed: Boolean)

    suspend fun saveProUnlocked(unlocked: Boolean)
}

object AndroidOnlyPreferenceKeys {
    const val REMOTE_HOST = "remote_host"
    const val REMOTE_PORT = "remote_port"
    const val LAST_SUCCESSFUL_SYNC_EPOCH_SECONDS = "last_successful_sync_epoch_seconds"
    const val TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT = "trusted_remote_https_certificate_fingerprint"
    const val PLAYER_TYPE = "player_type"
    const val PLAYER_PACKAGE = "player_package"
    const val PLAYER_REMEMBER = "player_remember"
    const val EMBEDDED_PLAYER_REPEAT_RECONNECT = "embedded_player_repeat_reconnect"
    const val EMBEDDED_PLAYER_MUTED = "embedded_player_muted"
    const val EMBEDDED_PLAYER_LOCKED = "embedded_player_locked"
    const val EMBEDDED_PLAYER_BACKEND = "embedded_player_backend"
    const val EMBEDDED_PLAYER_RENDER_PROFILE = "embedded_player_render_profile"
    const val EMBEDDED_PLAYER_CACHE_ENABLED = "embedded_player_cache_enabled"
    const val EMBEDDED_PLAYER_CACHE_SECONDS = "embedded_player_cache_seconds"
    const val EMBEDDED_PLAYER_READ_AHEAD_SECONDS = "embedded_player_read_ahead_seconds"
    const val EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN = "embedded_player_pause_on_underrun"
    const val EMBEDDED_PLAYER_PREBUFFER_AT_START = "embedded_player_prebuffer_at_start"
    const val EMBEDDED_PLAYER_RECOVERY_SECONDS = "embedded_player_recovery_seconds"
    const val EMBEDDED_PLAYER_FORWARD_CACHE_MIB = "embedded_player_forward_cache_mib"
    const val EMBEDDED_PLAYER_BACK_BUFFER_MIB = "embedded_player_back_buffer_mib"
    const val EMBEDDED_PLAYER_STREAM_BUFFER_KIB = "embedded_player_stream_buffer_kib"
    const val EMBEDDED_PLAYER_BRIGHTNESS = "embedded_player_brightness"
    const val EMBEDDED_PLAYER_VOLUME_PERCENT = "embedded_player_volume_percent"
    const val EMBEDDED_PLAYER_ZOOM_MODE = "embedded_player_zoom_mode"
    const val PANEL_BOOKMARKS_CATEGORY_VISIBLE = "panel_bookmarks_category_visible"
    const val PANEL_WATCHING_NOW_DETAILS_VISIBLE = "panel_watching_now_details_visible"
    const val PANEL_ACCOUNTS_ACTIONS_VISIBLE = "panel_accounts_actions_visible"
    const val EPG_ENABLED = "epg_enabled"
    const val FIRST_RUN_COMPLETED = "first_run_completed"
    const val PRO_UNLOCKED = "pro_unlocked"

    val all: Set<String> = setOf(
        REMOTE_HOST,
        REMOTE_PORT,
        LAST_SUCCESSFUL_SYNC_EPOCH_SECONDS,
        TRUSTED_REMOTE_HTTPS_CERTIFICATE_FINGERPRINT,
        PLAYER_TYPE,
        PLAYER_PACKAGE,
        PLAYER_REMEMBER,
        EMBEDDED_PLAYER_REPEAT_RECONNECT,
        EMBEDDED_PLAYER_MUTED,
        EMBEDDED_PLAYER_LOCKED,
        EMBEDDED_PLAYER_BACKEND,
        EMBEDDED_PLAYER_RENDER_PROFILE,
        EMBEDDED_PLAYER_CACHE_ENABLED,
        EMBEDDED_PLAYER_CACHE_SECONDS,
        EMBEDDED_PLAYER_READ_AHEAD_SECONDS,
        EMBEDDED_PLAYER_PAUSE_ON_UNDERRUN,
        EMBEDDED_PLAYER_PREBUFFER_AT_START,
        EMBEDDED_PLAYER_RECOVERY_SECONDS,
        EMBEDDED_PLAYER_FORWARD_CACHE_MIB,
        EMBEDDED_PLAYER_BACK_BUFFER_MIB,
        EMBEDDED_PLAYER_STREAM_BUFFER_KIB,
        EMBEDDED_PLAYER_BRIGHTNESS,
        EMBEDDED_PLAYER_VOLUME_PERCENT,
        EMBEDDED_PLAYER_ZOOM_MODE,
        PANEL_BOOKMARKS_CATEGORY_VISIBLE,
        PANEL_WATCHING_NOW_DETAILS_VISIBLE,
        PANEL_ACCOUNTS_ACTIONS_VISIBLE,
        EPG_ENABLED,
        FIRST_RUN_COMPLETED,
        PRO_UNLOCKED
    )
}
